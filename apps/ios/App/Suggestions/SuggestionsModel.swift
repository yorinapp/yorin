import Foundation
import MangaData
import MediaCore
import Observation

/// Device-only switches of the series page's Suggestions section (`docs/suggestions.md`). The first two reuse the
/// "More like this" keys, so a series page that had it off keeps Suggestions off.
enum SuggestionsSettings {
    static let enabledKey = DetailsExtras.moreLikeThisKey
    static let expandedKey = DetailsExtras.moreLikeThisExpandedKey
    static let fromSourceKey = "suggestions.fromSource"
    static let recommendedKey = "suggestions.recommended"

    /// Whether the section shows at all: the main switch on and at least one row on.
    static func isVisible(enabled: Bool, fromSource: Bool, recommended: Bool) -> Bool {
        enabled && (fromSource || recommended)
    }

    /// The series menu's items: one per row that is on, none with Suggestions off.
    static func menuRows(enabled: Bool, fromSource: Bool, recommended: Bool) -> [SuggestionsRow] {
        guard enabled else { return [] }
        return (fromSource ? [.source] : []) + (recommended ? [.recommended] : [])
    }

    /// The last choice in a recommendation's sheet, per mode.
    static func lastActionKey(_ mode: SuggestionsContext.Mode) -> String {
        "suggestions.lastAction.\(mode.rawValue)"
    }
}

/// What the page tells the Suggestions section about its series.
struct SuggestionsContext: Hashable {
    enum Mode: String, Hashable {
        case manga
        case anime

        var kind: RecommendationClients.Kind {
            self == .manga ? .manga : .anime
        }

        var label: String {
            self == .manga ? "Manga" : "Anime"
        }
    }

    var mode: Mode
    var title: String
    var altTitles: [String] = []
    var sourceID: Int64
    var sourceName: String
    /// The series' URL in its source.
    var url: String
    /// The library id (manga id or media id), for the tracker ids.
    var libraryID: Int64
    /// What the page already knows of the trackers (anime).
    var anilistID: Int?
    var malID: Int?
    /// False for a local file, Stremio and other sources that cannot search for similar titles.
    var searchesSource = true
}

/// What the model needs from the app: the source's search, the library and the trackers, so tests run without them.
struct SuggestionsBackend: Sendable {
    /// The source's search: query, page (from 1), whether to use the default filters.
    var search: SourceFullList.Search
    var libraryURLs: @Sendable () async -> Set<String>
    var libraryTitles: @Sendable () async -> Set<String>
    var trackerIDs: @Sendable () async -> (anilist: Int?, mal: Int?, mangaUpdates: Int?)
    var fetch: SuggestionsFetch = RecommendationClients.liveFetch
    var cache: SuggestionsCache = .shared
}

extension SuggestionsCache {
    /// In Caches, so it stays out of backups.
    static let shared = SuggestionsCache(
        file: FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first?
            .appendingPathComponent("suggestions.json")
    )
}

/// The cached Recommended list, whole. Its own shape, so an entry from a version that cached only the row's 20 is
/// not read.
private struct CachedRecommendations: Codable {
    var cards: [RecommendedCard]
}

/// Where one row of the section is.
enum SuggestionsPhase<Item: Equatable & Sendable>: Equatable {
    case idle
    case loading
    case loaded([Item])
    case empty
    case failed
}

/// Loads a page's two rows, each from the cache or the network, only when asked: the section asks once it is open and
/// on screen. A load cancelled by collapsing goes back to idle.
@MainActor
@Observable
final class SuggestionsModel {
    private(set) var source: SuggestionsPhase<SourceCard> = .idle
    private(set) var recommended: SuggestionsPhase<RecommendedCard> = .idle
    /// Providers that did not answer, while the rest did.
    private(set) var failedProviders: [Suggestions.Provider] = []
    private(set) var libraryURLs: Set<String> = []
    private(set) var libraryTitles: Set<String> = []
    @ObservationIgnored private var loadedSource: SuggestionsContext?
    @ObservationIgnored private var loadedRecommended: SuggestionsContext?
    /// The Suggestions page's list and its paging; the row does not page.
    private(set) var fullList: SourceFullList?
    @ObservationIgnored private var loadingMore = false

    func isInLibrary(_ card: SourceCard) -> Bool {
        libraryURLs.contains(card.url)
    }

    func isInLibrary(_ card: RecommendedCard) -> Bool {
        libraryTitles.contains(Suggestions.normalise(card.title))
    }

    func markAdded(url: String) {
        libraryURLs.insert(url)
    }

    func loadSource(_ context: SuggestionsContext, backend: SuggestionsBackend, force: Bool = false) async {
        guard force || loadedSource != context || source == .idle else { return }
        loadedSource = context
        libraryURLs = await backend.libraryURLs()
        let key = Suggestions.sourceCacheKey(sourceID: String(context.sourceID), url: context.url)
        if !force, let cached = await backend.cache.value([SourceCard].self, key: key, row: .source) {
            source = cached.isEmpty ? .empty : .loaded(cached)
            return
        }
        source = .loading
        do {
            let cards = try await SuggestionsEngine.sourceRow(
                series: .init(url: context.url, title: context.title),
                altTitles: context.altTitles,
                library: libraryURLs,
                search: { query, useFilters in try await backend.search(query, 1, useFilters) }
            )
            await backend.cache.store(cards, key: key, row: .source, empty: cards.isEmpty)
            source = cards.isEmpty ? .empty : .loaded(cards)
        } catch {
            source = Task.isCancelled ? .idle : .failed
            loadedSource = nil
        }
    }

    /// The Suggestions page: the first page of every search. Not cached (the cache holds the row).
    func loadFullSource(_ context: SuggestionsContext, backend: SuggestionsBackend, force: Bool = false) async {
        guard force || source == .idle else { return }
        source = .loading
        libraryURLs = await backend.libraryURLs()
        var list = SourceFullList(
            series: .init(url: context.url, title: context.title),
            altTitles: context.altTitles,
            library: libraryURLs
        )
        do {
            try await list.loadNext(search: backend.search)
            guard !Task.isCancelled else {
                source = .idle
                return
            }
            fullList = list
            source = list.cards.isEmpty ? .empty : .loaded(list.cards)
        } catch {
            source = Task.isCancelled ? .idle : .failed
        }
    }

    /// The next page of each search, asked for when the Suggestions page's end comes on screen. It runs to the end
    /// even if the reader scrolls away.
    func loadMoreSource(backend: SuggestionsBackend) {
        guard !loadingMore, let current = fullList, current.hasMore else { return }
        loadingMore = true
        Task {
            var list = current
            // Only a first page throws.
            try? await list.loadNext(search: backend.search)
            fullList = list
            source = .loaded(list.cards)
            loadingMore = false
        }
    }

    /// Both the row (which shows the first `rowCap`) and the Recommendations page.
    func loadRecommended(_ context: SuggestionsContext, backend: SuggestionsBackend, force: Bool = false) async {
        guard force || loadedRecommended != context || recommended == .idle else { return }
        loadedRecommended = context
        libraryTitles = await backend.libraryTitles()
        let tracked = await backend.trackerIDs()
        let query = RecommendedQuery(
            kind: context.mode.kind,
            title: context.title,
            synonyms: context.altTitles,
            anilistID: tracked.anilist ?? context.anilistID,
            malID: tracked.mal ?? context.malID,
            mangaUpdatesID: tracked.mangaUpdates
        )
        if !force, let cached = await backend.cache.value(
            CachedRecommendations.self,
            key: query.cacheKey,
            row: .recommended
        )?.cards {
            failedProviders = []
            recommended = cached.isEmpty ? .empty : .loaded(cached)
            return
        }
        recommended = .loading
        failedProviders = []
        let result = await SuggestionsEngine.recommended(query, fetch: backend.fetch)
        // A load the page cancelled (collapsed or scrolled away) still finishes: the answer is cached either way.
        if result.failed.isEmpty {
            await backend.cache.store(
                CachedRecommendations(cards: result.cards),
                key: query.cacheKey,
                row: .recommended,
                empty: result.cards.isEmpty
            )
        }
        failedProviders = result.failed
        if result.cards.isEmpty {
            recommended = result.failed.isEmpty ? .empty : .failed
        } else {
            recommended = .loaded(result.cards)
        }
        if !result.failed.isEmpty {
            loadedRecommended = nil
        }
    }
}
