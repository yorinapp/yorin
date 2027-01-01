import Foundation
import Testing
@testable import MediaCore

/// `contracts/fixtures/suggestions/cases.json` (Android `SuggestionsTest`, desktop `tests/suggestions.rs` and the
/// Flutter `suggestions_cases_test.dart` run the same cases).
struct SuggestionsTests {
    private static func cases(_ section: String) throws -> [[String: Any]] {
        try JSONValue.array(Fixtures.json("suggestions/cases.json")[section]).compactMap { $0 as? [String: Any] }
    }

    private static func strings(_ value: Any?) -> [String] {
        JSONValue.array(value).compactMap { $0 as? String }
    }

    private static func name(_ item: [String: Any]) -> String {
        JSONValue.string(item["name"]) ?? ""
    }

    @Test func constantsMatchTheFixture() throws {
        let fixture = try Fixtures.json("suggestions/cases.json")
        let limits = JSONValue.object(fixture["limits"]) ?? [:]
        #expect(JSONValue.int(limits["maxSearches"]) == Suggestions.maxSearches)
        #expect(JSONValue.int(limits["maxConcurrent"]) == Suggestions.maxConcurrent)
        #expect(JSONValue.int(limits["rowCap"]) == Suggestions.rowCap)
        #expect(JSONValue.int(limits["fullCap"]) == Suggestions.fullCap)
        #expect(JSONValue.int(limits["fullPages"]) == Suggestions.fullPages)
        #expect(JSONValue.double(limits["anilistThreshold"]) == Suggestions.anilistThreshold)
        #expect(JSONValue.int(limits["agreeBonus"]) == Suggestions.agreeBonus)
        #expect(JSONValue.int(limits["rankWeightTop"]) == Suggestions.rankWeightTop)
        #expect(Self.strings(fixture["stopwords"]) == Suggestions.stopwords)
    }

    @Test func keywords() throws {
        let cases = try Self.cases("keywords")
        #expect(!cases.isEmpty)
        for item in cases {
            let got = Suggestions.keywords(
                title: JSONValue.string(item["title"]) ?? "",
                altTitles: Self.strings(item["altTitles"])
            )
            #expect(got == Self.strings(item["expect"]), "\(Self.name(item))")
        }
    }

    private static func entry(_ value: Any?) -> Suggestions.SourceEntry {
        let object = JSONValue.object(value) ?? [:]
        return .init(url: JSONValue.string(object["url"]) ?? "", title: JSONValue.string(object["title"]) ?? "")
    }

    @Test func mergeSourceResults() throws {
        let cases = try Self.cases("sourceMerge")
        #expect(!cases.isEmpty)
        for item in cases {
            let got = Suggestions.mergeSourceResults(
                series: Self.entry(item["self"]),
                searches: JSONValue.array(item["searches"]).map { JSONValue.array($0).map(Self.entry) },
                library: Set(Self.strings(item["library"])),
                cap: JSONValue.string(item["cap"]) == "full" ? Suggestions.fullCap : Suggestions.rowCap
            )
            let want = JSONValue.array(item["expect"]).map { value -> Suggestions.SourceSuggestion in
                let object = JSONValue.object(value) ?? [:]
                return .init(
                    url: JSONValue.string(object["url"]) ?? "",
                    title: JSONValue.string(object["title"]) ?? "",
                    hits: JSONValue.int(object["hits"]) ?? 0,
                    inLibrary: JSONValue.bool(object["inLibrary"])
                )
            }
            #expect(got == want, "\(Self.name(item))")
        }
    }

    @Test func matchAniList() throws {
        let cases = try Self.cases("anilistMatch")
        #expect(!cases.isEmpty)
        for item in cases {
            let candidates = JSONValue.array(item["candidates"]).map { value -> Suggestions.AniListCandidate in
                let object = JSONValue.object(value) ?? [:]
                return .init(
                    id: JSONValue.int(object["id"]) ?? 0,
                    idMal: JSONValue.int(object["idMal"]),
                    romaji: JSONValue.string(object["romaji"]),
                    english: JSONValue.string(object["english"]),
                    native: JSONValue.string(object["native"]),
                    synonyms: Self.strings(object["synonyms"])
                )
            }
            let got = Suggestions.matchAniList(
                candidates,
                title: JSONValue.string(item["title"]) ?? "",
                synonyms: Self.strings(item["synonyms"])
            )
            if let want = JSONValue.object(item["expect"]) {
                let match = try #require(got, "\(Self.name(item)) matches")
                #expect(match.id == JSONValue.int(want["id"]), "\(Self.name(item)) id")
                #expect(match.idMal == JSONValue.int(want["idMal"]), "\(Self.name(item)) idMal")
                #expect(abs(match.score - (JSONValue.double(want["score"]) ?? -1)) < 0.001, "\(Self.name(item)) score")
            } else {
                #expect(got == nil, "\(Self.name(item)) has no match")
            }
        }
    }

    @Test func mergeRecommendations() throws {
        let cases = try Self.cases("recommendations")
        #expect(!cases.isEmpty)
        for item in cases {
            let lists = JSONValue.object(item["providers"]) ?? [:]
            var providers: [Suggestions.Provider: [Suggestions.Recommendation]] = [:]
            for provider in Suggestions.Provider.allCases {
                guard let list = lists[provider.rawValue] else { continue }
                providers[provider] = JSONValue.array(list).map { value in
                    let object = JSONValue.object(value) ?? [:]
                    return .init(
                        id: JSONValue.int(object["id"]) ?? 0,
                        malID: JSONValue.int(object["malId"]),
                        title: JSONValue.string(object["title"]) ?? "",
                        altTitles: Self.strings(object["altTitles"]),
                        cover: JSONValue.string(object["cover"]),
                        rating: JSONValue.int(object["rating"])
                    )
                }
            }
            let got = Suggestions.mergeRecommendations(providers).map { merged -> [String: String] in
                [
                    "title": merged.title,
                    "cover": merged.cover ?? "nil",
                    "anilistId": merged.ids[.anilist].map(String.init) ?? "nil",
                    "mangaupdatesId": merged.ids[.mangaupdates].map(String.init) ?? "nil",
                    "malId": merged.malID.map(String.init) ?? "nil",
                    "providers": merged.providers.map(\.rawValue).joined(separator: ","),
                    "score": String(merged.score),
                ]
            }
            let want = JSONValue.array(item["expect"]).map { value -> [String: String] in
                let object = JSONValue.object(value) ?? [:]
                return [
                    "title": JSONValue.string(object["title"]) ?? "",
                    "cover": JSONValue.string(object["cover"]) ?? "nil",
                    "anilistId": JSONValue.int(object["anilistId"]).map(String.init) ?? "nil",
                    "mangaupdatesId": JSONValue.int(object["mangaupdatesId"]).map(String.init) ?? "nil",
                    "malId": JSONValue.int(object["malId"]).map(String.init) ?? "nil",
                    "providers": Self.strings(object["providers"]).joined(separator: ","),
                    "score": JSONValue.int(object["score"]).map(String.init) ?? "",
                ]
            }
            #expect(got == want, "\(Self.name(item))")
        }
    }

    @Test func cacheKeysAndFreshness() throws {
        for item in try Self.cases("cacheKeys") {
            let got: String? = if JSONValue.string(item["row"]) == "recommended" {
                Suggestions.recommendedCacheKey(
                    kind: JSONValue.string(item["kind"]) ?? "",
                    anilistID: JSONValue.int(item["anilistId"]),
                    malID: JSONValue.int(item["malId"]),
                    mangaupdatesID: JSONValue.int(item["mangaupdatesId"])
                )
            } else {
                Suggestions.sourceCacheKey(
                    sourceID: JSONValue.string(item["sourceId"]) ?? "",
                    url: JSONValue.string(item["url"]) ?? ""
                )
            }
            #expect(got == JSONValue.string(item["expect"]), "\(Self.name(item))")
        }
        for item in try Self.cases("cacheFreshness") {
            let row = try #require(Suggestions.Row(rawValue: JSONValue.string(item["row"]) ?? ""))
            let ttl = Suggestions.ttl(row, empty: JSONValue.bool(item["empty"]))
            let want = JSONValue.object(item["expect"]) ?? [:]
            #expect(ttl == JSONValue.int64(want["ttlSeconds"]), "\(Self.name(item)) ttl")
            let fresh = Suggestions.isFresh(
                storedAt: JSONValue.int64(item["storedAt"]) ?? 0,
                now: JSONValue.int64(item["now"]) ?? 0,
                ttl: ttl
            )
            #expect(fresh == JSONValue.bool(want["fresh"]), "\(Self.name(item)) fresh")
        }
    }
}
