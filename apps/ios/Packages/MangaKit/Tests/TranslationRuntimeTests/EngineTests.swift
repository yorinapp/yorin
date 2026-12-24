import Foundation
import Testing
import TranslationCore
@testable import TranslationRuntime

private func tmpCache() -> TranslationDiskCache {
    TranslationDiskCache(directory: FileManager.default.temporaryDirectory
        .appendingPathComponent("tr-test-\(UUID().uuidString)"))
}

private let sampleSRT = """
1
00:00:01,000 --> 00:00:03,000
<i>おはよう、{\\an8}みんな。</i>

2
00:00:03,500 --> 00:00:05,000
今日はいい天気ですね。
散歩に行こう。

3
00:00:06,000 --> 00:00:08,000
♪

4
00:00:09,000 --> 00:00:11,000
ありがとう!

"""

struct TranslatorTests {
    @Test func googleBatchesAndKeepsOrderTagsAndTimings() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let translator = Translator(
            backend: GoogleFreeBackend(http: RewritingHTTP(port: server.port)),
            cache: tmpCache()
        )
        var job = SubtitleTranslationJob(text: sampleSRT, format: .srt)
        let texts = job.segments.map(\.text)
        let out = await translator.translate(texts: texts, source: "auto", target: "en", kind: .subtitles)
        #expect(out.isComplete)
        job.record(Dictionary(uniqueKeysWithValues: out.texts.enumerated().map { ($0, $1 ?? "") }))
        let text = job.output()
        #expect(text.contains("00:00:01,000 --> 00:00:03,000"))
        #expect(text.contains("<i>[xx] おはよう、"))
        #expect(text.contains("{\\an8}"))
        #expect(text.contains("[xx] 今日はいい天気ですね。\n散歩に行こう。"))
        #expect(job.cueCount == 4)
        #expect(server.seen.count == 1)
        let body = String(decoding: server.seen[0].body, as: UTF8.self)
        #expect(body.hasPrefix("q="))
        #expect(server.seen[0].headers["content-type"] == "application/x-www-form-urlencoded;charset=UTF-8")
    }

    @Test func cacheMakesSecondRunFree() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let cache = tmpCache()
        let translator = Translator(backend: GoogleFreeBackend(http: RewritingHTTP(port: server.port)), cache: cache)
        let texts = ["こんにちは", "さようなら"]
        _ = await translator.translate(texts: texts, source: "ja", target: "en", kind: .subtitles)
        let before = server.seen.count
        let again = await translator.translate(texts: texts, source: "ja", target: "en", kind: .subtitles)
        #expect(again.isComplete)
        #expect(server.seen.count == before)
        #expect(cache.size() > 0)
        cache.clear()
        #expect(cache.size() == 0)
    }

    @Test func failedBatchRetriedOnce() async throws {
        let server = try MockProviderServer()
        server.failFirst = (1, 500)
        try await server.start()
        defer { server.stop() }
        let translator = Translator(
            backend: GoogleFreeBackend(http: RewritingHTTP(port: server.port)), cache: nil,
            retryDelay: .milliseconds(10)
        )
        let out = await translator.translate(texts: ["a", "b"], source: "en", target: "fr", kind: .subtitles)
        #expect(out.isComplete)
        #expect(server.seen.count == 2)
    }

    @Test func twoFailuresMakeAPartialResult() async throws {
        let server = try MockProviderServer()
        server.failFirst = (10, 429)
        try await server.start()
        defer { server.stop() }
        let translator = Translator(
            backend: GoogleFreeBackend(http: RewritingHTTP(port: server.port)), cache: nil,
            retryDelay: .milliseconds(10)
        )
        let out = await translator.translate(texts: ["a", "b"], source: "en", target: "fr", kind: .subtitles)
        #expect(!out.isComplete)
        #expect(out.firstMissing == 0)
        guard case .rateLimited? = out.failure
        else { Issue.record("expected rateLimited, got \(String(describing: out.failure))"); return }
    }

    @Test func manyBatchesKeepOrder() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let translator = Translator(backend: GoogleFreeBackend(http: RewritingHTTP(port: server.port)), cache: nil)
        let texts = (0 ..< 250).map { "line \($0) " + String(repeating: "x", count: 60) }
        let out = await translator.translate(texts: texts, source: "en", target: "fr", kind: .subtitles)
        #expect(out.isComplete)
        #expect(server.seen.count > 2)
        for (i, t) in out.texts.enumerated() {
            #expect(t?.hasPrefix("[xx] line \(i) ") == true)
        }
    }

    // MARK: My AI key, against the local server

    @Test(arguments: ["openai", "anthropic", "gemini", "groq"])
    func llmProvidersEndToEnd(provider: String) async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let backend = try #require(TranslationBackends.provider(
            id: provider, baseURL: "", model: "", key: "KEY-1234", http: RewritingHTTP(port: server.port)
        ))
        let translator = Translator(backend: backend, cache: nil)
        let texts = (1 ... 5).map { "文\($0) ⟦1⟧ \"q\"" }
        let out = await translator.translate(texts: texts, source: "ja", target: "ar", kind: .subtitles)
        #expect(out.isComplete)
        #expect(out.texts.map { $0 ?? "" } == texts.map { "[xx] " + $0 })
        let req = try #require(server.seen.first)
        #expect(req.method == "POST")
        let json = try #require(req.json)
        switch provider {
        case "anthropic":
            #expect(req.headers["x-api-key"] == "KEY-1234")
            #expect(req.headers["anthropic-version"] == "2023-06-01")
            #expect(json["max_tokens"] as? Int == 8192)
            #expect((json["system"] as? String)?.contains("into Arabic") == true)
        case "gemini":
            #expect(req.headers["x-goog-api-key"] == "KEY-1234")
            #expect(req.path.contains("models/gemini-2.5-flash:generateContent"))
            #expect(json["systemInstruction"] != nil)
        default:
            #expect(req.headers["authorization"] == "Bearer KEY-1234")
            #expect(req.path.hasSuffix("/chat/completions"))
            #expect(json["model"] as? String != nil)
            let msgs = try #require(json["messages"] as? [[String: Any]])
            #expect(msgs.count == 2)
            #expect((msgs[1]["content"] as? String)?.hasPrefix(#"{"t":[{"id":1,"text":"文1"#) == true)
        }
    }

    @Test func llmContextGoesInTheUserMessage() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        var options = TranslationBatchOptions.llm
        options.maxSegments = 2
        let backend = try LLMBackend(
            provider: #require(TranslationProviders.provider("openai")), baseURL: "", model: "m", key: "k",
            http: RewritingHTTP(port: server.port), batchOptions: options
        )
        let translator = Translator(backend: Wrapped(backend, options), cache: nil)
        let out = await translator.translate(texts: ["a1", "a2", "a3", "a4"], source: "en", target: "de", kind: .book)
        #expect(out.isComplete)
        let users = server.seen.compactMap { ($0.json?["messages"] as? [[String: Any]])?.last?["content"] as? String }
        #expect(users.count == 2)
        #expect(users.contains { $0.contains(#""context":["a1","a2"]"#) })
    }

    @Test func ollamaWithoutKeyAndCustomBaseURL() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let backend = try #require(TranslationBackends.provider(
            id: "custom", baseURL: "http://127.0.0.1:\(server.port)/v1/", model: "local", key: "",
            http: URLSessionTranslationHTTP(timeout: 10)
        ))
        let out = await Translator(backend: backend, cache: nil).translate(
            texts: ["hola"],
            source: "es",
            target: "en",
            kind: .subtitles
        )
        #expect(out.isComplete)
        #expect(server.seen[0].headers["authorization"] == nil)
        #expect(server.seen[0].path == "/v1/chat/completions")
    }

    @Test func deeplEndToEnd() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let backend = try #require(TranslationBackends.provider(
            id: "deepl", baseURL: "", model: "", key: "abc:fx", http: RewritingHTTP(port: server.port)
        ))
        let out = await Translator(backend: backend, cache: nil).translate(
            texts: ["a", "b"],
            source: "auto",
            target: "de",
            kind: .subtitles
        )
        #expect(out.texts == ["[xx] a", "[xx] b"])
        #expect(server.seen[0].headers["authorization"] == "DeepL-Auth-Key abc:fx")
        #expect(server.seen[0].json?["target_lang"] as? String == "DE")
    }

    @Test func missingKeyStopsAtOnce() async throws {
        let backend = try #require(TranslationBackends.provider(id: "openai", baseURL: "", model: "", key: ""))
        let out = await Translator(backend: backend, cache: nil).translate(
            texts: ["a"],
            source: "en",
            target: "fr",
            kind: .book
        )
        #expect(out.failure == .needsKey)
    }

    @Test func modelListSorted() async throws {
        let server = try MockProviderServer()
        try await server.start()
        defer { server.stop() }
        let p = try #require(TranslationProviders.provider("openai"))
        let ids = try await TranslationModelList.fetch(
            provider: p,
            baseURL: "",
            key: "k",
            http: RewritingHTTP(port: server.port)
        )
        #expect(ids == ["model-a", "model-b"])
    }

    @Test func subtitleOrderStartsAtPosition() {
        let job = SubtitleTranslationJob(text: sampleSRT, format: .srt)
        #expect(job.order(from: 2) == [2, 3, 0, 1])
        #expect(job.order(from: 99) == [3, 0, 1, 2])
    }
}

/// A backend with other batch options (for the context test).
private struct Wrapped: TranslationBackend {
    let inner: any TranslationBackend
    let batchOptions: TranslationBatchOptions
    init(_ inner: any TranslationBackend, _ o: TranslationBatchOptions) {
        self.inner = inner; batchOptions = o
    }

    var engineID: String {
        inner.engineID
    }

    var model: String {
        inner.model
    }

    var parallelism: Int {
        1
    }

    func translate(_ job: TranslationJob) async throws -> [String] {
        try await inner.translate(job)
    }
}

/// Live check against the real Google endpoint: `YORIN_TRANSLATION_LIVE=1 swift test --filter Live`.
@Suite(.enabled(if: ProcessInfo.processInfo.environment["YORIN_TRANSLATION_LIVE"] == "1"))
struct LiveGoogleTests {
    @Test func realSubtitleFile() async {
        let backend = GoogleFreeBackend()
        let translator = Translator(backend: backend, cache: nil)
        var job = SubtitleTranslationJob(text: sampleSRT, format: .srt)
        let out = await translator.translate(
            texts: job.segments.map(\.text),
            source: "auto",
            target: "en",
            kind: .subtitles
        )
        print("LIVE failure:", String(describing: out.failure))
        #expect(out.isComplete)
        job.record(Dictionary(uniqueKeysWithValues: out.texts.enumerated().map { ($0, $1 ?? "") }))
        let text = job.output()
        print("LIVE OUTPUT\n" + text)
        #expect(text.contains("00:00:03,500 --> 00:00:05,000"))
        #expect(text.contains("<i>"))
        #expect(text.contains("{\\an8}"))
        #expect(!text.contains("今日"))
    }
}
