import SwiftUI

/// See all for an AniList row: pages of 30 under a row of filter capsules (Sort, Year, Season, Format, Genre).
/// Long-press a poster for the info page.
struct DiscoverGridView: View {
    let title: String

    @State private var query: CatalogQuery

    static let perPage = 30
    private let client = AniListCatalogClient.shared

    init(title: String, query: CatalogQuery) {
        self.title = title
        _query = State(initialValue: query)
    }

    var body: some View {
        SeeAllGrid(
            title: title,
            sourceName: "AniList",
            query: query,
            hasFilters: hasFilters,
            clear: clear,
            itemID: { (media: CatalogMedia) in media.id },
            load: { page, _ in
                let result = try await client.browse(query, page: page, perPage: Self.perPage)
                return SeeAllPage(items: result.items, more: result.hasNextPage)
            },
            filters: DiscoverFilterBar(query: $query, hasFilters: hasFilters, clear: clear),
            cell: { CatalogPosterButton(media: $0) }
        )
        .catalogOpener()
    }

    private var hasFilters: Bool {
        query.year != nil || query.decade != nil || query.season != nil || query.format != nil || query.genre != nil
    }

    private func clear() {
        query.year = nil
        query.decade = nil
        query.season = nil
        query.format = nil
        query.genre = nil
    }
}

/// The AniList grid's filter capsules. Each opens a short menu with "Any" first.
struct DiscoverFilterBar: View {
    @Binding var query: CatalogQuery
    let hasFilters: Bool
    let clear: () -> Void

    var body: some View {
        if hasFilters {
            SeeAllClearButton(action: clear)
        }
        SeeAllMenu(title: query.sort.title, tinted: true) {
            ForEach(CatalogSort.browsable, id: \.self) { sort in
                SeeAllChoice(title: sort.title, selected: query.sort == sort) { query.sort = sort }
            }
        }
        SeeAllYearMenu(year: query.year, decade: query.decade, decades: true) { year, decade in
            query.year = year
            query.decade = decade
            // A season needs a single year.
            if year == nil {
                query.season = nil
            }
        }
        SeeAllMenu(title: query.season?.title ?? "Season", filled: query.season != nil) {
            SeeAllChoice(title: "Any", selected: query.season == nil) { query.season = nil }
            ForEach(CatalogSeason.allCases, id: \.self) { season in
                SeeAllChoice(title: season.title, selected: query.season == season) {
                    query.season = season
                    // A season needs a year: the current one unless one is set.
                    query.decade = nil
                    if query.year == nil {
                        query.year = AniListQueries.season(of: Date()).1
                    }
                }
            }
        }
        SeeAllMenu(title: query.format?.title ?? "Format", filled: query.format != nil) {
            SeeAllChoice(title: "Any", selected: query.format == nil) { query.format = nil }
            ForEach(CatalogFormat.allCases, id: \.self) { format in
                SeeAllChoice(title: format.title, selected: query.format == format) { query.format = format }
            }
        }
        SeeAllMenu(title: query.genre ?? "Genre", filled: query.genre != nil) {
            SeeAllChoice(title: "Any", selected: query.genre == nil) { query.genre = nil }
            ForEach(AniListQueries.genres, id: \.self) { genre in
                SeeAllChoice(title: genre, selected: query.genre == genre) { query.genre = genre }
            }
        }
    }
}
