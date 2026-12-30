import Foundation

/// The Mihon extension host running on this device (docs/ios-on-device-extensions.md): one call, a method name and
/// a JSON object in, the answer's `result` out. The app's implementation runs the host in the in-process Java VM;
/// tests use a fake.
public protocol LocalExtensionHost: Sendable {
    /// The JSON of the answer's `result`; throws `LocalExtensionError` for an `error` answer.
    func call(_ method: String, json: Data) async throws -> Data
    /// The last failed HTTP answer the host's client got from `host`: status, key headers, first 2 KB of the body.
    /// The host reports a failed request as "HTTP n" only; this is what the check classifier reads. nil when unknown.
    func lastFailure(host: String) -> LocalHostFailure?
    /// Gives the host the cookies of a passed check (`cookies` call with `set`), for a host whose HTTP client is not
    /// this
    /// app's (a connected Yorin server). The on-device host shares the app's cookie storage, so it does nothing.
    func passCookies(_ cookies: [HTTPCookie], for site: URL) async
}

public extension LocalExtensionHost {
    func lastFailure(host _: String) -> LocalHostFailure? {
        nil
    }

    func passCookies(_: [HTTPCookie], for _: URL) async {}
}

/// A failed HTTP answer as the app's native client saw it.
public struct LocalHostFailure: Equatable, Sendable {
    public var status: Int
    public var headers: [String: String]
    public var body: String
    /// The host says the answer is a Cloudflare check (`http.cloudflare` in an error answer).
    public var cloudflare: Bool

    public init(status: Int, headers: [String: String], body: String, cloudflare: Bool = false) {
        self.status = status
        self.headers = headers
        self.body = body
        self.cloudflare = cloudflare
    }

    /// `{"status": n, "headers": {…}, "body": "…"}`.
    public static func decode(_ data: Data) -> LocalHostFailure? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let status = (object["status"] as? NSNumber)?.intValue else { return nil }
        return LocalHostFailure(
            status: status,
            headers: object["headers"] as? [String: String] ?? [:],
            body: object["body"] as? String ?? "",
            cloudflare: object["cloudflare"] as? Bool ?? false
        )
    }
}

/// Host calls through the per-host check gate and rate-limit pause, at the Swift boundary. A failed request comes
/// back as `LocalExtensionError(code: "http")`; the failure the native client noted for the site (status, headers,
/// snippet) is classified like any answer. A check is passed in the WebView, whose cookies and User-Agent the native
/// client sends from then on, and the call is made once more.
public enum LocalHostGate {
    public static func call(
        host: any LocalExtensionHost,
        site: URL?,
        method: String,
        json: Data,
        resilience: SourceResilienceCoordinator = .shared
    ) async throws -> Data {
        guard let site, let siteHost = site.host, await resilience.canResolve else {
            return try await host.call(method, json: json)
        }
        try await resilience.beforeRequest(url: site, kind: SourceRequestKind.current)
        do {
            return try await host.call(method, json: json)
        } catch let error as LocalExtensionError {
            guard let status = error.httpStatus ?? error.http?.status else { throw error }
            let failure = error.http ?? host.lastFailure(host: siteHost)
                ?? LocalHostFailure(status: status, headers: [:], body: error.message)
            var outcome = try await resilience.inspect(
                url: site, status: failure.status, headers: failure.headers, body: Data(failure.body.utf8)
            )
            // A server's host says so itself (`http.cloudflare`): that is a check even when the snippet is too short
            // for the classifier.
            if failure.cloudflare, outcome != .blocked, outcome != .challenge,
               failure.status == 403 || failure.status == 503 || failure.status == 429 {
                outcome = .challenge
            }
            guard outcome == .challenge else { throw error }
            let before = Self.clearance(for: site)
            try await resilience.resolve(
                url: site, userAgent: HTTPClient.defaultUserAgent, before: before, retried: false
            )
            await host.passCookies(HTTPCookieStorage.shared.cookies(for: site) ?? [], for: site)
            do {
                return try await host.call(method, json: json)
            } catch let again as LocalExtensionError where again.httpStatus != nil || again.http != nil {
                try await resilience.resolve(
                    url: site, userAgent: HTTPClient.defaultUserAgent, before: before, retried: true
                )
                await host.passCookies(HTTPCookieStorage.shared.cookies(for: site) ?? [], for: site)
                throw again
            }
        }
    }

    private static func clearance(for site: URL) -> String? {
        (HTTPCookieStorage.shared.cookies(for: site) ?? []).first { $0.name == CloudflareChallenge.clearanceCookie }?
            .value
    }
}

/// An `error` answer of the host: its code (`network`, `http`, `unsupported`, `untrusted`, `unknownSource`, …) and
/// message.
public struct LocalExtensionError: Error, Equatable, Sendable, LocalizedError {
    public let code: String
    public let message: String
    /// The `http` part of an error answer: status, key headers, a snippet of the body and whether it is a Cloudflare
    /// check. nil when the host sent none (only "HTTP n" in `message`).
    public let http: LocalHostFailure?

    public init(code: String, message: String, http: LocalHostFailure? = nil) {
        self.code = code
        self.message = message
        self.http = http
    }

    public var errorDescription: String? {
        message
    }

    /// The status of an `http` error ("HTTP 429"), which is all the host says of a failed request.
    public var httpStatus: Int? {
        guard code == "http" else { return nil }
        let digits = message.drop { !$0.isNumber }.prefix { $0.isNumber }
        return Int(digits)
    }
}

public extension LocalExtensionHost {
    /// Calls `method` with `args` (a JSON object) and decodes the result as `T`.
    func call<T: Decodable>(_ method: String, _ args: [String: any Sendable] = [:], as _: T.Type) async throws -> T {
        let json = try JSONSerialization.data(withJSONObject: args)
        let data = try await call(method, json: json)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

/// Splits a host answer (`{"result": …}` or `{"error": {code, message}}`) into the result's JSON or the error.
public enum LocalExtensionAnswer {
    public static func result(_ answer: Data) throws -> Data {
        guard let object = try JSONSerialization
            .jsonObject(with: answer, options: [.fragmentsAllowed]) as? [String: Any]
        else { throw LocalExtensionError(code: "failed", message: "The extension host gave no answer") }
        if let error = object["error"] as? [String: Any] {
            throw LocalExtensionError(
                code: error["code"] as? String ?? "failed",
                message: error["message"] as? String ?? "The extension failed",
                http: (error["http"] as? [String: Any]).flatMap { part in
                    (try? JSONSerialization.data(withJSONObject: part)).flatMap(LocalHostFailure.decode)
                }
            )
        }
        return try JSONSerialization.data(withJSONObject: object["result"] ?? NSNull(), options: [.fragmentsAllowed])
    }
}
