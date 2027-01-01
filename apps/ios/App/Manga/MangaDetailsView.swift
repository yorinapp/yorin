// swiftlint:disable type_body_length -- the iPad title page v2 header and chapter tools join the page

import MangaCore
import MangaData
import SwiftUI
import YorinAccount

/// J2K's manga details: header, actions, description, then the chapter list and its tools.
struct MangaDetailsView: View {
    let mangaID: Int64

    @Environment(AppModel.self) var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.palette) private var palette
    @Environment(\.navigate) private var navigate
    @Environment(\.colorScheme) private var colorScheme
    @State var model: MangaDetailsModel
    @State private var selection: Set<Int64> = []
    @State private var selecting = false
    @State private var showingCategories = false
    @State private var showingChapterOptions = false
    @State private var showingTracking = false
    @State private var showingShareCard = false
    @State private var customizing = false
    private let titleLayout = TitleLayout(.manga)
    @State private var socialSheet: SocialSheet? // Friends builds: suggest to a friend
    @State private var recommending: RecommendTarget? // Yorin account: recommend to a friend
    @State private var duplicates = DuplicateCheck()
    /// The manga as the source has it while the edit sheet is open.
    @State private var editing: MangaRecord?
    /// The categories a just-removed manga was in, while the "Removed from library" undo shows.
    @State private var removedFrom: Set<Int64>?
    /// Where the header row is on screen, for the backdrop behind it.
    @State private var headerTop: CGFloat = 0
    @State private var headerHeight: CGFloat = 470
    @AppStorage(DetailsExtras.personalKey) var showPersonalRows = false
    @State private var width: CGFloat = 0
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(mangaID: Int64) {
        self.mangaID = mangaID
        _model = State(initialValue: MangaDetailsModel(mangaID: mangaID))
    }

    var body: some View {
        let card = palette.card(dark: colorScheme == .dark)
        Group {
            if let manga = model.manga, twoColumns {
                // Wide windows (title page v2): the full-width header and chapter cards in two columns, with a
                // scrubber on the right edge and a slim bar pinned once the header has scrolled away.
                ScrollViewReader { proxy in
                    detailsList {
                        headerSection(manga)
                        suggestionsSection(manga)
                        chapterSection(card: card, proxy: proxy)
                        extrasSection(manga)
                    }
                    .overlay(alignment: .top) {
                        if padBarShown {
                            padPinnedBar(manga, proxy: proxy)
                                .transition(.opacity)
                        }
                    }
                    .overlay(alignment: .trailing) {
                        if model.displayedChapters.count > 30 {
                            ChapterScrubber(
                                titles: model.displayedChapters.map { ChapterList.title($0, flags: model.flags) },
                                pairIDs: chapterPairs(model.displayedChapters).map(\.id)
                            ) { id in
                                proxy.scrollTo(id, anchor: .top)
                            }
                        }
                    }
                    .animation(.easeInOut(duration: 0.2), value: padBarShown)
                }
            } else {
                detailsList {
                    if let manga = model.manga {
                        headerSection(manga)
                        suggestionsSection(manga)
                        chapterSection(card: card, proxy: nil)
                        extrasSection(manga)
                    } else if model.error == nil {
                        ProgressView().frame(maxWidth: .infinity).listRowBackground(Color.clear)
                    } else if let error = model.error {
                        ContentUnavailableView(error, systemImage: "exclamationmark.triangle")
                            .listRowBackground(Color.clear)
                    }
                }
            }
        }
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(alignment: .top) {
            // Behind the list, spanning the full width; it follows the header as the list scrolls.
            if let manga = model.manga {
                MangaHeaderBackdrop(
                    url: manga.coverURL,
                    referer: app.referer(sourceID: manga.source),
                    headerTop: headerTop
                )
                .ignoresSafeArea()
            }
        }
        .themedBackground()
        .navigationBarTitleDisplayMode(.inline)
        .navigationTitle(selecting ? "\(selection.count) selected" : "")
        // The selection actions live in the bottom toolbar, which the tab bar would cover.
        .toolbar(selecting ? .hidden : .automatic, for: .tabBar)
        .refreshable {
            Haptics.play(.press)
            await model.refresh(app: app)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            VStack(spacing: 10) {
                if let removedFrom {
                    UndoSnackbar(message: "Removed from library") {
                        self.removedFrom = nil
                        Task { await model.setFavorite(true, categories: removedFrom, app: app) }
                    } expire: {
                        self.removedFrom = nil
                    }
                }
                TrackerReadPrompt(mangaID: mangaID, readCount: model.chapters.count(where: \.read))
                if !selecting {
                    ContinueFromDeviceBanner(mangaID: mangaID, reloadKey: model.chapters.positionKey)
                    CatchUpBanner(mangaID: mangaID, chapters: model.chapters)
                }
                readButton
            }
            .motionAnimation(Motion.bouncy, value: removedFrom)
        }
        .toolbar { toolbar }
        .titlePageEditor(.manga, isPresented: $customizing) { previewContent }
        .sheet(isPresented: $showingCategories, onDismiss: {
            Task { await model.reloadCategories(app: app) }
        }, content: {
            CategoryPicker(
                categories: model.categories,
                selected: model.mangaCategories,
                confirmTitle: model.manga?.favorite == true ? "Save" : "Add"
            ) { chosen in
                Task {
                    if model.manga?.favorite == true {
                        await model.setCategories(chosen, app: app)
                    } else {
                        await model.setFavorite(true, categories: chosen, app: app)
                    }
                }
            }
            .presentationDetents([.medium]).formSheetSizing()
        })
        .sheet(isPresented: $showingTracking, onDismiss: reloadTracks, content: {
            if let manga = model.manga {
                TrackingSheet(manga: manga).presentationDetents([.medium, .large]).formSheetSizing()
            }
        })
        .socialSheet($socialSheet)
        .sheet(item: $recommending) { target in
            NavigationStack { RecommendSheet(item: target.item, kind: target.kind) }
                .presentationDetents([.medium, .large])
        }
        .socialMangaDetails()
        .sheet(isPresented: $showingShareCard) {
            if let manga = model.manga {
                ShareCardSheet(
                    manga: manga,
                    chapters: model.chapters,
                    sourceName: model.sourceName,
                    url: webURL(for: manga)
                )
            }
        }
        .sheet(item: $editing) { source in
            if let manga = model.manga {
                EditMangaSheet(
                    manga: manga,
                    source: source,
                    referer: app.referer(sourceID: manga.source)
                ) { edit, cover in
                    Task { await model.saveEdits(edit, cover: cover, app: app) }
                }
                .formSheetSizing()
            }
        }
        .duplicateDialog(duplicates) { _ in Task { await model.load(app: app) } }
        .sheet(isPresented: $showingChapterOptions) {
            ChapterOptionsSheet(model: model)
                .presentationDetents([.medium]).formSheetSizing()
        }
        .task {
            if model.manga == nil {
                await model.load(app: app)
            }
        }
        .mangaHandoff(model.manga)
        .task(id: model.chapters.count) {
            if let manga = model.manga {
                app.downloads.scan(model.chapters, manga: manga, sourceName: model.sourceName)
            }
        }
    }

    // MARK: Pieces

    /// The side panel beside the page: an iPad window wide enough for both.
    private var twoColumns: Bool {
        AdaptiveLayout.isPadRegular(sizeClass) && width >= 760
    }

    /// The pinned bar shows once the header has scrolled up under the navigation bar.
    private var padBarShown: Bool {
        headerTop + headerHeight < 150
    }

    private func chapterShort(_ chapter: ChapterRecord) -> String {
        guard chapter.isRecognizedNumber else { return chapter.name }
        let number = chapter.chapterNumber
        return "Ch. " + (number == number.rounded() ? String(Int(number)) : String(number))
    }

    private func padPrimary(_ manga: MangaRecord) -> PadPrimary {
        let next = ChapterList.nextToRead(model.chapters)
        let started = ChapterList.hasStarted(model.chapters)
        return .init(
            title: next.map { started ? "Continue \(chapterShort($0))" : "Start \(chapterShort($0))" } ?? "Read",
            systemImage: "book.fill",
            enabled: next?.id != nil
        ) {
            if let id = next?.id {
                navigate(.reader(mangaID: mangaID, chapterID: id))
            }
        }
    }

    private func padMeta(_ manga: MangaRecord) -> String {
        let status = MangaStatus(rawValue: manga.status) ?? .unknown
        var parts: [String] = []
        if let author = manga.author, !author.isEmpty {
            parts.append(author)
        }
        if status != .unknown {
            parts.append(status.title)
        }
        parts.append(model.sourceName)
        if !model.chapters.isEmpty {
            parts.append("\(model.chapters.count) chapters")
        }
        return parts.joined(separator: " · ")
    }

    /// The iPad's header (title page v2): the same one the shows have, with Continue Ch. N.
    private func phoneHeader(_ manga: MangaRecord) -> MangaHeader {
        MangaHeader(
            manga: manga,
            sourceName: model.sourceName,
            referer: app.referer(sourceID: manga.source),
            categoryNames: model.categoryNames,
            trackedBy: model.trackedBy,
            addToLibrary: addToLibrary,
            removeFromLibrary: removeFromLibrary,
            editCategories: { showingCategories = true },
            openTracking: { showingTracking = true },
            webURL: webURL(for: manga),
            shareImage: { showingShareCard = true },
            available: barAvailable(manga),
            extraButton: { extraButton($0, manga: manga) }
        )
    }

    private func padHeader(_ manga: MangaRecord) -> some View {
        let primary = padPrimary(manga)
        return PadTitleHeader(
            eyebrow: "Manga",
            title: manga.displayTitle,
            subtitle: TitlePageLayout.otherTitle(
                shown: manga.displayTitle,
                other: TitleAliases.shared.otherName(manga.title, kind: .manga),
                enabled: titleLayout.value.showOtherTitle
            ),
            meta: padMeta(manga),
            synopsis: manga.description,
            primary: primary,
            accent: palette.primary,
            onAccent: palette.onPrimary
        ) {
            CoverImage(url: manga.coverURL, referer: app.referer(sourceID: manga.source), cornerRadius: 12)
        } chip: {
            EmptyView()
        } buttons: {
            // The phone's own action bar, in the style and order "Customize page" sets.
            phoneHeader(manga).actions.frame(maxWidth: 560)
        }
    }

    private func padPinnedBar(_ manga: MangaRecord, proxy: ScrollViewProxy) -> some View {
        let primary = padPrimary(manga)
        return PadPinnedBar(title: manga.displayTitle, subtitle: padMeta(manga)) {
            CoverImage(url: manga.coverURL, referer: app.referer(sourceID: manga.source), cornerRadius: 5)
        } trailing: {
            PadPinnedButton(
                title: primary.title,
                systemImage: primary.systemImage,
                enabled: primary.enabled,
                accent: palette.primary,
                onAccent: palette.onPrimary,
                action: primary.action
            )
        }
    }

    /// The ⋯ menu's content, shared by the toolbar and the iPad header.
    private var moreMenu: some View {
        TitleMenu(
            layout: titleLayout.value,
            entries: menuEntries,
            inBar: titleLayout.value.shownButtons(available: barAvailable(model.manga)),
            actions: barActionEntries,
            customize: { customizing = true }
        )
    }

    private func detailsList(@ViewBuilder content: () -> some View) -> some View {
        List { content() }
            .listStyle(.insetGrouped)
            .listSectionSpacing(.compact)
            // The header carries its own spacing; the list's top inset left a gap under Back.
            .contentMargins(.top, 0, for: .scrollContent)
            .environment(\.defaultMinListRowHeight, 40)
    }

    private func headerSection(_ manga: MangaRecord) -> some View {
        Section {
            if twoColumns {
                padHeader(manga)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).minY
                    } action: { top in
                        headerTop = top
                    }
                    .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { headerHeight = $0 }
                    .listRowInsets(EdgeInsets(top: 0, leading: -16, bottom: 0, trailing: -16))
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            } else {
                phoneHeader(manga)
                    .onGeometryChange(for: CGFloat.self) { proxy in
                        proxy.frame(in: .global).minY
                    } action: { top in
                        headerTop = top
                    }
                    .listRowInsets(EdgeInsets())
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            ReleaseRhythmRow(manga: manga, chapters: model.chapters)
            SeriesStatsRow(manga: manga, chapters: model.chapters)

            if let error = model.error {
                errorBanner(error, manga: manga)
                    .listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 8, trailing: 0))
                    .listRowBackground(Color.clear)
            }
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        if selecting {
            ToolbarItem(placement: .topBarLeading) {
                Button("Done") { endSelection() }
            }
            ToolbarItem(placement: .bottomBar) {
                HStack {
                    let chosen = model.chapters.filter { selection.contains($0.id ?? -1) }
                    // Like the library: a haptic, then the selection ends, so the rows show what changed.
                    Button("Read", systemImage: "eye") {
                        Haptics.play(.toggle)
                        Task { await model.setRead(
                            chosen,
                            true,
                            app: app,
                            removeDownloads: preferences.removeAfterMarkedAsRead
                        ) }
                        endSelection()
                    }
                    Spacer()
                    Button("Unread", systemImage: "eye.slash") {
                        Haptics.play(.toggle)
                        Task { await model.setRead(chosen, false, app: app) }
                        endSelection()
                    }
                    Spacer()
                    Button("Bookmark", systemImage: "bookmark") {
                        Haptics.play(.toggle)
                        Task { await model.setBookmark(chosen, !chosen.allSatisfy(\.bookmark), app: app) }
                        endSelection()
                    }
                    Spacer()
                    Button("Download", systemImage: "arrow.down.circle") {
                        if let manga = model.manga {
                            Haptics.play(.toggle)
                            app.downloads.enqueue(chosen, manga: manga, app: app)
                            AccessibilityNotification.Announcement(
                                chosen.count == 1 ? "Downloading 1 chapter" : "Downloading \(chosen.count) chapters"
                            ).post()
                        }
                        endSelection()
                    }
                    .disabled(model.manga == nil)
                    Spacer()
                    Button("All", systemImage: "checklist") {
                        selection = Set(model.displayedChapters.compactMap(\.id))
                    }
                }
            }
        } else {
            TitleTopRight(layout: titleLayout.value, showShare: model.manga != nil) {
                Menu {
                    MangaShareItems(url: model.manga.flatMap(webURL(for:))) { showingShareCard = true }
                } label: {
                    Image(systemName: "square.and.arrow.up")
                }
                .accessibilityLabel("Share")
            } more: {
                Menu {
                    moreMenu
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
            }
        }
    }

    /// The bar actions this title can show: WebView needs a web page, Edit a library or local title.
    private func barAvailable(_ manga: MangaRecord?) -> Set<TitleAction> {
        var available = Set(TitleAction.available(for: .manga))
        guard let manga else { return available.subtracting([.webView, .edit]) }
        if webURL(for: manga) == nil {
            available.remove(.webView)
        }
        if !CustomCovers.canChange(manga) {
            available.remove(.edit)
        }
        return available
    }

    /// The ⋯ menu's version of the bar-only actions, for the ones the bar doesn't show.
    private var barActionEntries: [TitleAction: AnyView] {
        guard let manga = model.manga else { return [:] }
        var actions: [TitleAction: AnyView] = [:]
        if manga.favorite {
            actions[.library] = AnyView(Menu("In library", systemImage: "heart.fill") {
                Button("Remove from library", systemImage: "heart.slash", role: .destructive, action: removeFromLibrary)
                // With categories the menu has Edit categories of its own; without, the sheet creates the first.
                if model.categories.isEmpty {
                    Button("Edit categories", systemImage: "folder") { showingCategories = true }
                }
            })
        } else {
            actions[.library] = AnyView(Button("Add to library", systemImage: "heart", action: addToLibrary))
        }
        actions[.tracking] = AnyView(Button("Tracking", systemImage: "arrow.triangle.2.circlepath") {
            showingTracking = true
        })
        if let url = webURL(for: manga) {
            actions[.webView] = AnyView(Button("WebView", systemImage: "globe") { navigate(.webView(url)) })
        }
        actions[.share] = AnyView(Menu("Share", systemImage: "square.and.arrow.up") {
            MangaShareItems(url: webURL(for: manga)) { showingShareCard = true }
        })
        return actions
    }

    /// The ⋯ menu's entries in their default order; `TitleMenu` arranges and hides them as the layout says.
    private var menuEntries: [TitleMenuEntry] {
        var entries = [TitleMenuEntry("selectChapters") {
            Button("Select chapters", systemImage: "checkmark.circle") { startSelecting() }
        }]
        if model.manga?.favorite == true, !model.categories.isEmpty {
            entries.append(TitleMenuEntry("editCategories") {
                Button("Edit categories", systemImage: "folder") { showingCategories = true }
            })
        }
        // J2K offers "Edit" for library and local manga.
        if let manga = model.manga, CustomCovers.canChange(manga) {
            entries.append(TitleMenuEntry("edit") {
                Button("Edit", systemImage: "pencil") { startEditing() }
            })
        }
        entries.append(TitleMenuEntry("sourceSettings") { SourceSettingsMenuItem(sourceID: model.manga?.source) })
        if let manga = model.manga, manga.favorite {
            entries.append(TitleMenuEntry("migrate") {
                NavigationLink {
                    MigrationSearchView(manga: manga)
                } label: {
                    Label("Migrate", systemImage: "arrow.left.arrow.right")
                }
            })
        }
        if let manga = model.manga, let context = suggestionsContext(manga) {
            entries.append(TitleMenuEntry("suggestions") {
                SuggestionsMenuItem(context: context, row: .source) { navigate($0) }
            })
            entries.append(TitleMenuEntry("recommendations") {
                SuggestionsMenuItem(context: context, row: .recommended) { navigate($0) }
            })
        }
        entries.append(TitleMenuEntry("social") {
            Social.features?.mangaMenu(manga: model.manga, sourceName: model.sourceName) { socialSheet = $0 }
        })
        if app.account.isSignedIn, let manga = model.manga {
            entries.append(TitleMenuEntry("recommend") {
                Button("Recommend to a friend", systemImage: "paperplane") {
                    recommending = RecommendTarget(item: SharedTitle(manga: manga), kind: "manga")
                }
            })
        }
        entries.append(TitleMenuEntry("markAllRead") {
            Button("Mark all as read", systemImage: "eye") {
                Task { await model.setRead(
                    model.chapters,
                    true,
                    app: app,
                    removeDownloads: preferences.removeAfterMarkedAsRead
                ) }
            }
        })
        if let manga = model.manga {
            entries.append(TitleMenuEntry("download") {
                Menu("Download", systemImage: "arrow.down.circle") { downloadOptions(manga) }
            })
        }
        return entries
    }

    @ViewBuilder
    private func downloadOptions(_ manga: MangaRecord) -> some View {
        Button("Next chapter") {
            app.downloads.enqueue(Array(unread.prefix(1)), manga: manga, app: app)
        }
        Button("Next 5 chapters") {
            app.downloads.enqueue(Array(unread.prefix(5)), manga: manga, app: app)
        }
        Button("Unread") { app.downloads.enqueue(unread, manga: manga, app: app) }
        Button("All") { app.downloads.enqueue(model.chapters, manga: manga, app: app) }
    }

    private func startSelecting() {
        withAnimation(.snappy) { selecting = true }
    }

    private func startEditing() {
        Task { editing = await model.sourceManga(app: app) }
    }

    /// The bar's buttons beyond Library, Tracking, WebView and Share.
    private func extraButton(_ action: TitleAction, manga: MangaRecord) -> AnyView? {
        switch action {
        case .download:
            AnyView(Menu {
                downloadOptions(manga)
            } label: {
                ActionLabel(title: "Download", filled: false) { Image(systemName: "arrow.down.circle").font(.title3) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Download"))
        case .selectChapters:
            AnyView(Button(action: startSelecting) {
                ActionLabel(title: "Select", filled: false) { Image(systemName: "checkmark.circle").font(.title3) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Select chapters"))
        case .edit where CustomCovers.canChange(manga):
            AnyView(Button(action: startEditing) {
                ActionLabel(title: "Edit", filled: false) { Image(systemName: "pencil").font(.title3) }
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Edit"))
        default:
            nil
        }
    }

    /// The open series, for Customize page's preview.
    private var previewContent: TitlePreviewContent? {
        guard let manga = model.manga else { return nil }
        let status = MangaStatus(rawValue: manga.status) ?? .unknown
        var details: [(icon: String, text: String)] = []
        if let author = manga.author, !author.isEmpty {
            details.append(("person", author))
        }
        if let artist = manga.artist, !artist.isEmpty, artist != manga.author {
            details.append(("paintbrush", artist))
        }
        details.append((status.systemImage, status.title))
        details.append(("safari", model.sourceName))
        return TitlePreviewContent(
            title: manga.displayTitle,
            otherTitle: TitleAliases.shared.otherName(manga.title, kind: .manga),
            details: details,
            inLibrary: manga.favorite,
            cover: AnyView(CoverImage(url: manga.coverURL, referer: app.referer(sourceID: manga.source)))
        )
    }

    // MARK: Actions

    /// Unread chapters, oldest first, as J2K's download shortcuts take them.
    private var unread: [ChapterRecord] {
        model.chapters.filter { !$0.read }.sorted { $0.sourceOrder > $1.sourceOrder }
    }

    private func downloadIndicator(_ chapter: ChapterRecord) -> DownloadIndicator {
        switch app.downloads.status(of: chapter) {
        case let .downloading(done, total)?: .downloading(Double(done) / Double(max(total, 1)))
        case .queued?: .queued
        case .failed?: .failed
        case nil: app.downloads.downloaded.contains(chapter.id ?? -1) ? .downloaded : .none
        }
    }

    private func toggleDownload(_ chapter: ChapterRecord) {
        guard let manga = model.manga else { return }
        switch downloadIndicator(chapter) {
        case .downloaded:
            app.downloads.delete([chapter], manga: manga, sourceName: model.sourceName)
        case .queued, .downloading:
            if let item = app.downloads.queue.first(where: { $0.id == chapter.id }) {
                app.downloads.cancel(item)
            }
        case .none, .failed:
            app.downloads.enqueue([chapter], manga: manga, app: app)
        }
    }

    private func tap(_ chapter: ChapterRecord) {
        guard let id = chapter.id else { return }
        if selecting {
            if selection.contains(id) {
                selection.remove(id)
            } else {
                selection.insert(id)
            }
        } else {
            navigate(.reader(mangaID: mangaID, chapterID: id))
        }
    }

    /// J2K's `favoriteManga` tap: add, picking categories if any; warns about a same-title entry.
    private func addToLibrary() {
        guard let manga = model.manga, !manga.favorite else { return }
        removedFrom = nil
        Task {
            await duplicates.run(manga, app: app, preferences: preferences) {
                if model.categories.isEmpty {
                    Task { await model.setFavorite(true, categories: [], app: app) }
                } else {
                    showingCategories = true
                }
            }
        }
    }

    private func reloadTracks() {
        Task { await model.loadTracks(app: app) }
    }

    /// "Remove from library" from the favourite button's menu, with an undo snackbar.
    private func removeFromLibrary() {
        let previous = model.mangaCategories
        Task {
            await model.setFavorite(false, categories: [], app: app)
            removedFrom = previous
        }
    }

    private func webURL(for manga: MangaRecord) -> URL? {
        guard let source = app.source(id: manga.source) else { return nil }
        if manga.url.hasPrefix("http") {
            return URL(string: manga.url)
        }
        // A shim source reports the title's own page; else the site plus the url, and nothing when no site is known.
        if let link = source.webURL(forMangaURL: manga.url) {
            return URL(string: link)
        }
        return ReaderModel.webURL(chapterURL: manga.url, baseURL: source.baseURL)
    }
}

// MARK: Chapter list

extension MangaDetailsView {
    /// The chapter list as one card, its header carrying the count and the sort and filter buttons.
    private func chapterSection(card: Color, proxy: ScrollViewProxy?) -> some View {
        let chapters = model.displayedChapters
        let accent = palette.readableAccent(on: card)
        let upNext = selecting ? nil : ChapterList.nextToRead(model.chapters)?.id
        return Section {
            if twoColumns {
                // The iPad shows chapters as two columns of cards, with a quick row above them.
                chapterQuickRow(chapters, proxy: proxy)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 2, leading: 12, bottom: 6, trailing: 12))
                ForEach(chapterPairs(chapters)) { pair in
                    HStack(spacing: 10) {
                        ForEach(pair.chapters) { chapter in
                            chapterCard(chapter, card: card, accent: accent, upNext: chapter.id == upNext)
                        }
                        if pair.chapters.count == 1 {
                            Color.clear.frame(maxWidth: .infinity)
                        }
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .listRowInsets(EdgeInsets(top: 4, leading: 12, bottom: 4, trailing: 12))
                }
            } else {
                ForEach(chapters) { chapter in
                    chapterRow(chapter, card: card, accent: accent, upNext: chapter.id == upNext)
                }
            }
            if chapters.isEmpty, !model.refreshing {
                emptyChapters
                    .listRowBackground(card)
            }
        } header: {
            ChapterSectionHeader(
                total: model.chapters.count,
                shown: chapters.count,
                unread: model.chapters.count(where: { !$0.read }),
                downloaded: model.chapters.count(where: { app.downloads.downloaded.contains($0.id ?? -1) }),
                refreshing: model.refreshing,
                flags: model.flags,
                hiddenScanlators: model.hiddenScanlatorCount,
                card: card,
                setFlags: { flags in Task { await model.setFlags(flags, app: app) } },
                showOptions: { showingChapterOptions = true }
            )
        }
    }

    /// A chapter row's card: tinted while selected, accent bar on the chapter Read opens.
    private func rowBackground(card: Color, selected: Bool, upNext: Bool) -> some View {
        card
            .overlay(selected ? palette.primary.opacity(0.14) : Color.clear)
            .overlay(alignment: .leading) {
                if upNext {
                    Capsule()
                        .fill(palette.primary)
                        .frame(width: 3)
                        .padding(.vertical, 10)
                        .padding(.leading, 5)
                }
            }
    }

    @ViewBuilder
    private var emptyChapters: some View {
        let filtered = model.flags.unreadFilter != .all || model.flags.bookmarkedFilter != .all
        VStack(spacing: 8) {
            Image(systemName: filtered ? "line.3.horizontal.decrease.circle" : "book.closed")
                .font(.title2)
                .foregroundStyle(Color.secondary)
            Text(filtered && !model.chapters.isEmpty ? "No chapters match the filters" : "No chapters")
                .font(.subheadline.weight(.semibold))
            if filtered, !model.chapters.isEmpty {
                Button("Clear filters") {
                    var flags = model.flags
                    flags.unreadFilter = .all
                    flags.bookmarkedFilter = .all
                    Task { await model.setFlags(flags, app: app) }
                }
                .font(.subheadline)
                .buttonStyle(.borderless)
            } else {
                Text("Pull down to check the source again.").font(.footnote).foregroundStyle(Color.secondary)
            }
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, 16)
    }

    private func errorBanner(_ error: String, manga: MangaRecord) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
            VStack(alignment: .leading, spacing: 6) {
                Text(error).font(.footnote).foregroundStyle(Color.primary)
                if let url = webURL(for: manga) {
                    Button("Open in WebView") { navigate(.webView(url)) }
                        .font(.footnote.weight(.semibold))
                        .buttonStyle(.borderless)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color.red.opacity(0.1), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder
    private var readButton: some View {
        if !selecting, !twoColumns, let next = ChapterList.nextToRead(model.chapters), let id = next.id {
            ReadButton(
                started: ChapterList.hasStarted(model.chapters),
                chapterTitle: ChapterList.title(next, flags: model.flags),
                progress: ChapterRow.progress(next)
            ) {
                navigate(.reader(mangaID: mangaID, chapterID: id))
            }
            .padding(.horizontal, 24)
            .padding(.bottom, 12)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }

    private func endSelection() {
        withAnimation(.snappy) {
            selecting = false
            selection = []
        }
    }

    private func chapterRow(_ chapter: ChapterRecord, card: Color, accent: Color, upNext: Bool) -> some View {
        let selected = selection.contains(chapter.id ?? -1)
        return ChapterRow(
            chapter: chapter,
            title: ChapterList.title(chapter, flags: model.flags),
            selecting: selecting,
            selected: selected,
            download: downloadIndicator(chapter),
            accent: accent,
            downloadTapped: { toggleDownload(chapter) }
        )
        .contentShape(Rectangle())
        .onTapGesture { tap(chapter) }
        .accessibilityAction { tap(chapter) }
        .accessibilityHint(selecting ? "" : "Opens the chapter")
        .accessibilityActions { chapterActions(chapter) }
        .swipeActions(edge: .leading, allowsFullSwipe: true) {
            Button(
                chapter.read ? "Unread" : "Read",
                systemImage: chapter.read ? "eye.slash.fill" : "eye.fill"
            ) {
                setRead(chapter)
            }
            .tint(.blue)
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            Button(
                chapter.bookmark ? "Unbookmark" : "Bookmark",
                systemImage: chapter.bookmark ? "bookmark.slash.fill" : "bookmark.fill"
            ) {
                setBookmark(chapter)
            }
            .tint(.orange)
        }
        .contextMenu { chapterMenu(chapter) }
        .listRowBackground(rowBackground(card: card, selected: selected, upNext: upNext))
        .listRowSeparatorTint(palette.onSurface.opacity(0.12))
    }

    /// One chapter as a card in the iPad's two-column grid; the swipe actions move to the context menu.
    private func chapterCard(_ chapter: ChapterRecord, card: Color, accent: Color, upNext: Bool) -> some View {
        let selected = selection.contains(chapter.id ?? -1)
        return ChapterRow(
            chapter: chapter,
            title: ChapterList.title(chapter, flags: model.flags),
            selecting: selecting,
            selected: selected,
            download: downloadIndicator(chapter),
            accent: accent,
            downloadTapped: { toggleDownload(chapter) }
        )
        .padding(.horizontal, 8)
        .frame(maxWidth: .infinity)
        .background(rowBackground(card: card, selected: selected, upNext: upNext))
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .onTapGesture { tap(chapter) }
        .accessibilityAction { tap(chapter) }
        .accessibilityHint(selecting ? "" : "Opens the chapter")
        .accessibilityActions { chapterActions(chapter) }
        .contextMenu { chapterMenu(chapter) }
    }

    private func setRead(_ chapter: ChapterRecord) {
        Haptics.play(.toggle)
        Task { await model.setRead([chapter], !chapter.read, app: app) }
    }

    private func setBookmark(_ chapter: ChapterRecord) {
        Haptics.play(.toggle)
        Task { await model.setBookmark([chapter], !chapter.bookmark, app: app) }
    }

    /// The menu's main actions as VoiceOver actions, so they don't hide behind a long press.
    @ViewBuilder
    private func chapterActions(_ chapter: ChapterRecord) -> some View {
        Button(chapter.read ? "Mark as unread" : "Mark as read") { setRead(chapter) }
        Button(chapter.bookmark ? "Remove bookmark" : "Bookmark") { setBookmark(chapter) }
        Button(downloadIndicator(chapter).actionTitle) { toggleDownload(chapter) }
        Button("Mark previous as read") {
            Task { await model.markPreviousRead(chapter, app: app) }
        }
    }

    @ViewBuilder
    private func chapterMenu(_ chapter: ChapterRecord) -> some View {
        Button(chapter.read ? "Mark as unread" : "Mark as read", systemImage: chapter.read ? "eye.slash" : "eye") {
            setRead(chapter)
        }
        Button(
            chapter.bookmark ? "Remove bookmark" : "Bookmark",
            systemImage: chapter.bookmark ? "bookmark.slash" : "bookmark"
        ) {
            setBookmark(chapter)
        }
        Button("Mark previous as read", systemImage: "arrow.down.to.line") {
            Task { await model.markPreviousRead(chapter, app: app) }
        }
        Button(
            downloadIndicator(chapter) == .downloaded ? "Delete download" : "Download",
            systemImage: downloadIndicator(chapter) == .downloaded ? "trash" : "arrow.down.circle"
        ) {
            toggleDownload(chapter)
        }
        if !selecting, let id = chapter.id {
            Divider()
            Button("Select", systemImage: "checkmark.circle") {
                withAnimation(.snappy) {
                    selecting = true
                    selection = [id]
                }
            }
        }
    }
}

// MARK: iPad chapter tools

/// Two chapters of the iPad's grid, keyed by the first one so the list can scroll to it.
struct ChapterPair: Identifiable {
    let id: Int64
    let chapters: [ChapterRecord]
}

extension MangaDetailsView {
    func chapterPairs(_ chapters: [ChapterRecord]) -> [ChapterPair] {
        stride(from: 0, to: chapters.count, by: 2).map { start in
            let pair = Array(chapters[start ..< min(start + 2, chapters.count)])
            return ChapterPair(id: pair.first?.id ?? Int64(start), chapters: pair)
        }
    }

    /// Jump to Ch. N (the chapter Continue opens), Newest or Oldest first, and the Unread filter.
    func chapterQuickRow(_ chapters: [ChapterRecord], proxy: ScrollViewProxy?) -> some View {
        let next = ChapterList.nextToRead(model.chapters)
        let target = next.flatMap { next in chapters.firstIndex { $0.id == next.id } }
        let flags = model.flags
        return ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if let next, let target {
                    quickChip("Jump to \(chapterShort(next))", systemImage: "arrow.down.to.line", on: false) {
                        let pairs = chapterPairs(chapters)
                        proxy?.scrollTo(pairs[target / 2].id, anchor: .top)
                    }
                }
                quickChip(
                    flags.sortDescending ? "Newest first" : "Oldest first",
                    systemImage: flags.sortDescending ? "arrow.down" : "arrow.up",
                    on: false
                ) {
                    var flags = flags
                    flags.sortDescending.toggle()
                    Task { await model.setFlags(flags, app: app) }
                }
                quickChip("Unread", systemImage: "circle.dashed", on: flags.unreadFilter == .only) {
                    var flags = flags
                    flags.unreadFilter = flags.unreadFilter == .only ? .all : .only
                    Task { await model.setFlags(flags, app: app) }
                }
            }
            .padding(.horizontal, 4)
        }
    }

    private func quickChip(_ title: String, systemImage: String, on: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: on ? "checkmark" : systemImage)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(on ? palette.onPrimary : Color.primary)
                .padding(.horizontal, 14)
                .frame(height: 38)
                .background(
                    on ? AnyShapeStyle(palette.primary) : AnyShapeStyle(palette.onSurface.opacity(0.1)),
                    in: Capsule()
                )
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// A vertical scrubber on the right edge for long chapter lists: drag to jump, a bubble names the chapter.
struct ChapterScrubber: View {
    let titles: [String]
    let pairIDs: [Int64]
    let jump: (Int64) -> Void

    @Environment(\.palette) private var palette
    @State private var fraction: CGFloat?

    var body: some View {
        GeometryReader { geometry in
            let height = geometry.size.height * 0.6
            ZStack(alignment: .topTrailing) {
                Capsule()
                    .fill(.primary.opacity(fraction == nil ? 0.3 : 0.45))
                    .frame(width: fraction == nil ? 4 : 8, height: height)
                    .frame(width: 28, height: height, alignment: .trailing)
                    .contentShape(Rectangle())
                    .gesture(DragGesture(minimumDistance: 0, coordinateSpace: .local).onChanged { value in
                        let next = min(max(value.location.y / height, 0), 1)
                        let index = Int((next * CGFloat(titles.count - 1)).rounded())
                        if fraction == nil || index != Int((fraction ?? 0) * CGFloat(titles.count - 1)) {
                            Haptics.play(.selection)
                        }
                        fraction = next
                        if pairIDs.indices.contains(index / 2) {
                            jump(pairIDs[index / 2])
                        }
                    }.onEnded { _ in fraction = nil })
                    .accessibilityHidden(true)
                if let fraction {
                    let index = Int((fraction * CGFloat(titles.count - 1)).rounded())
                    Text(titles[index])
                        .font(.subheadline.weight(.bold))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        .background(palette.primary, in: Capsule())
                        .foregroundStyle(palette.onPrimary)
                        .offset(x: -34, y: fraction * height - 14)
                        .allowsHitTesting(false)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
            .padding(.top, geometry.size.height * 0.2)
            .padding(.trailing, 2)
        }
    }
}
