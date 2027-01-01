import Foundation
import MangaData
import MediaCore
import MediaRuntime

/// The app's side of `SuggestionsBackend`: a manga's source, library and trackers, or an anime's.
extension SuggestionsBackend {
    /// Seconds one source search may take.
    private static let searchTimeout: Duration = .seconds(15)

    @MainActor
    static func manga(_ context: SuggestionsContext, app: AppModel) -> SuggestionsBackend {
        let database = app.database
        let source = app.catalog(id: context.sourceID)
        let mangaID = context.libraryID
        let sourceID = context.sourceID
        return SuggestionsBackend(
            search: { query, page, useFilters in
                guard let source else { return [] }
                let filters = useFilters ? source.filterList() : []
                let found = try await StremioClient.withTimeout(searchTimeout) {
                    try await source.search(page: page, query: query, filters: filters)
                }
                return found.mangas.map { SourceFound(url: $0.url, title: $0.title, cover: $0.thumbnailURL) }
            },
            libraryURLs: { await (try? database.favoriteURLs(source: sourceID)) ?? [] },
            libraryTitles: {
                await Set(((try? database.favoriteTitles()) ?? []).map(Suggestions.normalise))
            },
            trackerIDs: {
                let tracks = await (try? database.tracks(mangaID: mangaID)) ?? []
                func id(_ tracker: TrackerID) -> Int? {
                    tracks.first { $0.syncID == tracker.rawValue && $0.mediaID > 0 }.map { Int($0.mediaID) }
                }
                return (id(.aniList), id(.myAnimeList), id(.mangaUpdates))
            }
        )
    }

    @MainActor
    static func anime(_ context: SuggestionsContext, app: AppModel) -> SuggestionsBackend {
        let database = app.database
        let media = app.media
        let sourceID = context.sourceID
        let mediaID = context.libraryID
        return SuggestionsBackend(
            search: { query, page, _ in
                guard let host = await media.host(for: sourceID) else { return [] }
                let items = try await StremioClient.withTimeout(searchTimeout) { try await host.search(
                    query: query,
                    page: page
                ) }
                return items.map { SourceFound(url: $0.url, title: $0.title, cover: $0.cover) }
            },
            libraryURLs: { await (try? database.favoriteMediaURLs(sourceID: sourceID)) ?? [] },
            libraryTitles: {
                await Set(((try? database.favoriteMediaTitles(kind: .anime)) ?? []).map(Suggestions.normalise))
            },
            trackerIDs: {
                let ids = await (try? database.externalIDs(mediaID: mediaID)) ?? [:]
                return (
                    ids[MediaExternalProvider.anilist].flatMap(Int.init),
                    ids[MediaExternalProvider.mal].flatMap(Int.init),
                    nil
                )
            }
        )
    }
}
