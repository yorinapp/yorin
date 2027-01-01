import MangaCore
import MangaData
import MediaCore
import SwiftUI

/// Which of the two rows.
enum SuggestionsRow: Hashable {
    case source
    case recommended

    /// The full page's title and its series menu item.
    var pageTitle: String {
        self == .source ? "Suggestions" : "Recommendations"
    }
}

/// What a tap on a suggestion does: open the title, add it, or look for a recommendation in the sources.
@MainActor
enum SuggestionsActions {
    /// A From <source> title's page: stored locally first, as every listing entry.
    static func route(for card: SourceCard, context: SuggestionsContext, app: AppModel) async -> Route? {
        switch context.mode {
        case .manga:
            let manga = SManga(url: card.url, title: card.title, thumbnailURL: card.cover)
            guard let record = try? await app.database.networkToLocalManga(manga, source: context.sourceID),
                  let id = record.id else { return nil }
            return .manga(id: id)
        case .anime:
            return .mediaDetail(MediaTarget(
                sourceID: context.sourceID,
                url: card.url,
                title: card.title,
                coverURL: card.cover
            ))
        }
    }

    /// Long press: into the library, no category (as a listing's add).
    static func addToLibrary(_ card: SourceCard, context: SuggestionsContext, app: AppModel) async -> Bool {
        switch context.mode {
        case .manga:
            let manga = SManga(url: card.url, title: card.title, thumbnailURL: card.cover)
            guard let record = try? await app.database.networkToLocalManga(manga, source: context.sourceID),
                  let id = record.id else { return false }
            return await (try? app.database.setFavorite(mangaID: id, true)) != nil
        case .anime:
            var media = MediaRecord(kind: .anime, sourceID: context.sourceID, url: card.url, title: card.title)
            media.thumbnailURL = card.cover
            guard let record = try? await app.database.networkToLocalMedia(media), let id = record.id else {
                return false
            }
            return await (try? app.database.setMediaFavorite(mediaID: id, true)) != nil
        }
    }

    /// The best single confident match among `results`: one title (by URL) scoring strongly, else nil.
    nonisolated static func confidentMatch(_ title: String, in results: [SourceFound]) -> SourceFound? {
        let strong = results.filter {
            TitleSimilarity.score(title, $0.title) >= TitleSimilarity.strongThreshold
        }
        return Set(strong.map(\.url)).count == 1 ? strong.first : nil
    }

    /// "Open in <source>": the series' own source. One confident match opens its page, else the source's results.
    static func openInSource(_ card: RecommendedCard, context: SuggestionsContext, app: AppModel) async -> Route? {
        let backend: SuggestionsBackend = context.mode == .manga ? SuggestionsBackend
            .manga(context, app: app) : SuggestionsBackend.anime(
                context,
                app: app
            )
        let results = await (try? backend.search(card.title, 1, true)) ?? []
        if let match = confidentMatch(card.title, in: results) {
            return await route(
                for: SourceCard(url: match.url, title: match.title, cover: match.cover, hits: 1),
                context: context,
                app: app
            )
        }
        switch context.mode {
        case .manga: return .source(id: context.sourceID, listing: .search(card.title))
        case .anime: return .mediaSource(id: context.sourceID)
        }
    }

    /// "Search all sources": smart search. One confident match anywhere opens directly, else the search results.
    static func searchAll(
        _ card: RecommendedCard,
        context: SuggestionsContext,
        app: AppModel,
        preferences: AppPreferences
    ) async -> Route {
        switch context.mode {
        case .manga:
            let sources = GlobalSearchModel.searchableSources(
                app.sources.map(SourceItem.init),
                pinned: preferences.pinnedSources,
                hidden: preferences.hiddenSources,
                languages: preferences.filterLanguages,
                onlyPinned: preferences.onlySearchPinned
            )
            let found = await smartSearch(
                card.title,
                sources: sources.compactMap { item in app.catalog(id: item.id).map { (item.id, $0) } }
            )
            if let (sourceID, match) = found,
               let record = try? await app.database.networkToLocalManga(match, source: sourceID),
               let id = record.id {
                return .manga(id: id)
            }
            return .globalSearch(query: card.title)
        case .anime:
            let relation = ShowRelation(
                anilistID: Int64(card.providerID(.anilist) ?? 0),
                malID: card.providerID(.myanimelist).map(Int64.init),
                relation: "",
                type: nil,
                title: card.title,
                altTitle: nil,
                cover: card.cover,
                format: nil,
                status: nil,
                year: nil,
                episodes: nil
            )
            if let match = await RelationFinder.find(relation, preferredSourceID: nil, media: app.media) {
                return .mediaDetail(MediaTarget(
                    sourceID: match.sourceID,
                    url: match.item.url,
                    title: match.item.title,
                    coverURL: match.item.cover
                ))
            }
            if let id = card.providerID(.anilist) {
                return .mediaAniList(id: Int64(id), title: card.title, cover: card.cover)
            }
            return .mediaSourcesHub
        }
    }

    /// Searches sources five at a time for ten seconds; the match when exactly one title is a strong match.
    private nonisolated static func smartSearch(
        _ title: String,
        sources: [(Int64, any Source)]
    ) async -> (Int64, SManga)? {
        let deadline = Date().addingTimeInterval(10)
        var hits: [(Int64, SManga)] = []
        var index = 0
        while index < sources.count, Date() < deadline {
            let batch = sources[index ..< min(index + 5, sources.count)]
            index += 5
            var found: [(Int64, SManga)] = []
            await withTaskGroup(of: [(Int64, SManga)].self) { group in
                for (id, source) in batch {
                    group.addTask {
                        let page = try? await StremioClient.withTimeout(.seconds(8)) {
                            try await source.search(page: 1, query: title, filters: [])
                        }
                        return (page?.mangas ?? [])
                            .filter { TitleSimilarity.score(title, $0.title) >= TitleSimilarity.strongThreshold }
                            .map { (id, $0) }
                    }
                }
                for await part in group {
                    found += part
                }
            }
            hits += found
        }
        return hits.count == 1 ? hits[0] : nil
    }

    /// The provider's page for a recommendation.
    static func providerURL(_ provider: Suggestions.Provider, id: Int, mode: SuggestionsContext.Mode) -> URL? {
        let kind = mode == .manga ? "manga" : "anime"
        return switch provider {
        case .anilist: URL(string: "https://anilist.co/\(kind)/\(id)")
        case .mangaupdates: URL(string: "https://www.mangaupdates.com/series.html?id=\(id)")
        case .myanimelist: URL(string: "https://myanimelist.net/\(kind)/\(id)")
        }
    }
}
