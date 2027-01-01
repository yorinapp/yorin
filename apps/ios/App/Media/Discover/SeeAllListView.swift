import MediaCore
import MediaRuntime
import SwiftUI

/// A row's list that has no filters.
enum SeeAllList: Hashable {
    /// Because you watched: what the row holds.
    case anime([CatalogMedia])
    /// A source's Latest row that the source gives no id to page by: what the row holds.
    case media([MediaItem], sourceID: Int64)
    /// Trakt's Recommended for you: up to 100 movies and 100 shows, interleaved as the row is.
    case traktRecommendations
}

/// See all for a list without filters.
struct SeeAllListView: View {
    let title: String
    let list: SeeAllList

    @Environment(AppModel.self) private var app

    var body: some View {
        switch list {
        case let .anime(items):
            SeeAllGrid(
                title: title,
                sourceName: "AniList",
                query: list,
                itemID: { (media: CatalogMedia) in media.id },
                load: { _, _ in SeeAllPage(items: items, more: false) },
                filters: EmptyView?.none,
                cell: { CatalogPosterButton(media: $0) }
            )
            .catalogOpener()
        case let .media(items, sourceID):
            SeeAllGrid(
                title: title,
                sourceName: "The source",
                query: list,
                itemID: { (item: MediaItem) in item.id },
                load: { _, _ in SeeAllPage(items: items, more: false) },
                filters: EmptyView?.none,
                cell: { item in
                    NavigationLink(value: Route.mediaDetail(MediaTarget.from(item, sourceID: sourceID))) {
                        MediaPosterCell(
                            title: item.title,
                            coverURL: item.cover,
                            subtitle: MediaItemCaption.text(item)
                        )
                    }
                    .buttonStyle(.plain)
                }
            )
        case .traktRecommendations:
            SeeAllGrid(
                title: title,
                sourceName: "Trakt",
                query: list,
                itemID: { (item: StremioMetaPreview) in item.ref },
                load: { _, _ in
                    let items = try await app.tvTracking.allRecommendations()
                    return SeeAllPage(items: items.map(TVDiscoverModel.preview), more: false)
                },
                filters: EmptyView?.none,
                cell: { TVPosterButton(item: $0) }
            )
        }
    }
}
