import Foundation

/// How long each kind of lookup may take (`docs/streaming-reliability.md`, "Plan" 2).
public enum StreamTimeouts {
    /// A Stremio add-on.
    public static let addon: Duration = .seconds(25)
    /// An add-on served by the Yorin engine (it checks dozens of sites).
    public static let engineAddon: Duration = .seconds(60)
    /// A JS provider (Nuvio, SkyStream).
    public static let provider: Duration = .seconds(30)
    /// Finding an anime's ids, before any provider's own timer starts.
    public static let animeIDLookup: Duration = .seconds(8)
}

/// The User-Agent rules for add-on calls and stream requests (Plan 3).
public enum StreamUserAgent {
    /// What add-on HTTP calls send.
    public static func addon(version: String) -> String {
        "Yorin/\(version)"
    }

    /// For streams that name no User-Agent: a common desktop browser's (many hosts refuse empty or library agents).
    public static let browser =
        "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.4 Safari/605.1.15"

    /// The agent a stream request sends: its own header when it has one (any case), else the browser's.
    public static func headers(for headers: [String: String]) -> [String: String] {
        if headers.keys.contains(where: { $0.lowercased() == "user-agent" }) {
            return headers
        }
        var withAgent = headers
        withAgent["User-Agent"] = browser
        return withAgent
    }

    /// A host that answers 403 or 428 may dislike the browser agent: ask once more with none (the platform's own).
    public static func retriesWithPlainAgent(status: Int) -> Bool {
        status == 403 || status == 428
    }
}

/// Hosts that refused the browser User-Agent this session: their requests go out with the plain one.
public final class PlainAgentHosts: @unchecked Sendable {
    public static let shared = PlainAgentHosts()

    private let lock = NSLock()
    private var hosts: Set<String> = []

    public init() {}

    public func remember(host: String) {
        lock.withLock { _ = hosts.insert(host.lowercased()) }
    }

    public func contains(host: String) -> Bool {
        lock.withLock { hosts.contains(host.lowercased()) }
    }

    /// `headers` for a request to `host`: the browser agent added unless the stream has one or the host was
    /// remembered.
    public func headers(for headers: [String: String], host: String?) -> [String: String] {
        if let host, contains(host: host) {
            return headers
        }
        return StreamUserAgent.headers(for: headers)
    }
}

/// Adds the add-on User-Agent to every call that doesn't have one.
public struct UserAgentMediaHTTP: MediaHTTP {
    private let inner: any MediaHTTP
    private let userAgent: String

    public init(inner: any MediaHTTP, userAgent: String) {
        self.inner = inner
        self.userAgent = userAgent
    }

    public func get(_ url: String, headers: [String: String]) async throws -> MediaHTTPResponse {
        try await inner.get(url, headers: tagged(headers))
    }

    public func send(
        _ method: MediaHTTPMethod,
        _ url: String,
        headers: [String: String],
        body: Data?
    ) async throws -> MediaHTTPResponse {
        try await inner.send(method, url, headers: tagged(headers), body: body)
    }

    private func tagged(_ headers: [String: String]) -> [String: String] {
        guard !headers.keys.contains(where: { $0.lowercased() == "user-agent" }) else { return headers }
        var out = headers
        out["User-Agent"] = userAgent
        return out
    }
}

/// When the loopback proxy asks upstream a second time (Plan 5): one retry on a timeout, a reset or a 5xx.
public enum UpstreamRetry {
    public static func shouldRetry(status: Int?, urlErrorCode: Int?) -> Bool {
        if let status {
            return (500 ..< 600).contains(status)
        }
        guard let urlErrorCode else { return false }
        return [NSURLErrorTimedOut, NSURLErrorNetworkConnectionLost, NSURLErrorCannotConnectToHost,
                NSURLErrorSecureConnectionFailed].contains(urlErrorCode)
    }
}

/// The next id reference to ask an add-on with when one returned no streams (Plan 2): kitsu, then mal, then
/// IMDb `tt:S:E` (the order the app collects them in, each tried once).
public enum AnimeRefFallback {
    public static func order(_ refs: [String]) -> [String] {
        func rank(_ ref: String) -> Int {
            let lower = ref.lowercased()
            if lower.hasPrefix("kitsu:") { return 0 }
            if lower.hasPrefix("mal:") { return 1 }
            if lower.hasPrefix("anilist:") { return 2 }
            if lower.hasPrefix("tt") { return 3 }
            return 4
        }
        var seen = Set<String>()
        return refs.filter { seen.insert($0).inserted }.enumerated()
            .sorted { (rank($0.element), $0.offset) < (rank($1.element), $1.offset) }.map(\.element)
    }

    /// Runs `ask` with each ref in turn until one returns something; the last answer (or error) otherwise.
    public static func firstAnswer<Answer: Sendable>(
        _ refs: [String],
        isEmpty: @Sendable (Answer) -> Bool,
        ask: @Sendable (String) async throws -> Answer
    ) async throws -> Answer? {
        var last: Answer?
        var lastError: (any Error)?
        for ref in order(refs) {
            try Task.checkCancellation()
            do {
                let answer = try await ask(ref)
                if !isEmpty(answer) {
                    return answer
                }
                last = answer
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                lastError = error
            }
        }
        if let last {
            return last
        }
        if let lastError {
            throw lastError
        }
        return nil
    }
}
