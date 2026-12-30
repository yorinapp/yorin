import SourceRuntime
import SwiftUI
import UIKit
import WebKit

/// The browser part of the source check gate: a hidden WKWebView for a few seconds with the request's User-Agent, and
/// only then the visible WebView sheet (`ChallengeSheetCenter`). Cookies and the WebView's own User-Agent go to the
/// sources' cookie store for the host (`WebViewHandOff`), so the retried request carries the clearance.
final class WebViewChallengeResolver: SourceChallengeResolver {
    func attemptHidden(url: URL, userAgent: String, before: String?, timeout: Double) async -> Bool {
        await HiddenCheck.run(url: url, userAgent: userAgent, before: before, timeout: timeout)
    }

    func showSheet(url: URL, userAgent _: String, before: String?) async -> Bool {
        await ChallengeSheetCenter.shared.present(url: url, before: before)
    }

    /// The cookies the WebView holds, as the pure rule reads them.
    static func solved(url: URL, before: String?) async -> Bool {
        let cookies = await WKWebsiteDataStore.default().httpCookieStore.allCookies().map {
            SourceResilience.Cookie(
                name: $0.name, value: $0.value, domain: $0.domain,
                expires: $0.expiresDate?.timeIntervalSince1970
            )
        }
        return SourceResilience.challengeSolved(
            cookies: cookies, url: url, before: before, now: Date().timeIntervalSince1970
        )
    }
}

/// One hidden page: off screen and nearly transparent, so nothing ever flashes.
@MainActor
private enum HiddenCheck {
    static func run(url: URL, userAgent: String, before: String?, timeout: Double) async -> Bool {
        let configuration = WKWebViewConfiguration()
        configuration.websiteDataStore = .default()
        let window = UIApplication.shared.connectedScenes.compactMap { ($0 as? UIWindowScene)?.keyWindow }.first
        let bounds = window?.bounds ?? UIScreen.main.bounds
        let webView = WKWebView(frame: bounds.offsetBy(dx: bounds.width * 2, dy: 0), configuration: configuration)
        webView.customUserAgent = userAgent
        webView.alpha = 0.01
        webView.isUserInteractionEnabled = false
        webView.accessibilityElementsHidden = true
        window?.addSubview(webView)
        defer { webView.removeFromSuperview() }

        await CookieSync.toWebView(for: url)
        webView.load(URLRequest(url: url))
        let deadline = Date().addingTimeInterval(timeout)
        var solved = false
        while Date() < deadline, !Task.isCancelled {
            try? await Task.sleep(for: .milliseconds(400))
            if await WebViewChallengeResolver.solved(url: url, before: before) {
                solved = true
                break
            }
        }
        guard solved else { return false }
        let agent = await (try? webView.evaluateJavaScript("navigator.userAgent") as? String) ?? userAgent
        await WebViewHandOff.toSources(hosts: [url.host].compactMap(\.self), userAgent: agent)
        return true
    }
}

/// The visible check sheet, in its own window above everything (the reader and the player are full-screen covers a
/// sheet of the root view could not rise over). It closes itself when the clearance arrives
/// (`WebViewScreen.onCheckPassed`); `present` returns whether it did.
@MainActor
final class ChallengeSheetCenter {
    static let shared = ChallengeSheetCenter()

    private var window: UIWindow?
    private var continuation: CheckedContinuation<Bool, Never>?
    private var url: URL?
    private var before: String?

    func present(url: URL, before: String?) async -> Bool {
        guard window == nil, let root = WebPage.root(of: url),
              let scene = UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene })
                  .first(where: { $0.activationState == .foregroundActive })
                  ?? UIApplication.shared.connectedScenes.compactMap({ $0 as? UIWindowScene }).first
        else { return false }
        self.url = url
        self.before = before
        return await withCheckedContinuation { continuation in
            self.continuation = continuation
            let overlay = UIWindow(windowScene: scene)
            overlay.windowLevel = .alert
            overlay
                .rootViewController = UIHostingController(rootView: ChallengeSheetView(url: root.url) { [weak self] in
                    self?.dismiss()
                })
            overlay.makeKeyAndVisible()
            window = overlay
        }
    }

    private func dismiss() {
        window?.isHidden = true
        window = nil
    }

    /// The page disappeared and its cookies were handed over.
    func closed() async {
        guard let continuation, let url else { return }
        self.continuation = nil
        await continuation.resume(returning: WebViewChallengeResolver.solved(url: url, before: before))
    }
}

private struct ChallengeSheetView: View {
    let url: URL
    let dismiss: () -> Void

    var body: some View {
        NavigationStack {
            WebViewScreen(url: url, onClose: { await ChallengeSheetCenter.shared.closed() }, onCheckPassed: {
                // A site that asks again right after a passed check must not loop open and close.
                if ChallengeLoopGuard.shared.mayAutoClose(host: url.host ?? "", now: .now) {
                    dismiss()
                }
            })
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
