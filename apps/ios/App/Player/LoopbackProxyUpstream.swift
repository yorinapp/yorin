import Foundation
import MediaCore

/// The proxy's upstream side: one URLSession whose delegate runs on the proxy queue and streams each response to
/// its client connection. Playlists are read whole and rewritten; everything else is passed through as it arrives,
/// pausing the download while the client is behind.
final class ProxyUpstream: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let queue: DispatchQueue
    private var session: URLSession!
    private var exchanges: [Int: ProxyExchange] = [:]

    /// Unsent bytes above which the upstream task is suspended, and below which it resumes.
    static let highWater = 4 << 20
    static let lowWater = 1 << 20

    init(queue: DispatchQueue) {
        self.queue = queue
        super.init()
        let operations = OperationQueue()
        operations.underlyingQueue = queue
        operations.maxConcurrentOperationCount = 1
        let configuration = URLSessionConfiguration.default
        configuration.httpCookieStorage = .shared
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.httpMaximumConnectionsPerHost = 6
        session = URLSession(configuration: configuration, delegate: self, delegateQueue: operations)
    }

    /// Redirected addresses by the address asked for: later Range requests go to the final URL directly instead of
    /// walking the redirect chain again (a debrid link redirects to its CDN on every request). Dropped when the pinned
    /// address fails, so the original resolves again.
    private var pins: [URL: URL] = [:]

    /// Forwards `request` for `connection`; `proxy` maps an upstream URL found in a playlist to a proxied one.
    /// `responseHeaders` are the add-on's `proxyHeaders.response`, added to the answer.
    func start(
        _ request: URLRequest,
        connection: ProxyConnection,
        responseHeaders: [String: String] = [:],
        browserAgent: Bool = false,
        proxy: @escaping (URL) -> URL
    ) {
        begin(
            ProxyAttempt(
                request: request, connection: connection, responseHeaders: responseHeaders, browserAgent: browserAgent,
                proxy: proxy
            )
        )
    }

    private func begin(_ attempt: ProxyAttempt) {
        var asked = attempt.request
        var usedPin = false
        if !attempt.skipPin, let url = asked.url, url.fragment == nil, let pinned = pins[url] {
            asked.url = pinned
            usedPin = true
        }
        let task = session.dataTask(with: asked)
        let exchange = ProxyExchange(
            task: task, connection: attempt.connection, requestURL: attempt.request.url, proxy: attempt.proxy
        )
        exchange.attempt = attempt
        exchange.usedPin = usedPin
        exchange.extraHeaders = attempt.responseHeaders
        exchanges[task.taskIdentifier] = exchange
        attempt.connection.onClose = { [weak self, weak task] in
            guard let self, let task else { return }
            queue.async {
                task.cancel()
                self.exchanges[task.taskIdentifier] = nil
            }
        }
        task.resume()
    }

    /// Asks again for an exchange that had not answered yet.
    private func restart(_ exchange: ProxyExchange, change: (inout ProxyAttempt) -> Void) {
        guard var attempt = exchange.attempt else { return }
        change(&attempt)
        begin(attempt)
    }

    func urlSession(
        _: URLSession,
        dataTask: URLSessionDataTask,
        didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        guard let exchange = exchanges[dataTask.taskIdentifier] else {
            completionHandler(.cancel)
            return
        }
        if let http = response as? HTTPURLResponse, !exchange.headSent, let attempt = exchange.attempt {
            let status = http.statusCode
            let original = attempt.request.url
            if exchange.usedPin, status >= 400 {
                // The pinned address went bad: resolve the original again.
                if let original { pins[original] = nil }
                exchanges[dataTask.taskIdentifier] = nil
                completionHandler(.cancel)
                restart(exchange) { $0.skipPin = true }
                return
            }
            if StreamUserAgent.retriesWithPlainAgent(status: status), attempt.browserAgent, !attempt.plainAgent {
                if let host = original?.host {
                    PlainAgentHosts.shared.remember(host: host)
                }
                exchanges[dataTask.taskIdentifier] = nil
                completionHandler(.cancel)
                restart(exchange) {
                    $0.plainAgent = true
                    $0.request.setValue(nil, forHTTPHeaderField: "User-Agent")
                }
                return
            }
            if UpstreamRetry.shouldRetry(status: status, urlErrorCode: nil), !attempt.retried {
                exchanges[dataTask.taskIdentifier] = nil
                completionHandler(.cancel)
                restart(exchange) { $0.retried = true }
                return
            }
            if (200 ..< 300).contains(status), let original, original.fragment == nil, let final = http.url,
               final != original, final.scheme?.hasPrefix("http") == true {
                pins[original] = final
                if pins.count > 64 {
                    pins.removeValue(forKey: pins.keys.first ?? original)
                }
            }
        }
        exchange.received(response, url: dataTask.originalRequest?.url)
        completionHandler(.allow)
    }

    func urlSession(_: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        exchanges[dataTask.taskIdentifier]?.received(data)
    }

    func urlSession(_: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        guard let exchange = exchanges.removeValue(forKey: task.taskIdentifier) else { return }
        if let error, !exchange.headSent, let attempt = exchange.attempt {
            let code = (error as? URLError)?.errorCode ?? (error as NSError).code
            if exchange.usedPin, code != NSURLErrorCancelled {
                if let original = attempt.request.url { pins[original] = nil }
                restart(exchange) { $0.skipPin = true }
                return
            }
            if !attempt.retried, UpstreamRetry.shouldRetry(status: nil, urlErrorCode: code) {
                restart(exchange) { $0.retried = true }
                return
            }
        }
        exchange.finished(error: error)
    }
}

/// What an upstream request needs to be asked again: one retry on a timeout, a reset or a 5xx, one with the platform's
/// own User-Agent after a 403 or 428 on the browser one, and the original address after a pinned one failed.
struct ProxyAttempt {
    var request: URLRequest
    let connection: ProxyConnection
    var responseHeaders: [String: String]
    /// The request carries the browser User-Agent the proxy added.
    var browserAgent: Bool
    let proxy: (URL) -> URL
    var skipPin = false
    var retried = false
    var plainAgent = false
}

/// One forwarded request.
final class ProxyExchange: @unchecked Sendable {
    let task: URLSessionDataTask
    let connection: ProxyConnection
    let proxy: (URL) -> URL
    /// The upstream URL as asked for, with the fragment that names a DASH representation.
    let requestURL: URL?
    private var playlistURL: URL?
    private var playlistBody = Data()
    fileprivate(set) var headSent = false
    var attempt: ProxyAttempt?
    var usedPin = false
    /// The add-on's `proxyHeaders.response`, added to the answer's head (never the framing headers).
    var extraHeaders: [String: String] = [:]
    private var pending = 0
    private var suspended = false
    private var status = 502
    private var responseHeaders: [String: String] = [:]

    init(task: URLSessionDataTask, connection: ProxyConnection, requestURL: URL?, proxy: @escaping (URL) -> URL) {
        self.task = task
        self.connection = connection
        self.requestURL = requestURL
        self.proxy = proxy
    }

    func received(_ response: URLResponse, url: URL?) {
        let http = response as? HTTPURLResponse
        // `file:` URLs (the debug fixtures) answer without HTTP.
        status = http?.statusCode ?? 200
        let url = response.url ?? url ?? URL(fileURLWithPath: "/")
        let type = http?.value(forHTTPHeaderField: "Content-Type") ?? response.mimeType
        if let http {
            responseHeaders = Self.forwardedHeaders(http)
        } else {
            responseHeaders["Content-Type"] = response.mimeType ?? "application/octet-stream"
            if response.expectedContentLength >= 0 {
                responseHeaders["Content-Length"] = String(response.expectedContentLength)
            }
        }
        if (200 ..< 300).contains(status), status != 206, HLSProxyRewriter.mayBePlaylist(contentType: type, url: url) {
            playlistURL = url
            return
        }
        sendHead(headers: responseHeaders)
    }

    func received(_ data: Data) {
        if playlistURL != nil {
            playlistBody.append(data)
            // A video with a vague type (debrid links often have no extension): stream it instead of holding it
            guard HLSProxyRewriter.cannotBePlaylist(playlistBody.prefix(64)) else { return }
            playlistURL = nil
            sendHead(headers: responseHeaders)
            let buffered = playlistBody
            playlistBody = Data()
            forward(buffered)
            return
        }
        forward(data)
    }

    private func forward(_ data: Data) {
        pending += data.count
        if pending > ProxyUpstream.highWater, !suspended {
            suspended = true
            task.suspend()
        }
        connection.send(data) { [weak self] in
            guard let self else { return }
            connection.proxy.queue.async { self.sent(data.count) }
        }
    }

    func finished(error: Error?) {
        if let playlistURL {
            sendPlaylist(from: playlistURL)
            return
        }
        guard headSent else {
            connection.respondError(error == nil ? status : 502)
            return
        }
        // Close once everything queued has gone out.
        connection.send(Data()) { [connection] in connection.close() }
    }

    private func sent(_ count: Int) {
        pending -= count
        if suspended, pending < ProxyUpstream.lowWater {
            suspended = false
            task.resume()
        }
    }

    private func sendPlaylist(from url: URL) {
        if DashManifest.isManifest(playlistBody) {
            sendDash(from: url)
            return
        }
        guard HLSProxyRewriter.isPlaylist(playlistBody) else {
            // Not a playlist after all (a segment with a vague type): pass it on unchanged.
            sendHead(headers: responseHeaders, length: playlistBody.count)
            connection.send(playlistBody) { [connection] in connection.close() }
            return
        }
        let text = String(bytes: playlistBody, encoding: .utf8) ?? String(bytes: playlistBody, encoding: .isoLatin1) ??
            ""
        let rewritten = Data(HLSProxyRewriter.rewrite(text, playlistURL: url, proxy: proxy).utf8)
        status = 200
        sendHead(headers: ["Content-Type": "application/vnd.apple.mpegurl"], length: rewritten.count)
        connection.send(rewritten) { [connection] in connection.close() }
    }

    /// A DASH manifest as HLS: the master playlist, or the media playlist of the representation in the fragment.
    private func sendDash(from url: URL) {
        let manifestURL = (requestURL ?? url).withoutFragment
        let marker = "yorin-dash="
        let fragment = requestURL?.fragment
        let playlist: String? = if let fragment, fragment.hasPrefix(marker) {
            DashManifest.mediaPlaylist(
                playlistBody, url: manifestURL,
                representation: String(fragment.dropFirst(marker.count)).removingPercentEncoding ?? ""
            )
        } else {
            DashManifest.master(playlistBody, url: manifestURL) { id in
                var parts = URLComponents(url: manifestURL, resolvingAgainstBaseURL: false)
                parts?.fragment = marker + (id.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? id)
                return parts?.url ?? manifestURL
            }
        }
        guard let playlist else {
            connection.respondError(502)
            return
        }
        let rewritten = Data(HLSProxyRewriter.rewrite(playlist, playlistURL: manifestURL, proxy: proxy).utf8)
        status = 200
        sendHead(headers: ["Content-Type": "application/vnd.apple.mpegurl"], length: rewritten.count)
        connection.send(rewritten) { [connection] in connection.close() }
    }

    private func sendHead(headers: [String: String], length: Int? = nil) {
        guard !headSent else { return }
        headSent = true
        var headers = headers
        let framing: Set = ["content-length", "content-range", "connection", "transfer-encoding", "content-encoding"]
        for (name, value) in extraHeaders where !framing.contains(name.lowercased()) {
            headers[name] = value
        }
        if let length {
            headers["Content-Length"] = String(length)
            headers["Content-Range"] = nil
        }
        headers["Connection"] = "close"
        var head = "HTTP/1.1 \(status) \(HTTPURLResponse.localizedString(forStatusCode: status))\r\n"
        for (name, value) in headers.sorted(by: { $0.key < $1.key }) {
            head += "\(name): \(value)\r\n"
        }
        head += "\r\n"
        connection.send(Data(head.utf8)) {}
    }

    /// Type, length, range and caching headers. The length is dropped when the body was compressed, as URLSession
    /// hands over the decoded bytes; the connection then ends the body.
    static func forwardedHeaders(_ response: HTTPURLResponse) -> [String: String] {
        var result: [String: String] = [:]
        let compressed = response.value(forHTTPHeaderField: "Content-Encoding").map { $0 != "identity" } ?? false
        for name in ["Content-Type", "Content-Length", "Content-Range", "Accept-Ranges", "Last-Modified", "ETag"] {
            if compressed, name == "Content-Length" || name == "Content-Range" {
                continue
            }
            if let value = response.value(forHTTPHeaderField: name) {
                result[name] = value
            }
        }
        if result["Accept-Ranges"] == nil, result["Content-Range"] != nil {
            result["Accept-Ranges"] = "bytes"
        }
        return result
    }
}

private extension URL {
    var withoutFragment: URL {
        var parts = URLComponents(url: self, resolvingAgainstBaseURL: false)
        parts?.fragment = nil
        return parts?.url ?? self
    }
}
