import MangaCore
import MangaData
import MediaCore
import SwiftUI

/// One title in the "Recently added" row, whatever library it is from.
struct RecentlyAddedEntry: Identifiable, Hashable {
    enum Cover: Hashable {
        case manga(url: String?, referer: String?)
        case media(url: String?)
        case novel(NovelRecord)
    }

    let id: String
    let title: String
    /// When it was added to the library, ms.
    let addedAt: Millis
    let route: Route
    let cover: Cover

    /// "Added today", "Added 2 days ago".
    func caption(now: Date = Date(), calendar: Calendar = .current) -> String {
        RecentlyAdded.caption(daysAgo: RecentlyAdded.daysAgo(addedAt: addedAt, now: now, calendar: calendar))
    }
}

/// What each library loads for the row: its titles added in the last 30 days, newest first, at most 20. An empty
/// result hides the row.
@MainActor
enum RecentlyAddedLoader {
    static func manga(app: AppModel, now: Millis = .now) async -> [RecentlyAddedEntry] {
        let records = await (try? app.database.recentlyAdded(
            since: RecentlyAdded.since(now: now),
            limit: RecentlyAdded.limit
        )) ?? []
        return records.compactMap { manga in
            manga.id.map {
                RecentlyAddedEntry(
                    id: "manga-\($0)",
                    title: TitleAliases.shared.display(manga.title),
                    addedAt: manga.dateAdded,
                    route: .manga(id: $0),
                    cover: .manga(url: manga.coverURL, referer: app.referer(sourceID: manga.source))
                )
            }
        }
    }

    static func media(app: AppModel, mode: MediaMode, now: Millis = .now) async -> [RecentlyAddedEntry] {
        let records = await (try? app.database.recentlyAddedMedia(
            kinds: mode.kinds,
            since: RecentlyAdded.since(now: now),
            limit: RecentlyAdded.limit
        )) ?? []
        return records.compactMap { media in
            media.id.map {
                let target = MediaTarget(
                    sourceID: media.sourceID,
                    url: media.url,
                    title: media.title,
                    coverURL: media.thumbnailURL,
                    kind: media.kind
                )
                return RecentlyAddedEntry(
                    id: "media-\($0)",
                    title: TitleAliases.shared.display(media.title, kind: TitleAliases.kind(media.kind)),
                    addedAt: media.dateAdded,
                    route: .mediaDetail(target),
                    cover: .media(url: media.thumbnailURL)
                )
            }
        }
    }

    static func novels(app: AppModel, now: Millis = .now) async -> [RecentlyAddedEntry] {
        let records = await (try? app.database.recentlyAddedNovels(
            since: RecentlyAdded.since(now: now),
            limit: RecentlyAdded.limit
        )) ?? []
        return records.compactMap { novel in
            novel.id.map {
                RecentlyAddedEntry(
                    id: "novel-\($0)",
                    title: novel.title,
                    addedAt: novel.dateAdded,
                    route: .novel(id: $0),
                    cover: .novel(novel)
                )
            }
        }
    }
}

/// A horizontal row of covers under "Recently added" with a "See all" that opens the library sorted by date added.
/// Draws nothing when `entries` is empty.
struct RecentlyAddedRow: View {
    let entries: [RecentlyAddedEntry]
    let seeAll: () -> Void

    @Environment(\.navigate) private var navigate
    @Environment(\.palette) private var palette
    private static let cardWidth: CGFloat = 104

    var body: some View {
        if !entries.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                HStack(alignment: .firstTextBaseline) {
                    Text("Recently added")
                        .font(.title3.weight(.bold))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button("See all", action: seeAll)
                        .font(.body)
                        .foregroundStyle(palette.readableAccent(on: palette.background))
                        .frame(minHeight: 44)
                        .accessibilityHint("Opens the library sorted by date added")
                }
                .padding(.horizontal, 16)
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 12) {
                        ForEach(entries) { entry in
                            Button { navigate(entry.route) } label: { card(entry) }
                                .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 16)
                }
            }
            .padding(.vertical, 4)
        }
    }

    private func card(_ entry: RecentlyAddedEntry) -> some View {
        let caption = entry.caption()
        return VStack(alignment: .leading, spacing: 4) {
            RecentlyAddedCover(cover: entry.cover, title: entry.title)
                .frame(width: Self.cardWidth)
                .coverFrame(cornerRadius: 8)
            Text(entry.title)
                .font(.subheadline.weight(.medium))
                .lineLimit(1)
            Text(caption)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .frame(width: Self.cardWidth, alignment: .leading)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(entry.title), \(caption)")
        .accessibilityAddTraits(.isButton)
    }
}

private struct RecentlyAddedCover: View {
    let cover: RecentlyAddedEntry.Cover
    let title: String

    var body: some View {
        switch cover {
        case let .manga(url, referer):
            CoverImage(url: url, referer: referer, cornerRadius: 8)
        case let .media(url):
            MediaPoster(title: title, coverURL: url, cornerRadius: 8, showsTitle: false)
        case let .novel(novel):
            NovelCoverView(novel: novel, cornerRadius: 8)
        }
    }
}

/// "See all": the mode's library, sorted by date added (newest first).
@MainActor
enum RecentlyAddedSeeAll {
    static func manga(_ preferences: AppPreferences) {
        preferences.librarySort = .dateAdded
        // Date sorts are inverted in J2K: ascending puts the newest first.
        preferences.librarySortAscending = true
        MediaTabSwitch.request(.library)
    }

    static func media(_ mode: MediaMode, defaults: UserDefaults = .standard) {
        defaults.set(
            MediaLibrarySort.dateAdded.rawValue,
            forKey: MediaLibraryDisplaySettings.key(.sort, mode: mode.rawValue)
        )
        defaults.set(false, forKey: MediaLibraryDisplaySettings.key(.reversed, mode: mode.rawValue))
        MediaTabSwitch.request(.library)
    }

    static func novels(defaults: UserDefaults = .standard) {
        defaults.set(NovelLibrarySort.dateAdded.rawValue, forKey: "novel_library_sort")
        MediaTabSwitch.request(.library)
    }
}
