import Foundation
import Network
import TranslationCore
@testable import TranslationRuntime

/// A tiny HTTP server on localhost for the integration tests: it answers like each provider family would and records
/// what it was sent. Replies translate by prefixing "[xx] " so order and count are checkable.
final class MockProviderServer: @unchecked Sendable {
    struct Seen: @unchecked Sendable {
        var method: String
        var path: String
        var headers: [String: String]
        var body: Data
        var json: [String: Any]? {
            (try? JSONSerialization.jsonObject(with: body)) as? [String: Any]
        }
    }

    private let listener: NWListener
    private let queue = DispatchQueue(label: "mock-server")
    private let lock = NSLock()
    private var _seen: [Seen] = []
    /// Fail the first N requests with this status (to test retry).
    var failFirst: (count: Int, status: Int) = (0, 500)
    var port: UInt16 = 0

    var seen: [Seen] {
        lock.lock(); defer { lock.unlock() }; return _seen
    }

    init() throws {
        listener = try NWListener(using: .tcp, on: .any)
    }

    func start() async throws {
        listener.newConnectionHandler = { [weak self] c in self?.handle(c) }
        try await withCheckedThrowingContinuation { (k: CheckedContinuation<Void, Error>) in
            nonisolated(unsafe) var resumed = false
            listener.stateUpdateHandler = { state in
                switch state {
                case .ready where !resumed: resumed = true; k.resume()
                case let .failed(e) where !resumed: resumed = true; k.resume(throwing: e)
                default: break
                }
            }
            listener.start(queue: queue)
        }
        port = listener.port?.rawValue ?? 0
    }

    func stop() {
        listener.cancel()
    }

    private func handle(_ c: NWConnection) {
        c.start(queue: queue)
        receive(c, buffer: Data())
    }

    private func receive(_ c: NWConnection, buffer: Data) {
        c.receive(minimumIncompleteLength: 1, maximumLength: 1 << 20) { [weak self] data, _, done, error in
            guard let self else { return }
            var buf = buffer
            if let data {
                buf.append(data)
            }
            if let req = parse(buf) {
                respond(c, req)
            } else if error == nil, !done {
                receive(c, buffer: buf)
            } else {
                c.cancel()
            }
        }
    }

    private func parse(_ data: Data) -> Seen? {
        guard let end = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        let head = String(decoding: data[..<end.lowerBound], as: UTF8.self)
        let lines = head.components(separatedBy: "\r\n")
        let first = lines[0].split(separator: " ")
        guard first.count >= 2 else { return nil }
        var headers: [String: String] = [:]
        for l in lines.dropFirst() {
            if let i = l.firstIndex(of: ":") {
                headers[l[..<i].lowercased()] = l[l.index(after: i)...].trimmingCharacters(in: .whitespaces)
            }
        }
        let length = Int(headers["content-length"] ?? "0") ?? 0
        let body = data[end.upperBound...]
        guard body.count >= length else { return nil }
        return Seen(method: String(first[0]), path: String(first[1]), headers: headers, body: Data(body.prefix(length)))
    }

    private func respond(_ c: NWConnection, _ req: Seen) {
        lock.lock()
        _seen.append(req)
        let n = _seen.count
        lock.unlock()
        var status = 200
        var out = Data()
        if n <= failFirst.count {
            status = failFirst.status
            out = Data(#"{"error":{"message":"boom"}}"#.utf8)
        } else {
            (status, out) = answer(req)
        }
        let head = "HTTP/1.1 \(status) X\r\nContent-Type: application/json\r\nContent-Length: \(out.count)\r\nConnection: close\r\n\r\n"
        c.send(content: Data(head.utf8) + out, completion: .contentProcessed { _ in c.cancel() })
    }

    /// The `t` entries of the user message in the request, as (id, text).
    private func userEntries(_ user: String) -> [(Int, String)] {
        guard let d = user.data(using: .utf8), let o = (try? JSONSerialization.jsonObject(with: d)) as? [String: Any],
              let t = o["t"] as? [[String: Any]] else { return [] }
        return t.compactMap { e in (e["id"] as? Int).flatMap { id in (e["text"] as? String).map { (id, $0) } } }
    }

    private func replyJSON(_ user: String, reverse: Bool = false) -> String {
        var items = userEntries(user).map { #"{"id":\#($0.0),"text":\#(TranslationLLM.jsonString("[xx] " + $0.1))}"# }
        if reverse {
            items.reverse()
        }
        return #"{"t":[\#(items.joined(separator: ","))]}"#
    }

    private func answer(_ req: Seen) -> (Int, Data) {
        let json = req.json ?? [:]
        func enc(_ o: Any) -> Data {
            (try? JSONSerialization.data(withJSONObject: o)) ?? Data()
        }
        if req.path.hasSuffix("/chat/completions") {
            let msgs = json["messages"] as? [[String: Any]] ?? []
            let user = msgs.last?["content"] as? String ?? ""
            // A code fence and prose around it, and entries out of order: the parser must cope.
            let text = "Sure!\n```json\n" + replyJSON(user, reverse: true) + "\n```"
            return (200, enc(["choices": [["message": ["content": text]]]]))
        }
        if req.path.hasSuffix("/messages") {
            let user = ((json["messages"] as? [[String: Any]])?.last?["content"] as? String) ?? ""
            return (200, enc(["content": [["type": "text", "text": replyJSON(user)]]]))
        }
        if req.path.contains(":generateContent") {
            let parts = (((json["contents"] as? [[String: Any]])?.last?["parts"]) as? [[String: Any]]) ?? []
            let user = parts.first?["text"] as? String ?? ""
            return (200, enc(["candidates": [["content": ["parts": [["text": replyJSON(user)]]]]]]))
        }
        if req.path.hasSuffix("/v2/translate") {
            let texts = json["text"] as? [String] ?? []
            return (200, enc(["translations": texts.map { ["text": "[xx] " + $0, "detected_source_language": "JA"] }]))
        }
        if req.path.hasSuffix("/models") {
            return (200, enc(["data": [["id": "model-b"], ["id": "model-a"]]]))
        }
        if req.path.contains("translate_a/single") {
            // Google free: echo the q parameter back with a prefix, one sentence chunk per part.
            let q = String(decoding: req.body, as: UTF8.self).dropFirst(2)
            let text = (q.removingPercentEncoding ?? "")
            let parts = text.components(separatedBy: "\n|||\n")
            let chunks = parts.enumerated().map { i, p -> [Any] in
                [("[xx] " + p) + (i < parts.count - 1 ? "\n|||\n" : ""), p, NSNull(), NSNull(), 1]
            }
            return (200, enc([chunks, NSNull(), "ja"]))
        }
        return (404, Data(#"{"error":"no route"}"#.utf8))
    }
}

/// Sends every request to the mock server, keeping the path (so the real URLSession and the real request shapes
/// are exercised, against a local address).
struct RewritingHTTP: TranslationHTTP {
    let port: UInt16
    let inner = URLSessionTranslationHTTP(timeout: 10)
    func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        var r = request
        guard let url = request.url,
              var c = URLComponents(url: url, resolvingAgainstBaseURL: false)
        else { return try await inner.send(request) }
        c.scheme = "http"
        c.host = "127.0.0.1"
        c.port = Int(port)
        r.url = c.url
        return try await inner.send(r)
    }
}
