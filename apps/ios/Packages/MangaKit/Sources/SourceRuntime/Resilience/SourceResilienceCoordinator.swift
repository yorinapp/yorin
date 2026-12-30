import Foundation

/// Does the browser part of a check: the app implements it with a WKWebView.
public protocol SourceChallengeResolver: Sendable {
    /// Loads `url` in a hidden browser with `userAgent` for up to `timeout` seconds. Returns true when a new
    /// `cf_clearance` arrived; the browser's cookies and its real User-Agent are then copied for the host.
    func attemptHidden(url: URL, userAgent: String, before: String?, timeout: Double) async -> Bool
    /// Shows the visible WebView sheet, which closes itself when the clearance arrives. Returns false when the user
    /// closed it, or it ended still on a check.
    func showSheet(url: URL, userAgent: String, before: String?) async -> Bool
}

/// Whether a request browses or downloads, for the rate-limit pause. Downloads wait out a pause and retry once.
public enum SourceRequestKind {
    @TaskLocal public static var current = RateLimitPause.Kind.browse
}

/// The per-host gate and pause behind every source request: one check at a time, queued, a cooldown after a dismiss;
/// a pause after a 429. The browser work is the resolver's. Off until the app sets a resolver (tests and previews
/// never do), so a shared instance is safe as a default.
public actor SourceResilienceCoordinator {
    public static let shared = SourceResilienceCoordinator()

    private var resolver: (any SourceChallengeResolver)?
    private var gate = ChallengeGate()
    private var pause = RateLimitPause()
    private var waiters: [String: CheckedContinuation<Void, Error>] = [:]
    private var running: Set<String> = []

    public init() {}

    public func setResolver(_ resolver: (any SourceChallengeResolver)?) {
        self.resolver = resolver
    }

    private func now() -> Double {
        ProcessInfo.processInfo.systemUptime
    }

    // MARK: Before and after a request

    /// Call before sending. Throws when the host is paused (browsing), cooling down after a dismissed check, and
    /// waits while a check is running or a download's pause ends.
    public func beforeRequest(url: URL, kind: RateLimitPause.Kind) async throws {
        guard resolver != nil, let host = url.host?.lowercased() else { return }
        switch pause.request(host: host, kind: kind, at: now()) {
        case let .fail(_, seconds): throw HTTPError.rateLimited(seconds: seconds)
        case let .waitUntil(until):
            let wait = max(0, until - now())
            try await Task.sleep(for: .seconds(wait))
        default: break
        }
        let id = UUID().uuidString
        switch gate.request(host: host, id: id, at: now()) {
        case .fail: throw HTTPError.challengeDismissed(url: url)
        case .wait: try await park(id)
        default: break
        }
    }

    /// Reads an answer. Throws for a block or a rate limit; returns `.challenge` for the caller to resolve.
    public func inspect(
        url: URL,
        response: HTTPURLResponse,
        body: Data,
        attempt: Int = 1
    ) async throws -> ResponseOutcome {
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let key = key as? String {
                headers[key] = "\(value)"
            }
        }
        return try await inspect(url: url, status: response.statusCode, headers: headers, body: body, attempt: attempt)
    }

    public func inspect(
        url: URL,
        status: Int,
        headers: [String: String],
        body: Data,
        attempt: Int = 1
    ) async throws -> ResponseOutcome {
        let outcome = SourceResilience.classify(status: status, headers: headers, body: body)
        guard resolver != nil, let host = url.host?.lowercased() else { return outcome }
        switch outcome {
        case .blocked:
            throw HTTPError.blocked(url: url)
        case .rateLimited:
            let answer = pause.response(
                host: host, kind: SourceRequestKind.current, attempt: attempt,
                status: status, headers: headers, at: now()
            )
            switch answer {
            case let .fail(_, seconds): throw HTTPError.rateLimited(seconds: seconds)
            case let .retryAt(at):
                try await Task.sleep(for: .seconds(max(0, at - now())))
                return .rateLimited(retryAfterSeconds: 0)
            default: return outcome
            }
        default:
            return outcome
        }
    }

    // MARK: Challenges

    /// True when a resolver is set, so a challenge can be passed here.
    public var canResolve: Bool {
        resolver != nil
    }

    /// A request met a check. Returns when the clearance arrived (send the request again), throws
    /// `challengeDismissed` when the user dismissed the sheet or the host is cooling down.
    public func resolve(url: URL, userAgent: String, before: String?, retried: Bool) async throws {
        guard let host = url.host?.lowercased() else { return }
        let id = UUID().uuidString
        let answer = gate.challenge(host: host, id: id, retried: retried, at: now())
        switch answer {
        case .fail:
            throw HTTPError.challengeDismissed(url: url)
        case let .failQueued(ids, _):
            fail(ids, url: url, except: id)
            throw HTTPError.challengeDismissed(url: url)
        case .startHidden:
            Task { await self.run(host: host, url: url, userAgent: userAgent, before: before) }
            try await park(id)
        default:
            try await park(id)
        }
    }

    /// The user passed the check in their own WebView, or a clearance arrived another way.
    public func cleared(host: String) {
        let host = host.lowercased()
        guard case let .retry(ids) = gate.cleared(host: host, at: now()) else { return }
        for id in ids {
            waiters.removeValue(forKey: id)?.resume()
        }
    }

    private func run(host: String, url: URL, userAgent: String, before: String?) async {
        guard let resolver else {
            dismiss(host: host, url: url)
            return
        }
        if await resolver.attemptHidden(
            url: url, userAgent: userAgent, before: before, timeout: ResilienceTimings.hiddenAttemptSeconds
        ) {
            cleared(host: host)
            return
        }
        if case .showSheet = gate.tick(host: host, at: now() + ResilienceTimings.hiddenAttemptSeconds) {
            if await resolver.showSheet(url: url, userAgent: userAgent, before: before) {
                cleared(host: host)
            } else {
                dismiss(host: host, url: url)
            }
        } else {
            // Cleared by the user's own WebView while the hidden page ran.
        }
    }

    private func dismiss(host: String, url: URL) {
        // A hidden attempt that found no resolver goes straight to a dismissal.
        _ = gate.tick(host: host, at: now() + ResilienceTimings.hiddenAttemptSeconds)
        if case let .failQueued(ids, _) = gate.dismissed(host: host, at: now()) {
            fail(ids, url: url, except: nil)
        }
    }

    private func fail(_ ids: [String], url: URL, except: String?) {
        for id in ids where id != except {
            waiters.removeValue(forKey: id)?.resume(throwing: HTTPError.challengeDismissed(url: url))
        }
    }

    private func park(_ id: String) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
            waiters[id] = continuation
        }
    }
}
