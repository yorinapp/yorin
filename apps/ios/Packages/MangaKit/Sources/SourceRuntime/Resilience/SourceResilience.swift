import Foundation

/// The pure rules of `contracts/fixtures/sources/resilience` (bot checks, blocks, rate limits, empty lists).
/// Every platform implements the same rules and runs the same case files.
public enum ResilienceTimings {
    public static let hiddenAttemptSeconds: Double = 10
    public static let dismissCooldownSeconds: Double = 300
    public static let defaultRetryAfterSeconds = 30
    public static let minRetryAfterSeconds = 1
    public static let maxRetryAfterSeconds = 300
    public static let downloadRetriesAfterPause = 1
    public static let bodySniffBytes = 16384
}

/// What an answer from a source's site means.
public enum ResponseOutcome: Equatable, Sendable {
    case ok
    case challenge
    case blocked
    case rateLimited(retryAfterSeconds: Int)
    case httpError(status: Int)
}

public enum SourceResilience {
    private static let checkMarks = ["just a moment", "cf-chl", "challenge-platform", "turnstile"]
    private static let blockMarks = [
        "sorry, you have been blocked", "you are unable to access", "cf-error-details", "error code: 1020",
        "access denied | ",
    ]
    private static let challengeStatuses = [403, 429, 503]

    /// `classify(response)`: rules 1 to 8 of the README. Header names are matched without case.
    public static func classify(
        status: Int,
        headers: [String: String],
        body: Data,
        now: Date = Date()
    ) -> ResponseOutcome {
        if (100 ..< 400).contains(status) {
            return .ok
        }
        // Cloudflare's origin errors (520 to 527): the site is down. Their pages carry `cf-error-details` like a
        // refusal.
        if (520 ... 527).contains(status) {
            return .httpError(status: status)
        }
        let head = String(decoding: body.prefix(ResilienceTimings.bodySniffBytes), as: UTF8.self).lowercased()
        let checkMark = checkMarks.contains(where: head.contains)
        let blockPage = !checkMark && blockMarks.contains(where: head.contains)
        let isCheckStatus = challengeStatuses.contains(status)
        if isCheckStatus, header(headers, "cf-mitigated")?.lowercased() == "challenge" {
            return .challenge
        }
        if blockPage {
            return .blocked
        }
        if isCheckStatus, checkMark {
            return .challenge
        }
        if status == 403 || status == 503,
           header(headers, "server")?.lowercased().contains("cloudflare") == true,
           header(headers, "content-type")?.lowercased().contains("text/html") == true {
            return .challenge
        }
        let retryAfter = header(headers, "retry-after")
        if status == 429 || (status == 503 && retryAfter != nil) {
            return .rateLimited(retryAfterSeconds: retryAfterSeconds(retryAfter, now: now))
        }
        return .httpError(status: status)
    }

    public static func classify(_ response: HTTPURLResponse, body: Data, now: Date = Date()) -> ResponseOutcome {
        var headers: [String: String] = [:]
        for (key, value) in response.allHeaderFields {
            if let key = key as? String {
                headers[key] = "\(value)"
            }
        }
        return classify(status: response.statusCode, headers: headers, body: body, now: now)
    }

    private static func header(_ headers: [String: String], _ name: String) -> String? {
        headers.first { $0.key.lowercased() == name }?.value.trimmingCharacters(in: .whitespaces)
    }

    /// Seconds from `Retry-After` (digits or an IMF-fixdate), 30 when missing or unreadable, clamped to 1...300.
    public static func retryAfterSeconds(_ value: String?, now: Date) -> Int {
        var seconds = ResilienceTimings.defaultRetryAfterSeconds
        if let value = value?.trimmingCharacters(in: .whitespaces) {
            if !value.isEmpty, value.allSatisfy({ $0.isASCII && $0.isNumber }) {
                seconds = Int(value) ?? ResilienceTimings.maxRetryAfterSeconds
            } else if let date = httpDate(value) {
                seconds = Int((date.timeIntervalSince(now)).rounded(.up))
            }
        }
        return min(ResilienceTimings.maxRetryAfterSeconds, max(ResilienceTimings.minRetryAfterSeconds, seconds))
    }

    private static func httpDate(_ value: String) -> Date? {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(identifier: "GMT")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss 'GMT'"
        return formatter.date(from: value)
    }

    /// A cookie as the WebView holds it.
    public struct Cookie: Equatable, Sendable {
        public var name: String
        public var value: String
        public var domain: String
        /// Unix seconds; nil is a session cookie.
        public var expires: Double?

        public init(name: String, value: String, domain: String, expires: Double? = nil) {
            self.name = name
            self.value = value
            self.domain = domain
            self.expires = expires
        }
    }

    /// True when a new, unexpired `cf_clearance` covers the URL's host.
    public static func challengeSolved(cookies: [Cookie], url: URL, before: String?, now: Double) -> Bool {
        guard let host = url.host?.lowercased() else { return false }
        return cookies.contains { cookie in
            guard cookie.name == CloudflareChallenge.clearanceCookie, !cookie.value.isEmpty,
                  cookie.value != before else { return false }
            if let expires = cookie.expires, expires <= now {
                return false
            }
            var domain = cookie.domain.lowercased()
            if domain.hasPrefix(".") {
                domain.removeFirst()
            }
            return host == domain || host.hasSuffix("." + domain)
        }
    }

    /// What a source's list shows in place of the list.
    public enum ListState: Equatable, Sendable {
        case results
        case emptyFirstPage
        case empty
        case endOfList

        public var actions: [ListAction] {
            switch self {
            case .emptyFirstPage: [.retry, .openInWebView]
            case .empty: [.retry]
            case .results, .endOfList: []
            }
        }
    }

    public enum ListAction: String, Equatable, Sendable {
        case retry
        case openInWebView
    }

    public static func listState(page: Int, itemCount: Int, hasSite: Bool) -> ListState {
        if itemCount > 0 {
            return .results
        }
        if page > 1 {
            return .endOfList
        }
        return hasSite ? .emptyFirstPage : .empty
    }
}
