import Foundation

extension Suggestions.Provider: Codable {}

/// A title in the From <source> row.
public struct SourceCard: Codable, Hashable, Sendable, Identifiable {
    public var url: String
    public var title: String
    public var cover: String?
    public var hits: Int
    public var id: String {
        url
    }

    public init(url: String, title: String, cover: String?, hits: Int) {
        self.url = url
        self.title = title
        self.cover = cover
        self.hits = hits
    }
}

/// A title in the Recommended row, merged from the providers.
public struct RecommendedCard: Codable, Hashable, Sendable, Identifiable {
    public var title: String
    public var cover: String?
    /// The provider's own id per provider (raw values of `Suggestions.Provider`).
    public var ids: [String: Int]
    public var providers: [Suggestions.Provider]
    public var score: Int
    public var id: String {
        providers.first.map { "\($0.rawValue):\(ids[$0.rawValue] ?? 0)" } ?? title
    }

    public init(title: String, cover: String?, ids: [String: Int], providers: [Suggestions.Provider], score: Int) {
        self.title = title
        self.cover = cover
        self.ids = ids
        self.providers = providers
        self.score = score
    }

    public func providerID(_ provider: Suggestions.Provider) -> Int? {
        ids[provider.rawValue]
    }
}

/// One entry a source search returned.
public struct SourceFound: Hashable, Sendable {
    public var url: String
    public var title: String
    public var cover: String?

    public init(url: String, title: String, cover: String?) {
        self.url = url
        self.title = title
        self.cover = cover
    }
}

public extension Suggestions.Provider {
    /// The small mark on a card.
    var mark: String {
        switch self {
        case .anilist: "AL"
        case .mangaupdates: "MU"
        case .myanimelist: "MAL"
        }
    }

    var displayName: String {
        switch self {
        case .anilist: "AniList"
        case .mangaupdates: "MangaUpdates"
        case .myanimelist: "MyAnimeList"
        }
    }
}

/// What the series page knows when it asks for Recommended: its names and the ids its trackers hold.
public struct RecommendedQuery: Hashable, Sendable {
    public var kind: RecommendationClients.Kind
    public var title: String
    public var synonyms: [String]
    public var anilistID: Int?
    public var malID: Int?
    public var mangaUpdatesID: Int?

    public init(
        kind: RecommendationClients.Kind,
        title: String,
        synonyms: [String] = [],
        anilistID: Int? = nil,
        malID: Int? = nil,
        mangaUpdatesID: Int? = nil
    ) {
        self.kind = kind
        self.title = title
        self.synonyms = synonyms
        self.anilistID = anilistID
        self.malID = malID
        self.mangaUpdatesID = mangaUpdatesID
    }

    /// The cache key: by resolved ids when a tracker holds one, else by the title.
    public var cacheKey: String {
        Suggestions.recommendedCacheKey(
            kind: kind.rawValue,
            anilistID: anilistID,
            malID: malID,
            mangaupdatesID: mangaUpdatesID
        ) ?? "suggestions:rec:\(kind.rawValue):t:\(Suggestions.normalise(title))"
    }
}

public struct RecommendedResult: Equatable, Sendable {
    public var cards: [RecommendedCard]
    /// Providers that did not answer; the others' results are still in `cards`.
    public var failed: [Suggestions.Provider]
}

public enum SuggestionsEngine {
    // MARK: Recommended

    /// Runs the providers in parallel and merges what they return. A provider that fails is listed in `failed`
    /// and leaves the others untouched.
    public static func recommended(
        _ query: RecommendedQuery,
        fetch: @escaping SuggestionsFetch
    ) async -> RecommendedResult {
        async let mangaUpdates = mangaUpdatesRecs(query, fetch: fetch)
        async let chain = anilistThenJikan(query, fetch: fetch)
        let (al, mal) = await chain
        let mu = await mangaUpdates
        var lists: [Suggestions.Provider: [Suggestions.Recommendation]] = [:]
        var failed: [Suggestions.Provider] = []
        for (provider, result) in [(Suggestions.Provider.anilist, al), (.mangaupdates, mu), (.myanimelist, mal)] {
            switch result {
            case let .success(items): lists[provider] = items
            case .failure: failed.append(provider)
            case .none: break
            }
        }
        let cards = Suggestions.mergeRecommendations(lists).map { merged in
            RecommendedCard(
                title: merged.title,
                cover: merged.cover,
                ids: Dictionary(uniqueKeysWithValues: merged.ids.map { ($0.key.rawValue, $0.value) }),
                providers: merged.providers,
                score: merged.score
            )
        }
        return RecommendedResult(cards: cards, failed: failed)
    }

    private typealias Outcome = Result<[Suggestions.Recommendation], Error>?

    /// AniList first (it also gives the MyAnimeList id), then Jikan with that id.
    private static func anilistThenJikan(
        _ query: RecommendedQuery,
        fetch: SuggestionsFetch
    ) async -> (Outcome, Outcome) {
        var malID = query.malID
        var anilist: Outcome = nil
        do {
            var id = query.anilistID
            if id == nil, malID == nil {
                let data = try await RecommendationClients.checked(fetch(
                    RecommendationClients.anilistSearchRequest(title: query.title, kind: query.kind)
                ))
                let match = try Suggestions.matchAniList(
                    RecommendationClients.parseAniListCandidates(data),
                    title: query.title,
                    synonyms: query.synonyms
                )
                id = match?.id
                malID = match?.idMal
            }
            if id != nil || malID != nil {
                let data = try await RecommendationClients.checked(fetch(
                    RecommendationClients.anilistRecommendationsRequest(
                        anilistID: id,
                        malID: id == nil ? malID : nil,
                        kind: query.kind
                    )
                ))
                if let entry = try RecommendationClients.parseAniListRecommendations(data) {
                    anilist = .success(entry.recommendations)
                    malID = malID ?? entry.idMal
                } else {
                    anilist = .success([])
                }
            }
        } catch {
            anilist = .failure(error)
        }
        var mal: Outcome = nil
        if let malID {
            do {
                let data = try await RecommendationClients.checked(fetch(RecommendationClients.jikanRequest(
                    malID: malID,
                    kind: query.kind
                )))
                mal = try .success(RecommendationClients.parseJikan(data))
            } catch {
                mal = .failure(error)
            }
        }
        return (anilist, mal)
    }

    private static func mangaUpdatesRecs(_ query: RecommendedQuery, fetch: SuggestionsFetch) async -> Outcome {
        guard query.kind == .manga else { return nil }
        do {
            var id = query.mangaUpdatesID
            if id == nil {
                let data = try await RecommendationClients.checked(fetch(
                    RecommendationClients.mangaUpdatesSearchRequest(title: query.title)
                ))
                let wanted = Suggestions.normalise(query.title)
                let best = try RecommendationClients.parseMangaUpdatesSearch(data)
                    .map { ($0, Suggestions.similarity(wanted, Suggestions.normalise($0.title))) }
                    .filter { $0.1 >= Suggestions.anilistThreshold }
                    .max { $0.1 < $1.1 }
                id = best?.0.id
            }
            guard let id else { return nil }
            let data = try await RecommendationClients.checked(fetch(RecommendationClients.mangaUpdatesSeriesRequest(id: id)))
            return try .success(RecommendationClients.parseMangaUpdatesRecommendations(data))
        } catch {
            return .failure(error)
        }
    }

    // MARK: From <source>

    /// The From <source> row: keyword searches, 3 at a time, each retried once without filters when empty.
    /// `search(query, useFilters)` is the source's own search. Throws only when every search failed.
    public static func sourceRow(
        series: Suggestions.SourceEntry,
        altTitles: [String],
        library: Set<String>,
        search: @escaping @Sendable (String, Bool) async throws -> [SourceFound]
    ) async throws -> [SourceCard] {
        let queries = Suggestions.keywords(title: series.title, altTitles: altTitles)
        guard !queries.isEmpty else { return [] }
        let outcomes = await withTaskGroup(of: (Int, Result<[SourceFound], Error>).self) { group in
            var results = [Result<[SourceFound], Error>?](repeating: nil, count: queries.count)
            var next = 0
            func start() {
                guard next < queries.count else { return }
                let index = next
                next += 1
                group.addTask {
                    do {
                        var found = try await search(queries[index], true)
                        if found.isEmpty {
                            found = try await search(queries[index], false)
                        }
                        return (index, .success(found))
                    } catch {
                        return (index, .failure(error))
                    }
                }
            }
            for _ in 0 ..< Suggestions.maxConcurrent {
                start()
            }
            while let (index, result) = await group.next() {
                results[index] = result
                start()
            }
            return results.compactMap(\.self)
        }
        var lists: [[SourceFound]] = []
        var firstError: Error?
        for outcome in outcomes {
            switch outcome {
            case let .success(found): lists.append(found)
            case let .failure(error): firstError = firstError ?? error
            }
        }
        if lists.isEmpty, let firstError {
            throw firstError
        }
        var covers: [String: String] = [:]
        for found in lists.joined() {
            if covers[found.url] == nil, let cover = found.cover {
                covers[found.url] = cover
            }
        }
        return Suggestions.mergeSourceResults(
            series: series,
            searches: lists.map { $0.map { Suggestions.SourceEntry(url: $0.url, title: $0.title) } },
            library: library
        ).map { SourceCard(url: $0.url, title: $0.title, cover: covers[$0.url], hits: $0.hits) }
    }
}

/// The 1-day / 7-day cache for both rows, kept outside backups (Caches). A file when given one, else memory only.
public actor SuggestionsCache {
    private struct Entry: Codable {
        var storedAt: Int64
        var empty: Bool
        var row: String
        var payload: Data
    }

    private var entries: [String: Entry]
    private let file: URL?
    private let clock: @Sendable () -> Int64

    public init(file: URL? = nil, clock: @escaping @Sendable () -> Int64 = { Int64(Date().timeIntervalSince1970) }) {
        self.file = file
        self.clock = clock
        entries = file.flatMap { try? Data(contentsOf: $0) }
            .flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) } ?? [:]
    }

    public func value<T: Decodable>(_ type: T.Type, key: String, row: Suggestions.Row) -> T? {
        guard let entry = entries[key] else { return nil }
        let ttl = Suggestions.ttl(row, empty: entry.empty)
        guard Suggestions.isFresh(storedAt: entry.storedAt, now: clock(), ttl: ttl) else { return nil }
        return try? JSONDecoder().decode(type, from: entry.payload)
    }

    public func store(_ value: some Encodable, key: String, row: Suggestions.Row, empty: Bool) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        let now = clock()
        entries = entries.filter {
            Suggestions.isFresh(storedAt: $0.value.storedAt, now: now, ttl: Suggestions.ttl(.recommended, empty: false))
        }
        entries[key] = Entry(storedAt: now, empty: empty, row: row.rawValue, payload: data)
        if let file, let encoded = try? JSONEncoder().encode(entries) {
            try? encoded.write(to: file, options: .atomic)
        }
    }

    public func clear() {
        entries = [:]
        if let file {
            try? FileManager.default.removeItem(at: file)
        }
    }
}
