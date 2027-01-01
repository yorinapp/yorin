import Foundation
import Testing
@testable import MediaCore

/// The Suggestions section's clients and loaders on recorded JSON (made-up titles; no network).
struct SuggestionsEngineTests {
    // MARK: Recorded answers

    static let anilistSearch = """
    {"data":{"Page":{"media":[
      {"id":101,"idMal":7001,"title":{"romaji":"Lantern Atelier","english":"The Lantern Atelier","native":"x"},
       "synonyms":["Lantern Studio"],"coverImage":{"large":"https://img.example/101.jpg"}},
      {"id":102,"idMal":null,"title":{"romaji":"Something Else","english":null,"native":null},"synonyms":[],"coverImage":null}
    ]}}}
    """

    static let anilistRecs = """
    {"data":{"Media":{"id":101,"idMal":7001,"recommendations":{"nodes":[
      {"rating":30,"mediaRecommendation":{"id":201,"idMal":8001,"title":{"romaji":"Brushfire Saga","english":"Brushfire Saga","native":null},
        "synonyms":[],"coverImage":{"large":"https://img.example/201.jpg"}}},
      {"rating":-4,"mediaRecommendation":{"id":202,"idMal":8002,"title":{"romaji":"Down Voted","english":null,"native":null},
        "synonyms":[],"coverImage":null}},
      {"rating":5,"mediaRecommendation":{"id":203,"idMal":null,"title":{"romaji":"Atlas of Wands","english":null,"native":null},
        "synonyms":[],"coverImage":null}},
      {"rating":2,"mediaRecommendation":null}
    ]}}}}
    """

    static let mangaUpdatesSearch = """
    {"total_hits":2,"results":[
      {"record":{"series_id":9000000001,"title":"Lantern Atelier"}},
      {"record":{"series_id":9000000002,"title":"Unrelated Words"}}
    ]}
    """

    static let mangaUpdatesSeries = """
    {"series_id":9000000001,
     "recommendations":[
       {"series_name":"Copper Familiar","series_id":9000000010,
        "series_image":{"url":{"original":"https://cdn.example/o10.jpg","thumb":"https://cdn.example/t10.jpg"}},"weight":50},
       {"series_name":"Brushfire Saga","series_id":9000000011,"series_image":null,"weight":40}],
     "category_recommendations":[
       {"series_name":"Copper Familiar","series_id":9000000010,"series_image":null,"weight":9},
       {"series_name":"Rune Bakery","series_id":9000000012,
        "series_image":{"url":{"original":"https://cdn.example/o12.jpg","thumb":null}},"weight":8}]}
    """

    static let jikan = """
    {"pagination":{"has_next_page":false},"data":[
      {"entry":{"mal_id":8001,"url":"https://x.example/8001","title":"Brushfire Saga",
        "images":{"jpg":{"image_url":"https://img.example/m8001.jpg","large_image_url":null}}},"votes":12},
      {"entry":{"mal_id":8005,"url":"https://x.example/8005","title":"The Spell Weaver","images":{"jpg":{"image_url":"https://img.example/m8005.jpg"}}},"votes":3}
    ]}
    """

    /// Answers by URL, counting the requests.
    final class Server: @unchecked Sendable {
        var routes: [(String, Int, String)]
        private let lock = NSLock()
        private(set) nonisolated(unsafe) var requests: [String] = []

        init(_ routes: [(String, Int, String)]) {
            self.routes = routes
        }

        var fetch: SuggestionsFetch {
            { [self] request in
                let url = request.url!.absoluteString
                lock.withLock { requests.append(url) }
                guard let route = routes.first(where: { url.contains($0.0) }) else { return (Data(), 404) }
                return (Data(route.2.utf8), route.1)
            }
        }
    }

    // MARK: Parsers

    @Test func parsesAniListCandidatesAndRecommendations() throws {
        let candidates = try RecommendationClients.parseAniListCandidates(Data(Self.anilistSearch.utf8))
        #expect(candidates.map(\.id) == [101, 102])
        #expect(candidates[0].synonyms == ["Lantern Studio"])
        let entry = try #require(try RecommendationClients.parseAniListRecommendations(Data(Self.anilistRecs.utf8)))
        #expect(entry.id == 101 && entry.idMal == 7001)
        #expect(entry.recommendations.map(\.id) == [201, 202, 203])
        #expect(entry.recommendations[1].rating == -4)
    }

    @Test func parsesMangaUpdatesAndJikan() throws {
        let hits = try RecommendationClients.parseMangaUpdatesSearch(Data(Self.mangaUpdatesSearch.utf8))
        #expect(hits.first?.id == 9_000_000_001)
        let recs = try RecommendationClients.parseMangaUpdatesRecommendations(Data(Self.mangaUpdatesSeries.utf8))
        #expect(recs.map(\.title) == ["Copper Familiar", "Brushfire Saga", "Rune Bakery"])
        #expect(recs[0].cover == "https://cdn.example/t10.jpg")
        #expect(recs[2].cover == "https://cdn.example/o12.jpg")
        let mal = try RecommendationClients.parseJikan(Data(Self.jikan.utf8))
        #expect(mal.map(\.id) == [8001, 8005])
        #expect(mal[0].cover == "https://img.example/m8001.jpg")
    }

    // MARK: Recommended

    private func fullServer() -> Server {
        Server([
            ("graphql.anilist.co", 200, Self.anilistRecs),
            ("mangaupdates.com/v1/series/search", 200, Self.mangaUpdatesSearch),
            ("mangaupdates.com/v1/series/9000000001", 200, Self.mangaUpdatesSeries),
            ("jikan.moe/v4/manga/7001/recommendations", 200, Self.jikan),
        ])
    }

    @Test func mergesAllThreeProvidersForAnUntrackedSeries() async throws {
        // The first AniList call (search) and the second (recommendations) both hit graphql: route by body.
        let server = fullServer()
        let fetch: SuggestionsFetch = { request in
            if request.url?.host == "graphql.anilist.co",
               String(data: request.httpBody ?? Data(), encoding: .utf8)?.contains("Page(") == true {
                return (Data(Self.anilistSearch.utf8), 200)
            }
            return try await server.fetch(request)
        }
        let result = await SuggestionsEngine.recommended(
            .init(kind: .manga, title: "Lantern Atelier"),
            fetch: fetch
        )
        #expect(result.failed.isEmpty)
        let titles = result.cards.map(\.title)
        #expect(!titles.contains("Down Voted"))
        let brushfire = try #require(result.cards.first { $0.title == "Brushfire Saga" })
        #expect(brushfire.providers == [.anilist, .mangaupdates, .myanimelist])
        #expect(titles.first == "Brushfire Saga")
        #expect(titles.contains("Copper Familiar") && titles.contains("The Spell Weaver"))
    }

    @Test func oneProviderFailingLeavesTheOthers() async {
        let server = Server([
            ("graphql.anilist.co", 200, Self.anilistRecs),
            ("mangaupdates.com", 503, ""),
            ("jikan.moe", 200, Self.jikan),
        ])
        let result = await SuggestionsEngine.recommended(
            .init(kind: .manga, title: "Lantern Atelier", anilistID: 101, malID: 7001, mangaUpdatesID: 9_000_000_001),
            fetch: server.fetch
        )
        #expect(result.failed == [.mangaupdates])
        #expect(result.cards.contains { $0.title == "The Spell Weaver" })
        #expect(result.cards.contains { $0.title == "Atlas of Wands" })
    }

    @Test func noConfidentAniListMatchMeansNoRowAndNoError() async {
        let server = Server([(
            "graphql.anilist.co",
            200,
            Self.anilistSearch.replacingOccurrences(of: "Lantern", with: "Zzz")
        )])
        let result = await SuggestionsEngine.recommended(
            .init(kind: .anime, title: "Lantern Atelier"),
            fetch: server.fetch
        )
        #expect(result.cards.isEmpty && result.failed.isEmpty)
        #expect(server.requests.count == 1) // the search only: no MangaUpdates for anime, no ids for Jikan
    }

    @Test func animeAsksAniListAndJikanNotMangaUpdates() async {
        let server = Server([
            ("graphql.anilist.co", 200, Self.anilistRecs),
            ("jikan.moe/v4/anime/7001", 200, Self.jikan),
        ])
        let result = await SuggestionsEngine.recommended(
            .init(kind: .anime, title: "Lantern Atelier", anilistID: 101),
            fetch: server.fetch
        )
        #expect(result.failed.isEmpty)
        #expect(!server.requests.contains { $0.contains("mangaupdates") })
        #expect(server.requests.contains { $0.contains("/v4/anime/7001/") })
    }

    @Test func cacheKeyUsesIdsThenTheTitle() {
        #expect(RecommendedQuery(kind: .manga, title: "X", anilistID: 5)
            .cacheKey == "suggestions:rec:manga:al5:mal-:mu-")
        #expect(RecommendedQuery(kind: .anime, title: "The X!").cacheKey == "suggestions:rec:anime:t:the x")
    }

    // MARK: From <source>

    @Test func sourceRowSearchesCapsAndRetriesWithoutFilters() async throws {
        let log = Log()
        let cards = try await SuggestionsEngine.sourceRow(
            series: .init(url: "/self", title: "Lantern Atelier"),
            altTitles: ["Atelier of Lanterns"],
            library: ["/a"]
        ) { query, filters in
            await log.add("\(query)|\(filters)")
            if query == "Atelier of Lanterns" {
                return []
            }
            if query == "lantern", filters {
                return []
            }
            return [
                .init(url: "/self", title: "Lantern Atelier", cover: nil),
                .init(url: "/a", title: "Paper Crowns", cover: "c1"),
                .init(url: "/b/\(query)", title: "Only \(query)", cover: nil),
            ]
        }
        let calls = await log.items
        #expect(calls.contains("Atelier of Lanterns|false")) // empty answer retried once with no filters
        #expect(calls.count <= Suggestions.maxSearches * 2)
        #expect(!cards.contains { $0.url == "/self" })
        #expect(cards.first?.url == "/a") // found by every search
        #expect(cards.first?.cover == "c1")
        #expect(cards.count <= Suggestions.rowCap)
    }

    @Test func sourceRowThrowsOnlyWhenEverySearchFailed() async throws {
        struct Down: Error {}
        await #expect(throws: Down.self) {
            _ = try await SuggestionsEngine.sourceRow(
                series: .init(url: "/s", title: "Lantern Atelier"), altTitles: [], library: []
            ) { _, _ in throw Down() }
        }
        let cards = try await SuggestionsEngine.sourceRow(
            series: .init(url: "/s", title: "Lantern Atelier"), altTitles: [], library: []
        ) { query, _ in
            if query == "Lantern Atelier" {
                throw Down()
            }
            return [.init(url: "/x", title: "X", cover: nil)]
        }
        #expect(cards.map(\.url) == ["/x"])
    }

    @Test func fullListPagesEachQueryUntilEmptyOrRepeated() async throws {
        let log = Log()
        var list = SourceFullList(series: .init(url: "/s", title: "Lantern Atelier"), altTitles: [], library: [])
        let search: SourceFullList.Search = { query, page, filters in
            await log.add("\(query)|\(page)|\(filters)")
            switch query {
            case "Lantern Atelier": // a new page every time
                return (0 ..< 30).map { .init(url: "/a\(page)-\($0)", title: "A \(page) \($0)", cover: nil) }
            case "lantern": // only answers unfiltered, then repeats itself
                return filters ? [] : [.init(url: "/b", title: "B", cover: nil)]
            default: // one page
                return page == 1 ? [.init(url: "/c", title: "C", cover: nil)] : []
            }
        }
        while list.hasMore {
            try await list.loadNext(search: search)
        }
        #expect(list.page == Suggestions.fullPages)
        #expect(list.cards.count == 30 * Suggestions.fullPages + 2)
        let calls = await log.items
        #expect(calls.filter { $0.hasPrefix("lantern|") }.sorted()
            == ["lantern|1|false", "lantern|1|true", "lantern|2|false"])
        #expect(calls.filter { $0.hasPrefix("atelier|") }.sorted() == ["atelier|1|true", "atelier|2|true"])
    }

    @Test func fullListStopsAtItsCap() async throws {
        var list = SourceFullList(series: .init(url: "/s", title: "Lantern"), altTitles: [], library: [])
        while list.hasMore {
            try await list.loadNext { _, page, _ in
                (0 ..< 200).map { .init(url: "/\(page)-\($0)", title: "T \(page) \($0)", cover: nil) }
            }
        }
        #expect(list.page == 2)
        #expect(list.cards.count == Suggestions.fullCap)
    }

    actor Log {
        var items: [String] = []
        func add(_ item: String) {
            items.append(item)
        }
    }

    // MARK: Cache

    @Test func cacheExpiresByRowAndEmptyAnswers() async {
        let now = Counter()
        let cache = SuggestionsCache { now.value }
        await cache.store(
            [SourceCard(url: "/a", title: "A", cover: nil, hits: 1)],
            key: "s",
            row: .source,
            empty: false
        )
        await cache.store([RecommendedCard](), key: "r", row: .recommended, empty: true)
        #expect(await cache.value([SourceCard].self, key: "s", row: .source)?.count == 1)
        now.value += 86400 + 1
        #expect(await cache.value([SourceCard].self, key: "s", row: .source) == nil)
        #expect(await cache.value([RecommendedCard].self, key: "r", row: .recommended) == nil) // empty: 1 day
    }

    final class Counter: @unchecked Sendable {
        var value: Int64 = 1_000_000
    }
}
