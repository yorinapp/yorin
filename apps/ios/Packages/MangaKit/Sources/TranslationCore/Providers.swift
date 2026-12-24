import Foundation

/// A provider preset (README, "Providers"). No keys here: the caller passes the user's key in.
public struct TranslationProvider: Equatable, Sendable {
    public enum Family: String, Sendable {
        case googleFree = "google-free"
        case openAIChat = "openai-chat"
        case anthropicMessages = "anthropic-messages"
        case gemini
        case deepl
    }

    public enum KeyNeed: String, Sendable { case required, optional, none }

    public let id: String
    public let name: String
    /// `online` or `key`.
    public let mode: String
    public let family: Family
    public let baseURL: String
    public let baseURLEditable: Bool
    public let key: KeyNeed
    public let defaultModel: String
    public let modelsPath: String?
    public let jsonMode: Bool
    public let freeTier: Bool
    public let keyURL: String?
    /// The batch preset (`online`, `llm`, `deepl`).
    public let batch: String
}

public struct TranslationHTTPRequest: @unchecked Sendable {
    public let method: String
    public let url: String
    public let headers: [String: String]
    /// A JSON object for `JSONSerialization`.
    public let body: [String: Any]
}

/// What the model or DeepL answered.
public enum TranslationExtracted: Equatable, Sendable {
    case text(String)
    case texts([String])
}

public enum TranslationProviders {
    public static let deeplFreeBaseURL = "https://api-free.deepl.com"

    // A table row builder: the provider list reads as one line per field.
    // swiftlint:disable:next function_parameter_count
    private static func p(
        _ id: String, _ name: String, _ mode: String, _ family: TranslationProvider.Family, _ base: String,
        _ editable: Bool, _ key: TranslationProvider.KeyNeed, _ model: String, _ modelsPath: String?, _ json: Bool,
        _ free: Bool, _ keyURL: String?, _ batch: String
    ) -> TranslationProvider {
        TranslationProvider(
            id: id, name: name, mode: mode, family: family, baseURL: base, baseURLEditable: editable, key: key,
            defaultModel: model, modelsPath: modelsPath, jsonMode: json, freeTier: free, keyURL: keyURL, batch: batch
        )
    }

    public static let all: [TranslationProvider] = [
        p(
            "google",
            "Google (free)",
            "online",
            .googleFree,
            "https://translate.googleapis.com",
            false,
            .none,
            "",
            nil,
            false,
            true,
            nil,
            "online"
        ),
        p(
            "openai",
            "OpenAI (ChatGPT)",
            "key",
            .openAIChat,
            "https://api.openai.com/v1",
            false,
            .required,
            "gpt-4.1-mini",
            "/models",
            true,
            false,
            "https://platform.openai.com/api-keys",
            "llm"
        ),
        p(
            "anthropic",
            "Anthropic (Claude)",
            "key",
            .anthropicMessages,
            "https://api.anthropic.com/v1",
            false,
            .required,
            "claude-haiku-4-5",
            "/models",
            false,
            false,
            "https://console.anthropic.com/settings/keys",
            "llm"
        ),
        p(
            "gemini",
            "Google Gemini",
            "key",
            .gemini,
            "https://generativelanguage.googleapis.com/v1beta",
            false,
            .required,
            "gemini-2.5-flash",
            "/models",
            true,
            true,
            "https://aistudio.google.com/apikey",
            "llm"
        ),
        p(
            "deepl",
            "DeepL",
            "key",
            .deepl,
            "https://api.deepl.com",
            false,
            .required,
            "",
            nil,
            false,
            true,
            "https://www.deepl.com/your-account/keys",
            "deepl"
        ),
        p(
            "groq",
            "Groq",
            "key",
            .openAIChat,
            "https://api.groq.com/openai/v1",
            false,
            .required,
            "llama-3.3-70b-versatile",
            "/models",
            true,
            true,
            "https://console.groq.com/keys",
            "llm"
        ),
        p(
            "openrouter",
            "OpenRouter",
            "key",
            .openAIChat,
            "https://openrouter.ai/api/v1",
            false,
            .required,
            "google/gemini-2.5-flash",
            "/models",
            false,
            true,
            "https://openrouter.ai/keys",
            "llm"
        ),
        p(
            "deepseek",
            "DeepSeek",
            "key",
            .openAIChat,
            "https://api.deepseek.com/v1",
            false,
            .required,
            "deepseek-chat",
            "/models",
            true,
            false,
            "https://platform.deepseek.com/api_keys",
            "llm"
        ),
        p(
            "ollama",
            "Ollama",
            "key",
            .openAIChat,
            "http://localhost:11434/v1",
            true,
            .none,
            "",
            "/models",
            false,
            true,
            nil,
            "llm"
        ),
        p(
            "lmstudio",
            "LM Studio",
            "key",
            .openAIChat,
            "http://localhost:1234/v1",
            true,
            .none,
            "",
            "/models",
            false,
            true,
            nil,
            "llm"
        ),
        p(
            "custom",
            "Other (OpenAI-compatible)",
            "key",
            .openAIChat,
            "",
            true,
            .optional,
            "",
            "/models",
            false,
            false,
            nil,
            "llm"
        ),
    ]

    public static func provider(_ id: String) -> TranslationProvider? {
        all.first { $0.id == id }
    }

    /// The base URL in use: the user's when the preset allows it and it isn't empty, without trailing `/`.
    public static func baseURL(_ p: TranslationProvider, userBaseURL: String) -> String {
        var b = p.baseURLEditable && !userBaseURL.isEmpty ? userBaseURL : p.baseURL
        while b.hasSuffix("/") {
            b.removeLast()
        }
        return b
    }

    /// A chat request for an LLM provider; `nil` for Google free and DeepL.
    public static func llmRequest(
        _ p: TranslationProvider, baseURL userBaseURL: String, model: String, key: String, system: String, user: String
    ) -> TranslationHTTPRequest? {
        let b = baseURL(p, userBaseURL: userBaseURL)
        let m = model.isEmpty ? p.defaultModel : model
        switch p.family {
        case .openAIChat:
            var headers = ["Content-Type": "application/json"]
            if !key.isEmpty {
                headers["Authorization"] = "Bearer \(key)"
            }
            var body: [String: Any] = [
                "model": m,
                "messages": [["role": "system", "content": system], ["role": "user", "content": user]],
            ]
            if p.jsonMode {
                body["response_format"] = ["type": "json_object"]
            }
            return TranslationHTTPRequest(method: "POST", url: b + "/chat/completions", headers: headers, body: body)
        case .anthropicMessages:
            return TranslationHTTPRequest(
                method: "POST", url: b + "/messages",
                headers: ["Content-Type": "application/json", "anthropic-version": "2023-06-01", "x-api-key": key],
                body: [
                    "model": m, "max_tokens": 8192, "temperature": 0, "system": system,
                    "messages": [["role": "user", "content": user]],
                ]
            )
        case .gemini:
            return TranslationHTTPRequest(
                method: "POST", url: b + "/models/\(m):generateContent",
                headers: ["Content-Type": "application/json", "x-goog-api-key": key],
                body: [
                    "systemInstruction": ["parts": [["text": system]]],
                    "contents": [["role": "user", "parts": [["text": user]]]],
                    "generationConfig": ["temperature": 0, "responseMimeType": "application/json"],
                ]
            )
        case .googleFree, .deepl:
            return nil
        }
    }

    /// A DeepL request; `nil` when DeepL doesn't offer one of the languages.
    public static func deeplRequest(
        key: String,
        texts: [String],
        source: String,
        target: String
    ) -> TranslationHTTPRequest? {
        let base = key.hasSuffix(":fx") ? deeplFreeBaseURL : (provider("deepl")?.baseURL ?? "")
        guard let t = TranslationLanguages.language(target)?.deeplTarget else { return nil }
        var body: [String: Any] = ["text": texts, "target_lang": t]
        if source != TranslationLanguages.auto {
            guard let s = TranslationLanguages.language(source)?.deeplSource else { return nil }
            body["source_lang"] = s
        }
        return TranslationHTTPRequest(
            method: "POST", url: base + "/v2/translate",
            headers: ["Content-Type": "application/json", "Authorization": "DeepL-Auth-Key \(key)"], body: body
        )
    }

    private static func concat(_ items: [Any]?, typed: Bool) -> String? {
        guard let items else { return nil }
        var out = ""
        var any = false
        for case let o as [String: Any] in items {
            if typed, o["type"] as? String != "text" {
                continue
            }
            if let t = o["text"] as? String {
                out += t
                any = true
            }
        }
        return any ? out : nil
    }

    /// The model's text (or DeepL's texts) from a decoded JSON response; `nil` when it has none.
    public static func extractReply(family: TranslationProvider.Family, response: Any) -> TranslationExtracted? {
        let r = response as? [String: Any]
        switch family {
        case .openAIChat:
            let choice = (r?["choices"] as? [Any])?.first as? [String: Any]
            return ((choice?["message"] as? [String: Any])?["content"] as? String).map { .text($0) }
        case .anthropicMessages:
            return concat(r?["content"] as? [Any], typed: true).map { .text($0) }
        case .gemini:
            let cand = (r?["candidates"] as? [Any])?.first as? [String: Any]
            return concat((cand?["content"] as? [String: Any])?["parts"] as? [Any], typed: false).map { .text($0) }
        case .deepl:
            guard let list = r?["translations"] as? [Any] else { return nil }
            var out: [String] = []
            for case let o as [String: Any] in list {
                guard let t = o["text"] as? String else { return nil }
                out.append(t)
            }
            return out.count == list.count ? .texts(out) : nil
        case .googleFree:
            return nil
        }
    }
}
