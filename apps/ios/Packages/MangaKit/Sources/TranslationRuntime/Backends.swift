import Foundation
import TranslationCore

/// Online: Google's free web endpoint. The text goes to Google; nothing else.
public struct GoogleFreeBackend: TranslationBackend {
    public let engineID = "google"
    public let model = ""
    public let batchOptions = TranslationBatchOptions.online
    public let parallelism = 3
    private let http: any TranslationHTTP

    public init(http: any TranslationHTTP = URLSessionTranslationHTTP()) {
        self.http = http
    }

    public func translate(_ job: TranslationJob) async throws -> [String] {
        let sl = TranslationLanguages.googleCode(job.source)
        let tl = TranslationLanguages.googleCode(job.target)
        do {
            return try await send(job.texts, sl: sl, tl: tl)
        } catch TranslationGoogleError.separatorMismatch {
            // The separator got lost somewhere: one segment per request, which cannot mix lines up.
            var out: [String] = []
            for text in job.texts {
                try Task.checkCancellation()
                try await out.append(send([text], sl: sl, tl: tl).first ?? text)
            }
            return out
        }
    }

    private func send(_ texts: [String], sl: String, tl: String) async throws -> [String] {
        let g = TranslationGoogle.request(texts: texts, sl: sl, tl: tl)
        guard let url = URL(string: g.url) else { throw TranslationError.unsupported("The address isn't valid.") }
        var request = URLRequest(url: url)
        request.httpMethod = g.method
        request.setValue(g.contentType, forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(g.body.utf8)
        let (data, status) = try await http.send(request)
        guard (200 ..< 300).contains(status) else {
            if status == 429 || status == 403 {
                throw TranslationError
                    .rateLimited(
                        "Google is limiting free requests right now. Try again later, or use On device or My AI key."
                    )
            }
            throw HTTPSupport.failure(status: status, data: data)
        }
        switch TranslationGoogle.parse(body: String(decoding: data, as: UTF8.self), count: texts.count) {
        case let .success(r): return r.texts
        case let .failure(e): throw e
        }
    }
}

/// My AI key, LLM providers: OpenAI-style (OpenAI, Groq, OpenRouter, DeepSeek, Ollama, LM Studio, Other), Anthropic
/// and Gemini, with the shared prompt.
public struct LLMBackend: TranslationBackend {
    public let provider: TranslationProvider
    public let baseURL: String
    public let model: String
    private let key: String
    private let http: any TranslationHTTP
    public let batchOptions: TranslationBatchOptions

    public var engineID: String {
        provider.id
    }

    public var parallelism: Int {
        provider.id == "ollama" || provider.id == "lmstudio" ? 1 : 2
    }

    public init(
        provider: TranslationProvider, baseURL: String, model: String, key: String,
        http: any TranslationHTTP = URLSessionTranslationHTTP(timeout: 120),
        batchOptions: TranslationBatchOptions = .llm
    ) {
        self.provider = provider
        self.baseURL = baseURL
        self.model = model.isEmpty ? provider.defaultModel : model
        self.key = key
        self.http = http
        self.batchOptions = batchOptions
    }

    public func translate(_ job: TranslationJob) async throws -> [String] {
        if provider.key == .required, key.isEmpty {
            throw TranslationError.needsKey
        }
        if provider.family == .openAIChat, TranslationProviders.baseURL(provider, userBaseURL: baseURL).isEmpty {
            throw TranslationError.unsupported("Enter the service's address first.")
        }
        if provider.defaultModel.isEmpty, model.isEmpty {
            throw TranslationError.unsupported("Pick a model first.")
        }
        let system = TranslationLLM.systemPrompt(kind: job.kind, source: job.source, target: job.target)
        let user = TranslationLLM.userMessage(texts: job.texts, context: job.context)
        guard let built = TranslationProviders.llmRequest(
            provider, baseURL: baseURL, model: model, key: key, system: system, user: user
        ) else { throw TranslationError.unsupported("This provider can't translate this way.") }
        let (data, status) = try await http.send(built.urlRequest())
        guard (200 ..< 300).contains(status) else { throw HTTPSupport.failure(status: status, data: data) }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              case let .text(reply)? = TranslationProviders.extractReply(family: provider.family, response: object)
        else { throw TranslationError.badReply("The answer had no text.") }
        switch TranslationLLM.parseReply(reply, count: job.texts.count) {
        case let .success(texts): return texts
        case let .failure(e): throw TranslationError.badReply("The model's answer didn't match (\(e.rawValue)).")
        }
    }
}

/// My AI key, DeepL.
public struct DeepLBackend: TranslationBackend {
    public let engineID = "deepl"
    public let model = ""
    public let batchOptions = TranslationBatchOptions.deepl
    public let parallelism = 2
    private let key: String
    private let http: any TranslationHTTP

    public init(key: String, http: any TranslationHTTP = URLSessionTranslationHTTP()) {
        self.key = key
        self.http = http
    }

    public func translate(_ job: TranslationJob) async throws -> [String] {
        guard !key.isEmpty else { throw TranslationError.needsKey }
        guard let built = TranslationProviders.deeplRequest(
            key: key, texts: job.texts, source: job.source, target: job.target
        ) else { throw TranslationError.unsupported("DeepL doesn't offer this language. Pick another engine.") }
        let (data, status) = try await http.send(built.urlRequest())
        guard (200 ..< 300).contains(status) else {
            if status == 456 {
                throw TranslationError.rateLimited("Your DeepL quota is used up.")
            }
            throw HTTPSupport.failure(status: status, data: data)
        }
        guard let object = try? JSONSerialization.jsonObject(with: data),
              case let .texts(texts)? = TranslationProviders.extractReply(family: .deepl, response: object),
              texts.count == job.texts.count
        else { throw TranslationError.badReply("DeepL's answer didn't match.") }
        return texts
    }
}

/// The provider's model list (`GET {base}{modelsPath}`), for the model picker. Ids only, sorted.
public enum TranslationModelList {
    public static func fetch(
        provider: TranslationProvider, baseURL: String, key: String,
        http: any TranslationHTTP = URLSessionTranslationHTTP(timeout: 20)
    ) async throws -> [String] {
        guard let path = provider.modelsPath else { return [] }
        let base = TranslationProviders.baseURL(provider, userBaseURL: baseURL)
        guard !base.isEmpty,
              let url = URL(string: base + path)
        else { throw TranslationError.unsupported("Enter the service's address first.") }
        var request = URLRequest(url: url)
        switch provider.family {
        case .anthropicMessages:
            request.setValue(key, forHTTPHeaderField: "x-api-key")
            request.setValue("2023-06-01", forHTTPHeaderField: "anthropic-version")
        case .gemini:
            request.setValue(key, forHTTPHeaderField: "x-goog-api-key")
        default:
            if !key.isEmpty {
                request.setValue("Bearer \(key)", forHTTPHeaderField: "Authorization")
            }
        }
        let (data, status) = try await http.send(request)
        guard (200 ..< 300).contains(status) else { throw HTTPSupport.failure(status: status, data: data) }
        return ids(from: data)
    }

    static func ids(from data: Data) -> [String] {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return [] }
        var out: [String] = []
        for item in (object["data"] as? [Any]) ?? (object["models"] as? [Any]) ?? [] {
            guard let o = item as? [String: Any] else { continue }
            if let id = o["id"] as? String {
                out.append(id)
            } else if var name = o["name"] as? String {
                if name.hasPrefix("models/") {
                    name.removeFirst(7)
                }
                if let methods = o["supportedGenerationMethods"] as? [String],
                   !methods.contains("generateContent") {
                    continue
                }
                out.append(name)
            }
        }
        return out.sorted()
    }
}

/// The backend for stored settings. `device` is built by the app (it needs the system's translation host).
public enum TranslationBackends {
    public static func online(http: any TranslationHTTP = URLSessionTranslationHTTP()) -> any TranslationBackend {
        GoogleFreeBackend(http: http)
    }

    public static func provider(
        id: String, baseURL: String, model: String, key: String, http: (any TranslationHTTP)? = nil
    ) -> (any TranslationBackend)? {
        guard let p = TranslationProviders.provider(id), p.mode == "key" else { return nil }
        if p.family == .deepl {
            return DeepLBackend(key: key, http: http ?? URLSessionTranslationHTTP())
        }
        return LLMBackend(
            provider: p,
            baseURL: baseURL,
            model: model,
            key: key,
            http: http ?? URLSessionTranslationHTTP(timeout: 120)
        )
    }
}
