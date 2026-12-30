import Foundation
import MangaCore
import NovelRuntime
import SourceRuntime

/// Helpers of the opt-in live test: the Add sheet's network reads, a time limit per step, and how a failure is filed.
struct StepFailure: Error {
    let step: String
    let underlying: Error?
    let message: String

    init(_ step: String, _ message: String) {
        self.step = step
        underlying = nil
        self.message = message
    }

    init(_ step: String, _ error: Error) {
        self.step = step
        underlying = error
        message = "\(error.localizedDescription) [\(String(describing: error).prefix(400))]"
    }

    /// `challenge` when the app would offer the browser check or says the site blocked it; `suspect` when the text
    /// mentions a check but no typed error carries it (that is a bug to look at); else `error`.
    var verdict: String {
        if let http = underlying as? HTTPError {
            switch http {
            case .challenge, .challengeDismissed: return "challenge"
            case .blocked: return "blocked"
            default: break
            }
        }
        if let novel = underlying as? NovelRuntimeError {
            switch novel {
            case .challenge: return "challenge"
            case .blocked: return "blocked"
            default: break
            }
        }
        let lower = message.lowercased()
        let marks = ["cloudflare", "just a moment", "cf-chl", "http 403", "http 503", "captcha"]
        return marks.contains { lower.contains($0) } ? "suspect-challenge" : "error"
    }
}

private final class Once: @unchecked Sendable {
    private let lock = NSLock()
    private var done = false

    func claim() -> Bool {
        lock.lock()
        defer { lock.unlock() }
        if done {
            return false
        }
        done = true
        return true
    }
}

/// Runs one step of the chain with a time limit. A script that hangs cannot be cancelled, so the step is abandoned.
func step<T: Sendable>(
    _ name: String, seconds: Double = 45, _ work: @escaping @Sendable () async throws -> T
) async throws -> T {
    let once = Once()
    return try await withCheckedThrowingContinuation { continuation in
        let task = Task {
            do {
                let value = try await work()
                if once.claim() {
                    continuation.resume(returning: value)
                }
            } catch let failure as StepFailure {
                if once.claim() {
                    continuation.resume(throwing: failure)
                }
            } catch {
                if once.claim() {
                    continuation.resume(throwing: StepFailure(name, error))
                }
            }
        }
        Task {
            try? await Task.sleep(for: .seconds(seconds))
            if once.claim() {
                task.cancel()
                continuation.resume(throwing: StepFailure(name, "no answer in \(Int(seconds)) s"))
            }
        }
    }
}

enum LiveNet {
    /// `SourcesAddSheet.fetchText`.
    static func fetchText(_ url: URL) async -> String? {
        var request = URLRequest(url: url, timeoutInterval: 20)
        request.setValue("application/json, application/atom+xml, */*", forHTTPHeaderField: "Accept")
        guard let (data, response) = try? await RepositoryRedirects.data(for: request),
              (response as? HTTPURLResponse).map({ (200 ..< 300).contains($0.statusCode) }) ?? true,
              data.count < 8_000_000 else { return nil }
        return String(data: data, encoding: .utf8)
    }

    /// `MediaRepoInput.normalize` (app target).
    static func normalize(_ text: String) -> URL? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.contains(" "),
              let url = URL(string: trimmed.contains("://") ? trimmed : "https://" + trimmed),
              ["http", "https"].contains(url.scheme?.lowercased() ?? ""), url.host?.contains(".") == true
        else { return nil }
        return url
    }

    /// The image type by its first bytes, or nil.
    static func imageKind(_ data: Data) -> String? {
        let head = [UInt8](data.prefix(16))
        guard head.count >= 12 else { return nil }
        if head.starts(with: [0xFF, 0xD8, 0xFF]) {
            return "jpeg"
        }
        if head.starts(with: [0x89, 0x50, 0x4E, 0x47]) {
            return "png"
        }
        if head.starts(with: Array("GIF8".utf8)) {
            return "gif"
        }
        if head.starts(with: Array("RIFF".utf8)), Array(head[8 ..< 12]) == Array("WEBP".utf8) {
            return "webp"
        }
        if Array(head[4 ..< 8]) == Array("ftyp".utf8) {
            return "avif/heif"
        }
        if head.starts(with: Array("BM".utf8)) {
            return "bmp"
        }
        if head.starts(with: [0xFF, 0x0A]) || head.starts(with: [0, 0, 0, 0x0C, 0x4A, 0x58, 0x4C]) {
            return "jxl"
        }
        return nil
    }
}
