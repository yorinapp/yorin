import Foundation
import TranslationCore

/// One batch handed to a backend: the protected texts, the lines just before them (for context; LLM backends only
/// use them), the languages (`auto` for Detect) and what is being translated.
public struct TranslationJob: Sendable {
    public var texts: [String]
    public var context: [String]
    public var source: String
    public var target: String
    public var kind: TranslationContentKind

    public init(texts: [String], context: [String], source: String, target: String, kind: TranslationContentKind) {
        self.texts = texts
        self.context = context
        self.source = source
        self.target = target
        self.kind = kind
    }
}

/// Why a translation stopped. `message` is what the app shows; it never holds a key.
public enum TranslationError: Error, Equatable, Sendable {
    case rateLimited(String)
    case http(Int, String)
    case network(String)
    case badReply(String)
    case needsKey
    case unsupported(String)
    case unavailable(String)

    public var message: String {
        switch self {
        case let .rateLimited(m), let .network(m), let .badReply(m), let .unsupported(m), let .unavailable(m): m
        case let .http(code, m): m.isEmpty ? "The service answered \(code)." : m
        case .needsKey: "This provider needs a key."
        }
    }
}

/// A way to translate: Online, a provider with the user's key, or the device's own engine. Backends are stateless
/// apart from what they were built with (a key, a model).
public protocol TranslationBackend: Sendable {
    /// The engine id in the cache key: `google`, a provider id, `apple`, …
    var engineID: String { get }
    /// The model in the cache key (`""` when there is none).
    var model: String { get }
    var batchOptions: TranslationBatchOptions { get }
    /// How many batches may run at once.
    var parallelism: Int { get }
    /// One translated text per input text, in order.
    func translate(_ job: TranslationJob) async throws -> [String]
    /// Whether a result goes into the cache (a local model's line that failed twice comes back unchanged and is not).
    func shouldCache(input: String, output: String) -> Bool
}

public extension TranslationBackend {
    func shouldCache(input _: String, output _: String) -> Bool {
        true
    }
}

/// The network, so tests can answer without one.
public protocol TranslationHTTP: Sendable {
    func send(_ request: URLRequest) async throws -> (data: Data, status: Int)
}

public struct URLSessionTranslationHTTP: TranslationHTTP {
    private let session: URLSession

    public init(timeout: TimeInterval = 60) {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = timeout
        configuration.waitsForConnectivity = false
        session = URLSession(configuration: configuration)
    }

    public func send(_ request: URLRequest) async throws -> (data: Data, status: Int) {
        do {
            let (data, response) = try await session.data(for: request)
            return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as URLError where error.code == .cancelled {
            throw CancellationError()
        } catch {
            throw TranslationError.network(error.localizedDescription)
        }
    }
}

extension TranslationHTTPRequest {
    /// The request as `URLRequest`; the body is the JSON object.
    func urlRequest() throws -> URLRequest {
        guard let url = URL(string: url) else { throw TranslationError.unsupported("The address isn't valid.") }
        var r = URLRequest(url: url)
        r.httpMethod = method
        for (k, v) in headers {
            r.setValue(v, forHTTPHeaderField: k)
        }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }
}

enum HTTPSupport {
    /// An error from a status and body: the provider's own message when the body has one.
    static func failure(status: Int, data: Data) -> TranslationError {
        let message = providerMessage(data)
        if status == 429 {
            return .rateLimited(message.isEmpty ? "Rate limited. Try again in a minute." : message)
        }
        return .http(status, message)
    }

    /// `error.message` / `message` / `error` text from an error body, cut to a line.
    static func providerMessage(_ data: Data) -> String {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return "" }
        var text = ""
        if let e = object["error"] as? [String: Any] {
            text = e["message"] as? String ?? ""
        } else if let e = object["error"] as? String {
            text = e
        } else if let m = object["message"] as? String {
            text = m
        }
        return String(text.prefix(300))
    }
}
