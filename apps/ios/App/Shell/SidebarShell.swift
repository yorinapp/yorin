import MangaData
import SwiftUI
import UIKit

/// The iPad shell in a regular width window: a sidebar with the mode switch, the pages and the
/// library's categories (with their counts), and the chosen page in the detail column with its
/// own navigation stack. Where the window is too narrow for the sidebar (portrait) it folds into
/// an icon rail; the sidebar toggle brings the full sidebar back over the page. The tabs' stacks
/// are shared with the tab bar, so resizing a window between compact and regular keeps where
/// each tab was.
struct SidebarShell: View {
    @Binding var selection: RootView.Tab
    @Binding var paths: [RootView.Tab: NavigationPath]

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.palette) private var palette
    @State private var item: SidebarItem? = .tab(.library)
    @State private var otherPaths: [SidebarItem: NavigationPath] = [:]
    @State private var categories = SidebarCategories()
    @State private var columns = NavigationSplitViewVisibility.automatic
    @State private var chrome = ShellChrome()
    @State private var width: CGFloat = 0
    /// The rail follows the split view's own collapse: it fades in only once the sidebar has left
    /// (so the two never overlap) and goes before the sidebar comes back.
    @State private var railShown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Window width from which the sidebar stays beside the page; narrower, the icon rail does.
    static let sidebarWidth: CGFloat = 1100

    var body: some View {
        let shown = item ?? .tab(selection)
        HStack(spacing: 0) {
            if railShown {
                SidebarRail(item: $item, items: sidebarItems)
                    .transition(.opacity)
            }
            splitView(shown)
        }
        .onChange(of: shown) { old, new in
            if !chrome.readerOpen {
                columns = layout(width: width)
            }
            keepRecentsPage(from: old, to: new)
        }
        .environment(chrome)
        .task(id: columns == .detailOnly && !chrome.readerOpen) {
            let want = columns == .detailOnly && !chrome.readerOpen
            if want == railShown { return }
            if !want {
                railShown = false
                return
            }
            if !reduceMotion { try? await Task.sleep(for: .milliseconds(380)) }
            if Task.isCancelled { return }
            withAnimation(reduceMotion ? nil : .easeOut(duration: 0.18)) { railShown = true }
        }
        // On the split view itself: pages pushed in its detail column do not see environment
        // values set on the column's stack.
        .environment(\.navigate, NavigateAction { route in
            path(for: item ?? .tab(selection)).wrappedValue.append(route)
        })
        .background { keyCommands }
        .onAppear {
            item = .tab(selection)
            #if DEBUG
                Self.debugOrientation()
            #endif
        }
        .onChange(of: selection) { _, tab in
            // A keyboard shortcut or the starting screen picked a tab.
            if item?.tab != tab, !(item == .updates && tab == .recents) {
                item = .tab(tab)
            }
        }
        .onChange(of: item) { _, item in
            if let tab = item?.tab {
                selection = tab
            }
        }
        // A mode's categories are its own: leaving the mode leaves its category.
        .onChange(of: MediaModeStore.shared.mode) {
            if case .category = item {
                item = .tab(.library)
            }
        }
        // The reader takes the whole window, as on the phone.
        .onChange(of: chrome.readerOpen) { _, open in
            withAnimation { columns = open ? .detailOnly : layout(width: width) }
        }
        // The sidebar stays beside the page when there is room (a landscape or large window);
        // otherwise it folds into the rail and slides over on demand.
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { newWidth in
            width = newWidth
            if !chrome.readerOpen {
                columns = layout(width: newWidth)
            }
        }
        .task(id: MediaModeStore.shared.mode) { await categories.observe(app: app) }
        .task(id: "\(MediaModeStore.shared.mode.rawValue)-\(MediaModeStore.shared.libraryVersion)") {
            await categories.reloadMedia(app: app)
        }
    }

    private func splitView(_ shown: SidebarItem) -> some View {
        NavigationSplitView(columnVisibility: $columns) {
            sidebar
        } detail: {
            NavigationStack(path: path(for: shown)) {
                root(shown).appRoutes()
            }
            .id(shown)
            // No sidebar toggle (a floating glass circle in portrait) while the player or the
            // reader covers the window.
            .toolbar(chrome.readerOpen ? .hidden : .automatic, for: .navigationBar)
        }
        .navigationSplitViewStyle(.balanced)
    }

    #if DEBUG
        /// `-uitest-landscape`: turns the window to landscape, for iPad screenshots.
        private static func debugOrientation() {
            guard ProcessInfo.processInfo.arguments.contains("-uitest-landscape"),
                  let scene = UIApplication.shared.connectedScenes.first as? UIWindowScene else { return }
            Task {
                try? await Task.sleep(for: .seconds(3))
                scene.requestGeometryUpdate(.iOS(interfaceOrientations: .landscape)) { print("rotate failed", $0) }
            }
        }
    #endif

    private var sidebarItems: [SidebarItem] {
        SidebarItem.all(showSearch: preferences.showSearchTab)
    }

    private var sidebar: some View {
        List(selection: $item) {
            if MediaModeStore.shared.chipEnabled {
                Section {
                    MediaModeSegment()
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 4, leading: 4, bottom: 4, trailing: 4))
                } header: {
                    Text("Mode")
                }
            }
            Section("Go to") {
                ForEach(sidebarItems) { entry in
                    Label(entry.title, systemImage: entry.systemImage(mode: MediaModeStore.shared.mode))
                        .badge(badge(for: entry))
                        .tag(entry)
                        .listItemTint(.secondary)
                        .accessibilityIdentifier("sidebar.\(entry.title)")
                }
            }
            if !categories.rows.isEmpty {
                Section(MediaModeStore.shared.mode.isNovels ? "Categories" : "Library categories") {
                    ForEach(categories.rows) { row in
                        Label(row.name, systemImage: "folder")
                            .badge(row.count)
                            .tag(SidebarItem.category(row.id))
                            .listItemTint(.secondary)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle(Bundle.main.appDisplayName)
        .navigationSplitViewColumnWidth(min: 240, ideal: 280, max: 320)
    }

    private func badge(for entry: SidebarItem) -> Int {
        switch entry {
        case .tab(.browse): app.health.problemCount
        case .downloads: app.downloads.queue.count
        case .tab(.settings): app.account.badgeCount
        default: 0
        }
    }

    @ViewBuilder
    private func root(_ item: SidebarItem) -> some View {
        let mode = MediaModeStore.shared.mode
        switch item {
        case let .tab(tab): TabContent(tab: tab)
        case .updates:
            if mode.isMedia {
                MediaRecentsView(mode: mode, page: .updates).navigationTitle("Updates")
            } else {
                RecentsView().navigationTitle("Updates")
            }
        case let .category(id):
            if mode.isMedia {
                MediaLibraryView(mode: mode, categoryID: id)
            } else {
                LibraryView(categoryID: id)
                    .navigationTitle(categories.rows.first { $0.id == id }?.name ?? RootView.Tab.library.title)
            }
        case .downloads: DownloadsView()
        }
    }

    /// Updates is Recents' Updates page; the two share what the page remembers, so going back
    /// to Recents leaves it on History again.
    private func keepRecentsPage(from old: SidebarItem?, to new: SidebarItem?) {
        let key = "recents_view_type"
        if new == .updates {
            UserDefaults.standard.set(RecentsViewType.updates.rawValue, forKey: key)
        } else if new == .tab(.recents), old == .updates,
                  UserDefaults.standard.integer(forKey: key) == RecentsViewType.updates.rawValue {
            UserDefaults.standard.set(RecentsViewType.grouped.rawValue, forKey: key)
        }
    }

    private func layout(width: CGFloat) -> NavigationSplitViewVisibility {
        #if DEBUG
            // `-uitest-sidebar`: the sidebar in any width, for screenshots where the simulator cannot rotate.
            if ProcessInfo.processInfo.arguments.contains("-uitest-sidebar") {
                return .all
            }
        #endif
        return width >= Self.sidebarWidth ? .all : .detailOnly
    }

    private func path(for item: SidebarItem) -> Binding<NavigationPath> {
        if let tab = item.tab {
            return Binding { paths[tab] ?? NavigationPath() } set: { paths[tab] = $0 }
        }
        return Binding { otherPaths[item] ?? NavigationPath() } set: { otherPaths[item] = $0 }
    }

    /// ⌘1…⌘7 pick the sidebar's rows in order, ⌘F opens Search.
    private var keyCommands: some View {
        ZStack {
            ForEach(Array(sidebarItems.enumerated()), id: \.element) { index, entry in
                Button(entry.title) { item = entry }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
            }
        }
        .opacity(0)
        .frame(width: 0, height: 0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A row of the iPad sidebar.
enum SidebarItem: Hashable, Identifiable {
    case tab(RootView.Tab)
    /// Recents' Updates page.
    case updates
    /// The library showing one category.
    case category(Int64)
    case downloads

    var id: Self {
        self
    }

    var tab: RootView.Tab? {
        if case let .tab(tab) = self {
            return tab
        }
        return nil
    }

    /// The pages in the order of the sidebar (and ⌘1…⌘7).
    static func all(showSearch: Bool) -> [SidebarItem] {
        [.tab(.library), .tab(.recents), .updates, .tab(.browse)]
            + (showSearch ? [.tab(.search)] : [])
            + [.downloads, .tab(.settings)]
    }

    var title: String {
        switch self {
        case let .tab(tab): tab.title
        case .updates: "Updates"
        case .category: "Category"
        case .downloads: "Downloads"
        }
    }

    func systemImage(mode: MediaMode) -> String {
        switch self {
        case let .tab(tab): tab.systemImage(mode: mode)
        case .updates: "bell.fill"
        case .category: "folder"
        case .downloads: "arrow.down.circle.fill"
        }
    }
}

/// The sidebar folded into a column of icons, for a window too narrow for the sidebar: the pages
/// and a menu with the modes. The sidebar toggle in the page's bar opens the full sidebar over it.
private struct SidebarRail: View {
    @Binding var item: SidebarItem?
    let items: [SidebarItem]

    @Environment(\.palette) private var palette
    private var store = MediaModeStore.shared

    init(item: Binding<SidebarItem?>, items: [SidebarItem]) {
        _item = item
        self.items = items
    }

    var body: some View {
        VStack(spacing: 10) {
            if store.chipEnabled {
                Menu {
                    ForEach(store.visibleModes) { mode in
                        Button(mode.title, systemImage: mode.systemImage) { MediaModeSwitch.select(mode) }
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: store.mode.systemImage)
                            .font(.system(size: 17, weight: .semibold))
                        Text(store.mode == .moviesTV ? "TV" : store.mode.title)
                            .font(.system(size: 10, weight: .semibold))
                            .lineLimit(1)
                            .minimumScaleFactor(0.7)
                    }
                    .foregroundStyle(.primary)
                    .frame(width: 56, height: 54)
                    .background(.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 14))
                    .overlay(RoundedRectangle(cornerRadius: 14).strokeBorder(.primary.opacity(0.25), lineWidth: 1))
                }
                .accessibilityLabel("Mode: \(store.mode.title)")
                .accessibilityHint("Switch mode")
                Divider().padding(.vertical, 2)
            }
            ForEach(items) { entry in
                let selected = item == entry
                Button {
                    item = entry
                } label: {
                    Image(systemName: entry.systemImage(mode: store.mode))
                        .font(.system(size: 19))
                        .foregroundStyle(selected ? palette.onPrimary : Color.secondary)
                        .frame(width: 48, height: 48)
                        .background(selected ? palette.primary : .clear, in: RoundedRectangle(cornerRadius: 12))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(entry.title)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
            Spacer(minLength: 0)
        }
        .padding(.top, 12)
        .padding(.horizontal, 10)
        .frame(width: 76)
        .frame(maxHeight: .infinity)
        .background(palette.surface.ignoresSafeArea())
        .overlay(alignment: .trailing) {
            Rectangle().fill(.primary.opacity(0.1)).frame(width: 0.5).ignoresSafeArea()
        }
    }
}

/// The sidebar's "Library categories" with their counts, for the mode on: manga's categories from the library,
/// Anime's and Movies & TV's from their own.
@MainActor
@Observable
final class SidebarCategories {
    struct Row: Identifiable, Hashable {
        let id: Int64
        let name: String
        let count: Int
    }

    private(set) var rows: [Row] = []
    private var library: [LibraryManga] = []
    private var categories: [CategoryRecord] = []

    /// Manga: follows the library and the categories as they change. Returns at once for the other modes.
    func observe(app: AppModel) async {
        let mode = MediaModeStore.shared.mode
        guard !mode.isMedia, !mode.isNovels else { return }
        async let libraryDone: Void = watchLibrary(app)
        async let categoriesDone: Void = watchCategories(app)
        _ = await (libraryDone, categoriesDone)
    }

    private func watchLibrary(_ app: AppModel) async {
        for await value in app.database.observeLibrary().replacingErrors() {
            library = value
            update()
        }
    }

    private func watchCategories(_ app: AppModel) async {
        for await value in app.database.observeCategories().replacingErrors() {
            categories = value
            update()
        }
    }

    private func update() {
        rows = categories.compactMap { category in
            guard let id = category.id, id != CategoryRecord.defaultID else { return nil }
            return Row(id: id, name: category.name, count: library.count { $0.categoryIDs.contains(id) })
        }
    }

    /// Anime and Movies & TV: the status categories and what is in them.
    func reloadMedia(app: AppModel) async {
        let mode = MediaModeStore.shared.mode
        guard mode.isMedia else {
            if mode.isNovels {
                rows = []
            }
            return
        }
        do {
            let categories = try await app.database.mediaCategories()
            let items = try await app.database.mediaLibrary(kinds: mode.kinds).map(MediaLibraryItem.init)
            rows = MediaLibraryGrouping.tabs(categories: categories, items: items).map {
                Row(id: $0.id, name: $0.name, count: $0.items.count)
            }
        } catch {
            rows = []
        }
    }
}

/// What the shell needs to know about the page shown: the iPad sidebar steps aside while the
/// reader is open.
@MainActor
@Observable
final class ShellChrome {
    var readerOpen = false
}

private struct ReaderChrome: ViewModifier {
    @Environment(ShellChrome.self) private var chrome: ShellChrome?

    func body(content: Content) -> some View {
        content
            .onAppear { chrome?.readerOpen = true }
            .onDisappear { chrome?.readerOpen = false }
    }
}

extension View {
    /// Marks the reader, so the iPad shell hides its sidebar while it is open.
    func readerChrome() -> some View {
        modifier(ReaderChrome())
    }
}

extension Bundle {
    /// The app's name on the home screen (Yorin, or Yorin Friends on the friends branch).
    var appDisplayName: String {
        object(forInfoDictionaryKey: "CFBundleDisplayName") as? String
            ?? object(forInfoDictionaryKey: "CFBundleName") as? String ?? "Yorin"
    }
}

/// Hardware keyboard shortcuts for the whole app, listed when ⌘ is held on iPad: ⌘1… for the
/// tabs, ⌘F for search and ⌘R to update the library.
private struct ShellKeyCommands: ViewModifier {
    @Binding var selection: RootView.Tab

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.horizontalSizeClass) private var sizeClass

    func body(content: Content) -> some View {
        content.background {
            ZStack {
                // The iPad sidebar numbers its own rows (⌘1…⌘7).
                if !AdaptiveLayout.isPadRegular(sizeClass) {
                    ForEach(Array(preferences.visibleTabs.enumerated()), id: \.element) { index, tab in
                        Button(tab.title) { selection = tab }
                            .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                    }
                }
                Button("Search") { selection = preferences.showSearchTab ? .search : .browse }
                    .keyboardShortcut("f", modifiers: .command)
                Button("Update library") {
                    Task {
                        await LibraryUpdater.requestNotificationPermission()
                        app.updater.start(app: app, preferences: preferences)
                    }
                }
                .keyboardShortcut("r", modifiers: .command)
                if MediaModeStore.shared.chipEnabled {
                    ForEach(MediaModeStore.shared.visibleModes) { mode in
                        Button(mode.title) { MediaModeSwitch.select(mode) }
                            .keyboardShortcut(mode.shortcut, modifiers: [.control, .command])
                    }
                }
            }
            .opacity(0)
            .frame(width: 0, height: 0)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
        }
    }
}

extension View {
    func shellKeyCommands(selection: Binding<RootView.Tab>) -> some View {
        modifier(ShellKeyCommands(selection: selection))
    }
}
