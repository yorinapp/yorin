import MangaData
import MediaCore
import SwiftUI

/// Browse › Discover in Movies & TV: the rows in the user's order, then Edit Discover. Loading rows pulse, a failed
/// row is one quiet line with Retry, empty rows are left out.
struct TVDiscoverView: View {
    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.navigate) private var navigate
    @State private var model = TVDiscoverModel()
    @State private var editing = false
    @State private var playback: PresentedPlayback?
    private var store = MediaModeStore.shared

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 26) {
                ForEach(model.order, id: \.self) { id in
                    row(id)
                }
                Button {
                    editing = true
                } label: {
                    Label("Edit Discover", systemImage: "slider.horizontal.3")
                        .font(.subheadline.weight(.semibold))
                }
                .frame(maxWidth: .infinity)
                .padding(.top, 4)
            }
            .padding(.top, 6)
            .padding(.bottom, 24)
        }
        .refreshable { await model.reload(app: app) }
        .task(id: store.libraryVersion) { await model.start(app: app) }
        .sheet(isPresented: $editing) {
            TVEditDiscoverSheet(model: model)
        }
        .mediaPlayback($playback)
        .accessibilityIdentifier("tvDiscover")
    }

    /// A failed hero, or one without backgrounds, disappears.
    @ViewBuilder
    private var hero: some View {
        switch model.featured {
        case let .ready(items) where !items.isEmpty: TVDiscoverHero(items: items)
        case .loading: DiscoverHeroSkeleton()
        default: EmptyView()
        }
    }

    @ViewBuilder
    private func row(_ id: String) -> some View {
        switch id {
        case TvDiscoverRows.featured:
            hero
        case TvDiscoverRows.continueWatching:
            if !ContinueWatchingStore.shared.visible(model.continueWatching).isEmpty {
                continueRow
            }
        case TvDiscoverRows.recommended:
            if !model.recommended.isEmpty {
                VStack(alignment: .leading, spacing: 10) {
                    DiscoverHeader(title: model.title(id), caption: "Trakt") {
                        navigate(.seeAll(title: model.title(id), list: .traktRecommendations))
                    }
                    TVPosterRow(items: model.recommended)
                }
            }
        case TvDiscoverRows.genres:
            VStack(alignment: .leading, spacing: 10) {
                DiscoverHeader(title: model.title(id))
                TVGenreChips(genres: model.genres) { genre in
                    if let row = model.catalogRows.first(where: { $0.fixed == .popularMovies }) {
                        navigate(.tvCatalog(TVCatalogQuery(
                            title: genre,
                            addonKey: row.addon.manifestURL,
                            type: row.catalog.type,
                            catalogID: row.catalog.id,
                            genre: genre
                        )))
                    }
                }
            }
        default:
            catalogRow(id)
        }
    }

    @ViewBuilder
    private func catalogRow(_ id: String) -> some View {
        let title = model.title(id)
        switch model.rows[id] {
        case let .ready(items) where !items.isEmpty:
            VStack(alignment: .leading, spacing: 10) {
                DiscoverHeader(title: title, caption: model.caption(id), seeAll: seeAll(id))
                TVPosterRow(items: items)
            }
        case .loading:
            VStack(alignment: .leading, spacing: 10) {
                DiscoverHeader(title: title, caption: model.caption(id))
                PosterRowSkeleton()
            }
        case .failed:
            RowFailedLine(title: title) { model.loadRow(id) }
        default:
            EmptyView()
        }
    }

    private func seeAll(_ id: String) -> (() -> Void)? {
        guard let row = model.row(id) else { return nil }
        return {
            navigate(.tvCatalog(TVCatalogQuery(
                title: model.title(id),
                addonKey: row.addon.manifestURL,
                type: row.catalog.type,
                catalogID: row.catalog.id,
                genre: row.extras["genre"]
            )))
        }
    }

    private var continueRow: some View {
        VStack(alignment: .leading, spacing: 10) {
            DiscoverHeader(title: model.title(TvDiscoverRows.continueWatching))
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(alignment: .top, spacing: 14) {
                    ForEach(ContinueWatchingStore.shared.visible(model.continueWatching)) { item in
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
                .padding(.horizontal, 16)
            }
        }
    }
}

/// A horizontal row of add-on posters (118 wide) with `2010 · ★ 8.8` under each.
struct TVPosterRow: View {
    let items: [StremioMetaPreview]

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            LazyHStack(alignment: .top, spacing: 12) {
                ForEach(items, id: \.ref) { item in
                    TVPosterButton(item: item).frame(width: DiscoverMetrics.posterWidth)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

struct TVPosterButton: View {
    let item: StremioMetaPreview

    var body: some View {
        NavigationLink(value: Route.mediaDetail(TVDiscoverModel.target(item))) {
            MediaPosterCell(title: item.name, coverURL: item.poster, subtitle: TVDiscoverModel.caption(item))
        }
        .buttonStyle(.plain)
    }
}

/// Genre capsules; a tap opens that catalog's grid filtered by the genre.
struct TVGenreChips: View {
    let genres: [String]
    let pick: (String) -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(genres, id: \.self) { genre in
                    Button {
                        Haptics.play(.selection)
                        pick(genre)
                    } label: {
                        Text(genre)
                            .font(.subheadline.weight(.medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 8)
                            .background(.primary.opacity(0.07), in: Capsule())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 16)
        }
    }
}

/// The hero: up to six top rated movies with a background, 16:10 cards with the neighbours peeking. Facts line (two
/// genres · year), a white Watch capsule (opens the page) and a round + (adds to the library). A tap on the card
/// opens the page.
struct TVDiscoverHero: View {
    let items: [StremioMetaPreview]

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var current: String?
    @State private var dragging = false

    var body: some View {
        VStack(spacing: 10) {
            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 10) {
                    ForEach(items, id: \.id) { item in
                        TVHeroCard(item: item)
                            .containerRelativeFrame(.horizontal)
                            .id(item.id)
                    }
                }
                .scrollTargetLayout()
            }
            .contentMargins(.horizontal, 16, for: .scrollContent)
            .scrollTargetBehavior(.viewAligned)
            .scrollPosition(id: $current)
            .simultaneousGesture(DragGesture().onChanged { _ in dragging = true }.onEnded { _ in dragging = false })
            let index = items.firstIndex { $0.id == current } ?? 0
            HStack(spacing: 6) {
                ForEach(items.indices, id: \.self) { dot in
                    Circle()
                        .fill(dot == index ? Color.primary.opacity(0.75) : Color.primary.opacity(0.2))
                        .frame(width: 6, height: 6)
                }
            }
            .animation(.snappy, value: index)
            .accessibilityHidden(true)
        }
        .task(id: items.map(\.id)) {
            guard items.count > 1 else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(7))
                guard !Task.isCancelled, !dragging else { continue }
                let index = items.firstIndex { $0.id == current } ?? 0
                let next = items[(index + 1) % items.count].id
                if reduceMotion {
                    current = next
                } else {
                    withAnimation(.smooth(duration: 0.5)) { current = next }
                }
            }
        }
    }
}

private struct TVHeroCard: View {
    let item: StremioMetaPreview

    @Environment(AppModel.self) private var app
    @Environment(\.navigate) private var navigate
    @State private var image: UIImage?

    var body: some View {
        Button {
            navigate(.mediaDetail(TVDiscoverModel.target(item)))
        } label: {
            MediaPlaceholder(seed: item.name, systemImage: "")
                .aspectRatio(16 / 10, contentMode: .fit)
                .overlay {
                    if let image {
                        Image(uiImage: image).resizable().scaledToFill()
                    }
                }
                .overlay {
                    LinearGradient(
                        stops: [
                            .init(color: .clear, location: 0.25),
                            .init(color: .black.opacity(0.45), location: 0.6),
                            .init(color: .black.opacity(0.85), location: 1),
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    )
                }
                .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .overlay(alignment: .bottomLeading) { details }
        .task(id: item.background) { image = await MediaImages.load(item.background) }
        .accessibilityElement(children: .contain)
    }

    private var details: some View {
        VStack(alignment: .leading, spacing: 6) {
            let facts = (item.genres.prefix(2) + [item.year.map(String.init)].compactMap(\.self))
                .joined(separator: " · ")
            if !facts.isEmpty {
                Text(facts).font(.footnote.weight(.medium)).foregroundStyle(.white.opacity(0.8))
            }
            Text(item.name)
                .font(.title2.weight(.bold))
                .foregroundStyle(.white)
                .lineLimit(2)
            HStack(spacing: 10) {
                Button {
                    navigate(.mediaDetail(TVDiscoverModel.target(item)))
                } label: {
                    Label("Watch", systemImage: "play.fill")
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(.black)
                        .padding(.horizontal, 18)
                        .padding(.vertical, 10)
                        .background(Capsule().fill(.white))
                }
                Button {
                    Task {
                        let added = await TVDiscoverModel.addToLibrary(item, database: app.database)
                        Haptics.play(added ? .success : .failure)
                        app.mediaTracking.toasts.show(
                            added ? "Added \(item.name) to your library" : "Couldn't add \(item.name)",
                            style: added ? .success : .failure
                        )
                    }
                } label: {
                    Image(systemName: "plus")
                        .font(.body.weight(.semibold))
                        .foregroundStyle(.white)
                        .frame(width: 40, height: 40)
                        .glassBackground(.ultraThinMaterial, solid: .black.opacity(0.5), in: Circle())
                        .overlay(Circle().strokeBorder(.white.opacity(0.35), lineWidth: 1))
                }
                .accessibilityLabel("Add to library")
            }
            .buttonStyle(.plain)
            .padding(.top, 4)
        }
        .padding(16)
    }
}

/// Edit Discover for Movies & TV: the Anime sheet's list with its own storage.
struct TVEditDiscoverSheet: View {
    let model: TVDiscoverModel

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            let preferences = model.preferences
            List {
                Section {
                    ForEach(model.available, id: \.self) { id in
                        Toggle(isOn: Binding {
                            !preferences.hidden.contains(id)
                        } set: { _ in
                            preferences.toggle(id)
                        }) {
                            Text(model.editTitle(id))
                        }
                    }
                    .onMove { source, destination in
                        var ids = model.available
                        ids.move(fromOffsets: source, toOffset: destination)
                        preferences.order = ids
                    }
                } footer: {
                    Text("Drag to reorder. Hidden rows stay off until you switch them back on.")
                }
                .themedRows()
            }
            .listStyle(.insetGrouped)
            .environment(\.editMode, .constant(.active))
            .themedBackground()
            .navigationTitle("Edit Discover")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button("Reset") { preferences.resetLayout() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .presentationDetents([.medium, .large])
        .formSheetSizing()
    }
}

/// See all for an add-on catalog, paged with `skip`. Cinemeta's rows sort by popularity or rating and take a year or
/// a genre; another add-on's catalog switches type (when it has the same one for the other type) and takes its own
/// genres.
struct TVCatalogGridView: View {
    @Environment(AppModel.self) private var app
    @State private var query: TVCatalogQuery

    init(query: TVCatalogQuery) {
        _query = State(initialValue: query)
    }

    private var addon: StremioAddonRef? {
        app.media.stremio.refs.first { $0.manifestURL == query.addonKey }
    }

    private func catalog(_ id: String) -> StremioCatalog? {
        addon?.manifest.catalogs.first { $0.type == query.type && $0.id == id }
    }

    private var isCinemeta: Bool {
        addon?.manifest.id == TvDiscoverRows.cinemetaID && ["top", "imdbRating", "year"].contains(query.catalogID)
    }

    /// Cinemeta's year, which its year catalog takes as the genre.
    private var year: Int? {
        isCinemeta && query.catalogID == "year" ? query.genre.flatMap(Int.init) : nil
    }

    private var genre: String? {
        isCinemeta && query.catalogID == "year" ? nil : query.genre
    }

    private var sort: String {
        query.catalogID == "imdbRating" ? "rating" : "popular"
    }

    var body: some View {
        SeeAllGrid(
            title: query.title,
            sourceName: addon?.name ?? "The add-on",
            query: query,
            hasFilters: year != nil || genre != nil && catalog(query.catalogID)?.genreRequired != true,
            emptyHint: isCinemeta ? "Try another year or genre." : "Try another genre.",
            clear: clear,
            itemID: { (item: StremioMetaPreview) in item.ref },
            load: load,
            filters: showsFilters ? filters : nil,
            cell: { TVPosterButton(item: $0) }
        )
    }

    /// Cinemeta always has its capsules; another add-on only with a second type or genres.
    private var showsFilters: Bool {
        guard let addon, let current = catalog(query.catalogID) else { return false }
        return isCinemeta || TvDiscoverRows.sibling(addon, of: current) != nil || !current.genreOptions.isEmpty
    }

    @ViewBuilder
    private var filters: some View {
        if isCinemeta {
            cinemetaFilters
        } else if let addon, let current = catalog(query.catalogID) {
            addonFilters(current, sibling: TvDiscoverRows.sibling(addon, of: current))
        }
    }

    @ViewBuilder
    private var cinemetaFilters: some View {
        let capabilities = SeeAll.capabilities(source: "cinemeta", list: "top")
        if year != nil || genre != nil {
            SeeAllClearButton(action: clear)
        }
        SeeAllMenu(title: Self.sortTitle(sort), tinted: true) {
            ForEach(capabilities.sorts, id: \.self) { value in
                SeeAllChoice(title: Self.sortTitle(value), selected: sort == value) {
                    // The year catalog has no order of its own, so Top rated leaves the year.
                    setCinemeta(sort: value, year: value == "rating" ? nil : year, genre: genre)
                }
            }
        }
        if catalog("year") != nil {
            SeeAllYearMenu(year: year) { picked, _ in
                setCinemeta(sort: sort, year: picked, genre: picked == nil ? genre : nil)
            }
        }
        let genres = SeeAll.genres(for: .cinemeta)
        SeeAllMenu(
            title: genre.map { value in genres.first { $0.cinemeta == value }?.label ?? value } ?? "Genre",
            filled: genre != nil
        ) {
            SeeAllChoice(title: "Any", selected: genre == nil) { setCinemeta(sort: sort, year: year, genre: nil) }
            ForEach(genres) { entry in
                SeeAllChoice(title: entry.label, selected: genre == entry.cinemeta) {
                    setCinemeta(sort: sort, year: nil, genre: entry.cinemeta)
                }
            }
        }
    }

    @ViewBuilder
    private func addonFilters(_ current: StremioCatalog, sibling: StremioCatalog?) -> some View {
        let genres = current.genreOptions
        if query.genre != nil, !current.genreRequired {
            SeeAllClearButton(action: clear)
        }
        if let sibling {
            SeeAllMenu(title: TVDiscoverModel.typeName(current.type)) {
                SeeAllChoice(title: TVDiscoverModel.typeName(current.type), selected: true) {}
                SeeAllChoice(title: TVDiscoverModel.typeName(sibling.type), selected: false) {
                    var next = query
                    next.type = sibling.type
                    if !sibling.genreOptions.contains(next.genre ?? "") {
                        next.genre = sibling.genreRequired ? sibling.genreOptions.first : nil
                    }
                    query = next
                }
            }
        }
        if !genres.isEmpty {
            SeeAllMenu(title: query.genre ?? "Genre", filled: query.genre != nil) {
                if !current.genreRequired {
                    SeeAllChoice(title: "Any", selected: query.genre == nil) { query.genre = nil }
                }
                ForEach(genres, id: \.self) { genre in
                    SeeAllChoice(title: genre, selected: query.genre == genre) { query.genre = genre }
                }
            }
        }
    }

    private static func sortTitle(_ sort: String) -> String {
        sort == "rating" ? "Top rated" : "Popular"
    }

    private func setCinemeta(sort: String, year: Int?, genre: String?) {
        let request = SeeAll.cinemetaCatalog(sort: sort, year: year, genre: genre)
        var next = query
        next.catalogID = request.id
        next.genre = request.genre
        query = next
    }

    private func clear() {
        if isCinemeta {
            setCinemeta(sort: sort, year: nil, genre: nil)
        } else {
            query.genre = nil
        }
    }

    private func load(page: Int, loaded: Int) async throws -> SeeAllPage<StremioMetaPreview> {
        guard let addon, let catalog = catalog(query.catalogID) else {
            return SeeAllPage(items: [], more: false)
        }
        var extras: [StremioExtraValue] = []
        if let genre = query.genre {
            extras.append((name: "genre", value: genre))
        }
        if loaded > 0 {
            extras.append((name: "skip", value: String(loaded)))
        }
        let items = try await app.media.stremio.catalog(addon, catalog, extras: extras)
        let more = catalog.pagesWithSkip && SeeAll.hasMore(pageSize: 0, got: items.count, page: page)
        return SeeAllPage(items: items, more: more)
    }
}
