import Foundation
import Testing
@testable import TranslationCore

/// `contracts/fixtures/translation` against its answer keys (Android and desktop check the same).
private enum Fixture {
    static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // TranslationFixtureTests.swift, TranslationCoreTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("contracts/fixtures/translation")
    }()

    static func json(_ name: String) throws -> [String: Any] {
        let data = try Data(contentsOf: root.appendingPathComponent(name))
        return try JSONSerialization.jsonObject(with: data) as? [String: Any] ?? [:]
    }
}

private func str(_ v: Any?) -> String {
    v as? String ?? "<missing>"
}

private func list(_ v: Any?) -> [Any] {
    v as? [Any] ?? []
}

private func obj(_ v: Any?) -> [String: Any] {
    v as? [String: Any] ?? [:]
}

private func strings(_ v: Any?) -> [String] {
    list(v).map { str($0) }
}

private func int(_ v: Any?) -> Int {
    (v as? NSNumber)?.intValue ?? -1
}

private func dbl(_ v: Any?) -> Double {
    (v as? NSNumber)?.doubleValue ?? .nan
}

private func bool(_ v: Any?) -> Bool {
    (v as? NSNumber)?.boolValue ?? false
}

private func close(_ a: Double, _ b: Double) -> Bool {
    abs(a - b) <= 1e-9
}

private func segment(_ v: Any?) -> TranslationSegment {
    let o = obj(v)
    return TranslationSegment(
        text: str(o["text"]),
        prefix: str(o["prefix"]),
        suffix: str(o["suffix"]),
        tags: strings(o["tags"])
    )
}

private func isJSONNull(_ v: Any?) -> Bool {
    v == nil || v is NSNull
}

@Test(arguments: [
    "languages.json", "segment.json", "batch.json", "llm.json", "google-free.json", "cache-key.json", "books.json",
    "manga.json", "providers.json", "backup-keys.json", "serbian-latin.json",
])
func translationFixtureIsReadable(_ name: String) throws {
    #expect(try !Fixture.json(name).isEmpty)
}

@Test func languagesMatchTheTable() throws {
    let f = try Fixture.json("languages.json")
    let rows = list(f["languages"]).map(obj)
    #expect(rows.count == TranslationLanguages.all.count)
    for (j, l) in zip(rows, TranslationLanguages.all) {
        #expect(str(j["code"]) == l.code)
        #expect(str(j["name"]) == l.name)
        #expect(str(j["google"]) == l.google)
        #expect(j["deeplSource"] as? String == l.deeplSource, "\(l.code)")
        #expect(j["deeplTarget"] as? String == l.deeplTarget, "\(l.code)")
        #expect(bool(j["rtl"]) == l.rtl)
        #expect(j["promptName"] as? String == l.promptName, "\(l.code)")
        #expect(j["script"] as? String == l.script, "\(l.code)")
    }
    #expect(str(obj(f["auto"])["promptName"]) == TranslationLanguages.autoSourceName)
    for c in list(obj(f["appLanguage"])["cases"]).map(obj) {
        #expect(TranslationLanguages.appTarget(str(c["locale"])) == str(c["target"]), "\(c)")
    }
}

@Test func serbianLatin() throws {
    let f = try Fixture.json("serbian-latin.json")
    let cases = list(f["cases"]).map(obj)
    #expect(!cases.isEmpty)
    for c in cases {
        #expect(TranslationLanguages.serbianLatin(str(c["text"])) == str(c["latin"]), "\(c)")
    }
    for c in list(f["scriptOutput"]).map(obj) {
        #expect(TranslationLanguages.scriptOutput(str(c["text"]), target: str(c["target"])) == str(c["result"]), "\(c)")
    }
    #expect(TranslationLanguages.baseCode("sr-Latn") == "sr")
    #expect(TranslationLanguages.baseCode("zh-Hans") == "zh-Hans")
}

@Test func protectRestoreAndRoundTrip() throws {
    let f = try Fixture.json("segment.json")
    for c in list(f["protect"]).map(obj) {
        let fmt = try #require(TranslationFormat(name: str(c["format"])))
        let seg = TranslationSegments.protect(str(c["raw"]), format: fmt)
        #expect(seg == segment(c["segment"]), "\(c)")
        #expect(TranslationSegments.restore(seg, translated: seg.text, format: fmt) == str(c["roundTrip"]), "\(c)")
    }
    for c in list(f["restore"]).map(obj) {
        let fmt = try #require(TranslationFormat(name: str(c["format"])))
        let got = TranslationSegments.restore(segment(c["segment"]), translated: str(c["translated"]), format: fmt)
        #expect(got == str(c["raw"]), "\(c)")
    }
    for (k, v) in obj(f["breaks"]) {
        #expect(TranslationFormat(name: k)?.lineBreak == str(v))
    }
}

@Test func subtitleFiles() throws {
    let f = try Fixture.json("segment.json")
    for c in list(f["files"]).map(obj) {
        let name = str(c["name"])
        let fmt = try #require(TranslationFormat(name: str(c["format"])))
        let file = TranslationSubtitleFile(text: str(c["input"]), format: fmt)
        #expect(file.cues == strings(c["cues"]), "\(name)")
        let segs = file.cues.map { TranslationSegments.protect($0, format: fmt) }
        #expect(segs.map(\.text) == strings(c["segments"]), "\(name)")
        let identity = segs.map { TranslationSegments.restore($0, translated: $0.text, format: fmt) }
        #expect(file.write(identity) == str(c["identityOutput"]), "\(name)")
        let tr = obj(c["translations"])
        let out = segs.enumerated().map { i, s in
            TranslationSegments.restore(s, translated: tr[String(i)] as? String ?? s.text, format: fmt)
        }
        #expect(file.write(out) == str(c["output"]), "\(name)")
    }
}

private func segmentTexts(_ v: Any?) -> [TranslationSegmentText] {
    list(v).map(obj).map { TranslationSegmentText(id: int($0["id"]), text: str($0["text"])) }
}

private func options(_ v: Any?) -> TranslationBatchOptions? {
    if let name = v as? String {
        return TranslationBatchOptions.preset(name)
    }
    let o = obj(v)
    return TranslationBatchOptions(
        maxChars: int(o["maxChars"]), maxSegments: int(o["maxSegments"]), contextLines: int(o["contextLines"]),
        separatorCost: int(o["separatorCost"])
    )
}

@Test func batches() throws {
    let f = try Fixture.json("batch.json")
    for (name, p) in obj(f["presets"]) {
        #expect(TranslationBatchOptions.preset(name) == options(p), "\(name)")
    }
    for c in list(f["cases"]).map(obj) {
        let o = try #require(options(c["options"]))
        let got = TranslationBatching.batch(segmentTexts(c["segments"]), options: o)
        let want = list(c["batches"]).map(obj).map {
            TranslationBatch(
                ids: list($0["ids"]).map(int),
                chars: int($0["chars"]),
                contextIds: list($0["contextIds"]).map(int)
            )
        }
        #expect(got == want, "\(str(c["name"]))")
    }
    for c in list(f["assemble"]).map(obj) {
        var tr: [Int: String] = [:]
        for (k, v) in obj(c["translated"]) {
            try tr[#require(Int(k))] = str(v)
        }
        #expect(TranslationBatching.assemble(segmentTexts(c["segments"]), translated: tr) == strings(c["texts"]))
    }
}

@Test func llmPromptAndReplies() throws {
    let f = try Fixture.json("llm.json")
    #expect(str(f["systemTemplate"]) == TranslationLLM.systemTemplate)
    for (k, v) in obj(f["kinds"]) {
        #expect(TranslationContentKind(rawValue: k)?.promptDescription == str(v))
    }
    for c in list(f["prompts"]).map(obj) {
        let kind = try #require(TranslationContentKind(rawValue: str(c["kind"])))
        #expect(TranslationLLM
            .systemPrompt(kind: kind, source: str(c["source"]), target: str(c["target"])) == str(c["system"]))
    }
    for c in list(f["userMessages"]).map(obj) {
        #expect(TranslationLLM
            .userMessage(texts: strings(c["texts"]), context: strings(c["context"])) == str(c["user"]))
    }
    for c in list(f["parseReply"]).map(obj) {
        let got = TranslationLLM.parseReply(str(c["reply"]), count: int(c["count"]))
        if let e = c["error"] as? String {
            #expect(try got == .failure(#require(TranslationReplyError(rawValue: e))), "\(str(c["name"]))")
        } else {
            #expect(got == .success(strings(c["texts"])), "\(str(c["name"]))")
        }
    }
}

@Test func googleFree() throws {
    let f = try Fixture.json("google-free.json")
    #expect(str(f["urlTemplate"]) == TranslationGoogle.urlTemplate)
    #expect(str(f["separator"]) == TranslationGoogle.separator)
    for c in list(f["requests"]).map(obj) {
        let r = TranslationGoogle.request(texts: strings(c["texts"]), sl: str(c["sl"]), tl: str(c["tl"]))
        let w = obj(c["request"])
        #expect(r.method == str(w["method"]))
        #expect(r.url == str(w["url"]))
        #expect(r.contentType == str(w["contentType"]))
        #expect(r.body == str(w["body"]))
    }
    for c in list(f["parse"]).map(obj) {
        let got = TranslationGoogle.parse(body: str(c["body"]), count: int(c["count"]))
        switch got {
        case let .success(r):
            #expect(c["error"] == nil, "\(str(c["name"]))")
            #expect(r.texts == strings(c["texts"]), "\(str(c["name"]))")
            #expect(r.detected == c["detected"] as? String, "\(str(c["name"]))")
        case let .failure(e):
            #expect(e.rawValue == str(c["error"]), "\(str(c["name"]))")
        }
    }
    for c in list(f["split"]).map(obj) {
        #expect(TranslationGoogle.splitSeparated(str(c["text"])) == strings(c["parts"]), "\(c)")
    }
}

@Test func cacheKeys() throws {
    for c in try list(Fixture.json("cache-key.json")["cases"]).map(obj) {
        let k = TranslationCache.key(
            text: str(c["text"]), source: str(c["source"]), target: str(c["target"]), engine: str(c["engine"]),
            model: str(c["model"])
        )
        #expect(k == str(c["key"]), "\(c)")
    }
}

@Test func books() throws {
    let f = try Fixture.json("books.json")
    let blocks = list(f["blocks"]).map(obj).map {
        TranslationBookBlock(index: int($0["index"]), tag: str($0["tag"]), text: str($0["text"]), html: str($0["html"]))
    }
    let got = TranslationBooks.segments(blocks)
    let want = list(f["segments"]).map(obj)
    #expect(got.count == want.count)
    for (g, w) in zip(got, want) {
        #expect(g.index == int(w["index"]))
        if bool(w["skip"]) {
            #expect(g.segment == nil, "\(w)")
        } else {
            #expect(g.segment == segment(w), "\(w)")
        }
    }
    for r in list(f["restore"]).map(obj) {
        let seg = try #require(got.first { $0.index == int(r["index"]) }?.segment)
        #expect(TranslationSegments.restore(seg, translated: str(r["translated"]), format: .html) == str(r["html"]))
    }
    for w in list(f["window"]).map(obj) {
        let done = Set(list(w["done"]).map(int))
        let got = TranslationBooks.aheadWindow(blocks, position: int(w["position"]), done: done, k: int(w["k"]))
        #expect(got == list(w["translate"]).map(int), "\(w)")
    }
}

@Test func manga() throws {
    let f = try Fixture.json("manga.json")
    for c in list(f["pages"]).map(obj) {
        let name = str(c["name"])
        let p = obj(c["page"])
        let page = TranslationPage(
            width: dbl(p["width"]),
            height: dbl(p["height"]),
            lines: list(p["lines"]).map(obj).map {
                TranslationOCRLine(
                    x: dbl($0["x"]), y: dbl($0["y"]), w: dbl($0["w"]), h: dbl($0["h"]), text: str($0["text"]),
                    confidence: dbl($0["confidence"])
                )
            }
        )
        let mode = try #require(TranslationReadingMode(rawValue: str(c["mode"])))
        let got = TranslationManga.balloons(
            page,
            mode: mode,
            minConfidence: dbl(c["minConfidence"]),
            gapFactor: dbl(c["gapFactor"])
        )
        let want = list(c["balloons"]).map(obj)
        #expect(got.count == want.count, "\(name)")
        for (g, w) in zip(got, want) {
            #expect(g.id == int(w["id"]), "\(name)")
            #expect(g.text == str(w["text"]), "\(name)")
            #expect(g.vertical == bool(w["vertical"]), "\(name)")
            #expect(g.lines == list(w["lines"]).map(int), "\(name)")
            #expect(
                close(g.x, dbl(w["x"])) && close(g.y, dbl(w["y"])) && close(g.w, dbl(w["w"])) && close(
                    g.h,
                    dbl(w["h"])
                ),
                "\(name)"
            )
        }
    }
    for c in list(f["fit"]).map(obj) {
        let input = TranslationFitInput(
            width: dbl(c["width"]), height: dbl(c["height"]), text: str(c["text"]),
            charWidthRatio: dbl(c["charWidthRatio"]),
            lineHeight: dbl(c["lineHeight"]), padding: dbl(c["padding"]), minSize: int(c["minSize"]),
            maxSize: int(c["maxSize"])
        )
        let r = obj(c["result"])
        let want = TranslationFitResult(
            fontSize: int(r["fontSize"]), lines: strings(r["lines"]), overflow: bool(r["overflow"]), rtl: bool(r["rtl"])
        )
        #expect(TranslationManga.fitText(input) == want, "\(c)")
    }
}

@Test func providers() throws {
    let f = try Fixture.json("providers.json")
    #expect(str(f["deeplFreeBaseUrl"]) == TranslationProviders.deeplFreeBaseURL)
    let rows = list(f["providers"]).map(obj)
    #expect(rows.count == TranslationProviders.all.count)
    for (j, p) in zip(rows, TranslationProviders.all) {
        #expect(str(j["id"]) == p.id)
        #expect(str(j["name"]) == p.name)
        #expect(str(j["mode"]) == p.mode)
        #expect(str(j["family"]) == p.family.rawValue)
        #expect(str(j["baseUrl"]) == p.baseURL)
        #expect(bool(j["baseUrlEditable"]) == p.baseURLEditable)
        #expect(str(j["key"]) == p.key.rawValue)
        #expect(str(j["defaultModel"]) == p.defaultModel)
        #expect(j["modelsPath"] as? String == p.modelsPath)
        #expect(bool(j["jsonMode"]) == p.jsonMode)
        #expect(bool(j["freeTier"]) == p.freeTier)
        #expect(j["keyUrl"] as? String == p.keyURL)
        #expect(str(j["batch"]) == p.batch)
    }
    for c in list(f["requests"]).map(obj) {
        let p = try #require(TranslationProviders.provider(str(c["provider"])))
        let r = try #require(TranslationProviders.llmRequest(
            p, baseURL: str(c["baseUrl"]), model: str(c["model"]), key: str(c["key"]), system: str(c["system"]),
            user: str(c["user"])
        ))
        let w = obj(c["request"])
        #expect(r.method == str(w["method"]))
        #expect(r.url == str(w["url"]), "\(c)")
        #expect(r.headers as NSDictionary == obj(w["headers"]) as NSDictionary, "\(c)")
        #expect(r.body as NSDictionary == obj(w["body"]) as NSDictionary, "\(c)")
    }
    for c in list(f["deeplRequests"]).map(obj) {
        let r = try #require(TranslationProviders.deeplRequest(
            key: str(c["key"]), texts: strings(c["texts"]), source: str(c["source"]), target: str(c["target"])
        ))
        let w = obj(c["request"])
        #expect(r.url == str(w["url"]), "\(c)")
        #expect(r.headers as NSDictionary == obj(w["headers"]) as NSDictionary, "\(c)")
        #expect(r.body as NSDictionary == obj(w["body"]) as NSDictionary, "\(c)")
    }
    for c in list(f["extract"]).map(obj) {
        let fam = try #require(TranslationProvider.Family(rawValue: str(c["family"])))
        let got = TranslationProviders.extractReply(family: fam, response: c["response"] as Any)
        let want: TranslationExtracted? = if isJSONNull(c["result"]) {
            nil
        } else if let t = c["result"] as? String {
            .text(t)
        } else {
            .texts(strings(c["result"]))
        }
        #expect(got == want, "\(c)")
    }
}

private func settingValue(_ v: Any?) -> TranslationSettingValue {
    if let n = v as? NSNumber {
        if CFGetTypeID(n) == CFBooleanGetTypeID() {
            return .bool(n.boolValue)
        }
        if CFNumberIsFloatType(n) {
            return .double(n.doubleValue)
        }
        return .int(n.int64Value)
    }
    return .string(v as? String ?? "")
}

@Test func backupSettings() throws {
    let f = try Fixture.json("backup-keys.json")
    let rows = list(f["keys"]).map(obj)
    #expect(rows.count == TranslationSettings.keys.count)
    for (j, k) in zip(rows, TranslationSettings.keys) {
        #expect(str(j["key"]) == k.key)
        switch k.kind {
        case let .bool(d): #expect(bool(j["default"]) == d)
        case let .int(
            lo,
            hi,
            d
        ): #expect(Int64(int(j["min"])) == lo && Int64(int(j["max"])) == hi && Int64(int(j["default"])) == d)
        case let .double(lo, hi, step, d):
            #expect(close(dbl(j["min"]), lo) && close(dbl(j["max"]), hi) && close(dbl(j["step"]), step) && close(
                dbl(j["default"]),
                d
            ))
        case let .choice(values, d): #expect(strings(j["values"]) == values && str(j["default"]) == d)
        case let .text(d): #expect(str(j["default"]) == d)
        }
    }
    for c in list(f["normalize"]).map(obj) {
        let got = TranslationSettings.normalize(
            key: str(c["key"]),
            value: settingValue(c["value"]),
            current: settingValue(c["current"])
        )
        if bool(c["skip"]) {
            #expect(got == nil, "\(c)")
            continue
        }
        switch (got, settingValue(c["result"])) {
        case let (.double(a)?, .double(b)): #expect(close(a, b), "\(c)")
        case let (a, b): #expect(a == b, "\(c)")
        }
    }
}
