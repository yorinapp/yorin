import MangaData
import MediaCore
import MediaRuntime
import SwiftUI

/// Modern Browse's media models, kept for the app's lifetime so switching modes or styles shows the rows at once
/// instead of asking AniList and the add-ons again. They're the Discover models: same loaders, same caches.
@MainActor
enum ModernMediaModels {
    static let anime = DiscoverModel()
    static let tv = TVDiscoverModel()
}

/// The page around a media mode's sections: hero over the blurred backdrop, then the sections, Customize at the
/// bottom, the mode's accent, and the toolbar.
struct ModernMediaPage<Section: View>: View {
    let mode: MediaMode
    let heroState: HeroState
    @Binding var heroCurrent: String?
    @Binding var customizing: Bool
    @Binding var showingExtensions: Bool
    let refresh: () async -> Void
    let ids: [String]
    @ViewBuilder var section: (String) -> Section

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    private var store = BrowseStyleStore.shared

    init(
        mode: MediaMode,
        heroState: HeroState,
        heroCurrent: Binding<String?>,
        customizing: Binding<Bool>,
        showingExtensions: Binding<Bool>,
        refresh: @escaping () async -> Void,
        ids: [String],
        @ViewBuilder section: @escaping (String) -> Section
    ) {
        self.mode = mode
        self.heroState = heroState
        _heroCurrent = heroCurrent
        _customizing = customizing
        _showingExtensions = showingExtensions
        self.refresh = refresh
        self.ids = ids
        self.section = section
    }

    private var heroItem: ShelfItem? {
        let entries = heroState.entries
        return (entries.first { $0.id == heroCurrent } ?? entries.first)?.item
    }

    var body: some View {
        let layout = store.layout(for: mode)
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: ModernMetrics.sectionSpacing) {
                    // The search field is always first.
                    section(BrowseSection.search).id(BrowseSection.search)
                    if layout.showsHero {
                        switch heroState {
                        case .loading: ModernHeroSkeleton()
                        case let .ready(entries) where !entries.isEmpty: ModernHero(
                                entries: entries,
                                current: $heroCurrent
                            )
                        default: EmptyView()
                        }
                    }
                    ForEach(ids, id: \.self) { section($0).id($0) }
                    CustomizeBrowseFooter { customizing = true }
                }
                .padding(.top, 8)
                .padding(.bottom, 32)
                .background(alignment: .top) {
                    if layout.showsHero, heroItem != nil {
                        ModernBackdrop(url: heroItem?.art ?? heroItem?.cover)
                            .frame(height: 640)
                            .offset(y: -220)
                            .animation(reduceMotion ? nil : .easeInOut(duration: 0.6), value: heroItem?.id)
                    }
                }
            }
            .task { await BrowseDebugScroll.run(proxy) }
        }
        .themedBackground()
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button { showingExtensions = true } label: { Label("Extensions", systemImage: "puzzlepiece.extension") }
                    .accessibilityIdentifier("browse-extensions")
            }
            ToolbarItem(placement: .topBarTrailing) {
                BrowseOptionsMenu(mode: mode, customize: { customizing = true }, extra: {
                    NavigationLink(value: Route.manageSources(mode)) {
                        Label("Manage sources", systemImage: "slider.horizontal.3")
                    }
                    if mode == .anime {
                        NavigationLink(value: Route.schedule) {
                            Label("Schedule", systemImage: "calendar")
                        }
                    }
                })
            }
        }
        .pushesSources($showingExtensions, route: .extensions(ExtensionsTab(mode: mode)))
        .sheet(isPresented: $customizing) {
            CustomizeBrowseSheet(mode: mode)
        }
        .accessibilityIdentifier("browse.modern")
    }
}

/// A search pushed from Modern's search field: the Search tab's scoped search, opened on the query.
struct ModernMediaSearchPage: View {
    let mode: MediaMode
    let query: String

    var body: some View {
        ScopedSearchView(mode: mode, query: query, section: true)
            .navigationTitle("Search")
            .navigationBarTitleDisplayMode(.inline)
            .themedBackground()
    }
}

// MARK: Anime

/// Modern Browse in Anime: search, the trending carousel, Continue watching, your sources, AniList's rows, each
/// source's latest, genres, then the sources grid.
struct ModernAnimeBrowseView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.navigate) private var navigate
    @Environment(\.catalogActions) private var actions
    @State private var customizing = false
    @State private var showingExtensions = false
    @State private var heroCurrent: String?
    @State private var playback: PresentedPlayback?
    private let model = ModernMediaModels.anime
    private var store = BrowseStyleStore.shared
    private var modes = MediaModeStore.shared

    private var layout: BrowseLayout {
        store.layout(for: .anime)
    }

    /// The installed anime sources not hidden from Browse, one per source.
    private var groups: [SourceGroupRow] {
        SourceGroupRow.media(mode: .anime, app: app, preferences: preferences)
    }

    /// CloudStream extensions on a Yorin Server whose types include anime, listed as anime sources.
    private var cloudStreamTiles: [SourceTileItem] {
        ModernMediaSources.cloudStreamTiles(app, pinned: preferences.pinnedSources)
    }

    /// A source tile opens its browse page; an add-on tile (its key is not a number) opens the add-on's.
    private func openSource(_ tile: SourceTileItem) {
        if let id = Int64(tile.id) {
            navigate(.mediaSource(id: id))
        } else {
            navigate(.stremioAddon(key: tile.id))
        }
    }

    private var sectionIDs: [String] {
        BrowseLayoutLogic.visible(
            layout: layout,
            available: BrowseSection.fixed(for: .anime)
                + groups.map { BrowseSection.sourceShelf($0.shelfAnchor(in: layout)) },
            defaults: BrowseSection.defaultOrder(for: .anime)
        ) { _ in true }
    }

    var body: some View {
        ModernMediaPage(
            mode: .anime,
            heroState: heroState,
            heroCurrent: $heroCurrent,
            customizing: $customizing,
            showingExtensions: $showingExtensions,
            refresh: {
                await model.reload(app: app)
                await ModernScheduleStore.shared.load(adult: model.preferences.adult, force: true)
            },
            ids: sectionIDs,
            section: { id in section(id) }
        )
        .task(id: modes.libraryVersion) { await model.start(app: app) }
        .onChange(of: app.media.installed) { Task { await model.syncSources(app: app) } }
        .mediaPlayback($playback)
    }

    private var heroState: HeroState {
        switch model.featured {
        case .loading: .loading
        case .failed: .none
        case let .ready(items): .ready(items.map(heroEntry))
        }
    }

    private func heroEntry(_ media: CatalogMedia) -> HeroEntry {
        HeroEntry(
            item: item(media),
            eyebrow: (media.genres.prefix(2) + [media.startYear.map(String.init)].compactMap(\.self))
                .joined(separator: " · "),
            primaryTitle: "Watch",
            primaryImage: "play.fill",
            primary: { actions.open(media) },
            secondaryImage: "plus",
            secondaryLabel: "Plan to watch",
            secondary: { actions.addToPlan(media) }
        )
    }

    private func item(_ media: CatalogMedia, caption: String? = nil) -> ShelfItem {
        ShelfItem(
            id: String(media.id),
            title: media.title,
            subtitle: caption ?? media.posterCaption,
            cover: media.cover,
            art: media.banner,
            inLibrary: model.links.inLibrary[media.id] != nil
        )
    }

    @ViewBuilder
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private func section(_ id: String) -> some View {
        switch id {
        case BrowseSection.search:
            ModernSearchField(prompt: "Search anime", history: preferences.searchHistory) { query in
                preferences.recordSearch(query)
                navigate(.mediaSearch(.anime, query: query))
            }
        case BrowseSection.continueReading:
            if !ContinueWatchingStore.shared.visible(model.continueWatching).isEmpty {
                ModernContinueWatching(
                    items: ContinueWatchingStore.shared.visible(model.continueWatching),
                    playback: $playback
                )
            }
        case BrowseSection.pinnedSources:
            if !groups.isEmpty || !cloudStreamTiles.isEmpty {
                SourceQuickStrip(
                    title: "Your sources",
                    sources: ModernMediaSources.quick(
                        groups.map { ModernMediaSources.tile($0, pinned: preferences.pinnedSources) }
                            + cloudStreamTiles,
                        pinned: preferences.pinnedSources,
                        hidden: preferences.hiddenSources
                    ),
                    open: openSource,
                    manage: { showingExtensions = true },
                    itemMenu: { ModernMediaSources.pinMenu($0, preferences: preferences) }
                )
            }
        case BrowseSection.allSources:
            // Jellyfin / Emby servers and shared folders, each opening its library.
            ModernServerGrids()
            if !groups.isEmpty || !cloudStreamTiles.isEmpty {
                SourcesGridSection(
                    title: "All sources",
                    sources: ModernMediaSources.visible(
                        groups.map { ModernMediaSources.tile($0, pinned: preferences.pinnedSources) }
                            + cloudStreamTiles,
                        hidden: preferences.hiddenSources
                    ),
                    open: openSource,
                    itemMenu: { ModernMediaSources.pinMenu($0, preferences: preferences) }
                )
            }
        case BrowseSection.schedule:
            ModernScheduleShelf(style: layout.cardStyle, size: layout.coverSize) { model.links.inLibrary[$0] != nil }
        case DiscoverRow.because.rawValue:
            ForEach(model.because) { row in
                let title = "Because you watched \(row.seed.title)"
                catalogShelf(
                    title: title,
                    state: row.state,
                    retry: { model.loadBecause(row.seed) },
                    seeAll: row.state.value?.isEmpty == false
                        ? { navigate(.seeAll(title: title, list: .anime(row.state.value ?? []))) }
                        : nil
                )
            }
        case DiscoverRow.genres.rawValue:
            VStack(alignment: .leading, spacing: 12) {
                ModernSectionHeader(title: "Genres")
                GenreChips { genre in
                    var query = model.query(for: .popular)
                    query.genre = genre
                    navigate(.discoverGrid(title: genre, query: query))
                }
            }
        default:
            if let row = DiscoverRow(rawValue: id), DiscoverRow.catalogRows.contains(row) {
                catalogShelf(
                    title: row.title,
                    caption: row == .season ? model.seasonCaption : nil,
                    state: model.rows[row] ?? .loading,
                    retry: { model.loadRow(row) },
                    seeAll: { navigate(.discoverGrid(title: row.title, query: model.query(for: row))) }
                )
            } else if let sourceID = BrowseSection.sourceID(of: id) {
                sourceShelf(sourceID)
            }
        }
    }

    private func catalogShelf(
        title: String,
        caption: String? = nil,
        state: Loadable<[CatalogMedia]>,
        retry: @escaping () -> Void,
        seeAll: (() -> Void)? = nil,
        itemCaption: ((CatalogMedia) -> String?)? = nil
    ) -> some View {
        let items = state.value ?? []
        let shelfState: Loadable<[ShelfItem]> = switch state {
        case .loading: .loading
        case let .failed(message): .failed(message)
        case let .ready(list): .ready(list.map { item($0, caption: itemCaption?($0)) })
        }
        let find = { (shelf: ShelfItem) in items.first { String($0.id) == shelf.id } }
        return ModernShelf(
            title: title,
            state: shelfState,
            style: layout.cardStyle,
            size: layout.coverSize,
            retry: retry,
            open: { shelf in find(shelf).map(actions.open) },
            header: { ModernSectionHeader(title: title, caption: caption, seeAll: seeAll) },
            itemMenu: { shelf in
                if let media = find(shelf) {
                    Button("Watch", systemImage: "play.fill") { actions.open(media) }
                    Button("Info", systemImage: "info.circle") { actions.info(media) }
                    Button("Plan to watch", systemImage: "plus") { actions.addToPlan(media) }
                }
            }
        )
    }

    @ViewBuilder
    private func sourceShelf(_ anchor: Int64) -> some View {
        let group = groups.first { $0.contains(anchor) }
        let sourceID = group?.open.id ?? anchor
        let name = group?.name ?? "Source"
        let icon = group?.open.iconURL
        let state: Loadable<[ShelfItem]>? = switch model.sources[sourceID] {
        case nil: nil
        case .loading: .loading
        case let .failed(message): .failed(message)
        case let .ready(latest): .ready(latest.items.enumerated().map { index, media in
                ShelfItem(
                    id: "\(index)",
                    title: media.title,
                    subtitle: MediaItemCaption.text(media),
                    cover: media.cover
                )
            })
        }
        let latest = model.sources[sourceID]?.value
        if let state {
            ModernShelf(
                title: name,
                state: state,
                style: layout.cardStyle,
                size: layout.coverSize,
                retry: { model.loadSource(sourceID, app: app) },
                open: { shelf in
                    if let index = Int(shelf.id), let media = latest?.items[safe: index] {
                        navigate(.mediaDetail(MediaTarget.from(media, sourceID: sourceID)))
                    }
                },
                header: {
                    ModernSectionHeader(
                        title: name,
                        caption: latest?.title.isEmpty == false ? latest?.title : "Latest",
                        seeAll: latest.flatMap { latest in
                            latest.items.isEmpty ? nil : {
                                if let rowID = latest.rowID {
                                    navigate(.mediaSourceRow(sourceID: sourceID, rowID: rowID, title: latest.title))
                                } else {
                                    navigate(.seeAll(title: name, list: .media(latest.items, sourceID: sourceID)))
                                }
                            }
                        },
                        group: group,
                        icon: { SourceIcon(name: name, url: icon, size: 30) }
                    )
                },
                itemMenu: { _ in EmptyView() }
            )
        }
    }
}

/// Continue watching as wide cards with progress; a tap resumes, a long press opens the details.
struct ModernContinueWatching: View {
    let items: [MediaHistoryItem]
    @Binding var playback: PresentedPlayback?

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.navigate) private var navigate

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ModernSectionHeader(title: "Continue watching")
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(items) { item in
                        Button {
                            Task {
                                do {
                                    try await CardPlay.resume(
                                        item, app: app, incognito: preferences.incognitoMode, navigate: navigate
                                    ) { playback = $0 }
                                } catch {
                                    navigate(.mediaDetail(item.target))
                                }
                            }
                        } label: {
                            ContinueWatchingCard(item: item)
                        }
                        .buttonStyle(.plain)
                        .continueWatchingRemovable(item)
                        .contextMenu {
                            Button("Details", systemImage: "info.circle") { navigate(.mediaDetail(item.target)) }
                            ContinueWatchingRemoveButton(item: item)
                        }
                    }
                }
                .padding(.horizontal, ModernMetrics.gutter)
            }
            .scrollClipDisabled()
        }
    }
}

/// Media sources and add-ons as Modern tiles. Pins and hidden ones are the shared `AppPreferences` sets, as in
/// Traditional Browse and on every other kind.
@MainActor
enum ModernMediaSources {
    static func tile(_ source: MediaHub.SourceSummary) -> SourceTileItem {
        tile(source, pinned: [])
    }

    /// One tile for a source in all its languages, opening the picked one.
    static func tile(_ group: SourceGroupRow, pinned: Set<String>) -> SourceTileItem {
        SourceTileItem(
            id: String(group.open.id),
            name: group.name,
            iconURL: group.open.iconURL,
            subtitle: [Optional(group.languageLine), group.open.runtime].compactMap(\.self).joined(separator: " · "),
            lang: group.open.lang,
            pinned: group.isPinned(pinned),
            group: group
        )
    }

    static func tile(_ source: MediaHub.SourceSummary, pinned: Set<String>) -> SourceTileItem {
        SourceTileItem(
            id: String(source.id),
            name: source.name,
            iconURL: source.iconURL,
            subtitle: [Optional(SourceSections.languageName(source.lang)), source.isVerified ? nil : "External"]
                .compactMap(\.self).joined(separator: " · "),
            lang: source.lang,
            pinned: pinned.contains(String(source.id))
        )
    }

    static func tile(_ addon: InstalledStremioAddon, pinned: Set<String>, icon: String? = nil) -> SourceTileItem {
        SourceTileItem(
            id: addon.key,
            name: addon.name,
            iconURL: (icon ?? addon.manifest.logo).flatMap(URL.init(string:)),
            subtitle: addon.ref.needsSetup ? "Needs setting up again" : addon.ref.enabled ? addon.servesLine : "Off",
            pinned: pinned.contains(addon.key)
        )
    }

    /// The anime CloudStream extensions as source tiles (a mixed extension is here and in Movies & TV).
    @MainActor
    static func cloudStreamTiles(_ app: AppModel, pinned: Set<String>) -> [SourceTileItem] {
        app.media.stremio.addons.filter { app.yorinServer.modes(forAddon: $0.key).anime }.map {
            tile($0, pinned: pinned, icon: app.yorinServer.iconURL(forAddon: $0.key))
        }
    }

    /// Hidden ones left out, then pinned first, each part in the order given.
    static func quick(_ tiles: [SourceTileItem], pinned: Set<String>, hidden: Set<String> = []) -> [SourceTileItem] {
        let shown = visible(tiles, hidden: hidden)
        let isPinned = { (tile: SourceTileItem) in tile.group?.isPinned(pinned) ?? pinned.contains(tile.id) }
        let pinnedTiles = shown.filter(isPinned)
            .map { tile in
                var tile = tile
                tile.pinned = true
                return tile
            }
        return pinnedTiles + shown.filter { !isPinned($0) }
    }

    /// The tiles not hidden from Browse.
    static func visible(_ tiles: [SourceTileItem], hidden: Set<String>) -> [SourceTileItem] {
        tiles.filter { !hidden.contains($0.id) }
    }

    @ViewBuilder
    static func pinMenu(_ tile: SourceTileItem, preferences: AppPreferences) -> some View {
        let keys = tile.group?.keys ?? [tile.id]
        let pinned = keys.contains(where: preferences.pinnedSources.contains)
        Button(pinned ? "Unpin" : "Pin", systemImage: pinned ? "pin.slash" : "pin") {
            for key in keys where preferences.pinnedSources.contains(key) == pinned {
                preferences.togglePinned(key: key)
            }
        }
        Button("Hide from Browse", systemImage: "eye.slash") {
            for key in keys {
                preferences.setHidden(true, key: key)
            }
        }
    }
}

private extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
