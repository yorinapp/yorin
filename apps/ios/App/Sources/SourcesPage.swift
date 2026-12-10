// swiftlint:disable file_length type_body_length function_body_length line_length cyclomatic_complexity
import MangaCore
import SwiftUI

/// Sources: one page for everything. Kind chips, a box that takes a search or any link, "From your account", the
/// updates banner, Installed, Get more, and Where they come from. Replaces the Extensions page, Manage sources,
/// the media Sources hub and the novel sources screen; their routes open this page, filtered to their kind.
struct SourcesPage: View {
    private struct AddRequest: Identifiable {
        let id = UUID()
        let link: String
    }

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.palette) private var palette
    @Environment(\.navigate) private var navigate
    @Environment(\.dismiss) private var dismiss
    @Environment(\.sourcesAccountSetup) private var accountSetup
    @State private var model = SourcesPageModel()
    @State private var tab: ExtensionsTab
    @State private var query: String
    @State private var addRequest: AddRequest?
    @State private var sheetItem: SourceListItem?
    @State private var showAllInstalled = false
    @State private var selecting = false
    @State private var selection: Set<String> = []
    @State private var confirmingRemoval = false
    @State private var choosingLanguages = false
    @State private var pendingUnverified: AvailableItem?
    @State private var removingRepo: SourceRepoItem?
    #if DEBUG
        @State private var debugBigRepo = false
    #endif
    @FocusState private var fieldFocused: Bool
    private var queue = SourceInstallQueue.shared
    /// In a sheet (onboarding) it has Done; pushed, Back.
    private let showsDone: Bool

    init(tab: ExtensionsTab = .all, query: String = "", showsDone: Bool = false) {
        _tab = State(initialValue: tab)
        _query = State(initialValue: query)
        self.showsDone = showsDone
    }

    // MARK: Data

    private func matches(_ name: String) -> Bool {
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty || name.localizedCaseInsensitiveContains(text)
    }

    private func inTab(_ tabs: Set<ExtensionsTab>) -> Bool {
        tab == .all || tabs.contains(tab)
    }

    private var languages: [String] {
        SourceSections.sortedLanguages(preferences.enabledLanguages)
    }

    /// What Get more offers: not installed, runnable, in this kind, matching the search; your languages first.
    private func getMoreItems() -> [AvailableItem] {
        model.available.filter { !$0.installed && $0.runnable && inTab($0.tabs) && matches($0.name) }
    }

    private func count(_ tab: ExtensionsTab, in items: [SourceListItem]) -> Int {
        tab == .all ? items.count : items.count { $0.tabs.contains(tab) }
    }

    // MARK: Body

    var body: some View {
        let items = model.installedItems(app: app)
        let nothingYet = model.loadedOnce && items.isEmpty && model.repos.isEmpty && queue.activeCount == 0
        Group {
            if nothingYet, query.isEmpty {
                SourcesEmptyView(paste: pasteLink) { addRequest = AddRequest(link: $0) }
            } else {
                content(items)
            }
        }
        .themedBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { toolbar(items) }
        .sheet(item: $addRequest) { request in
            SourcesAddSheet(initialLink: request.link) { Task { await model.load(app: app, preferences: preferences) } }
        }
        .sheet(item: $sheetItem) { item in
            SourceSheet(
                item: item,
                update: model.updates.first { $0.id == item.id },
                libraryTitles: item.sourceIDs.reduce(0) { $0 + (model.libraryCounts[$1] ?? 0) }
            ) {
                Task { await model.remove(item, app: app, preferences: preferences) }
            }
        }
        .sheet(isPresented: $choosingLanguages) { SourcesLanguagesSheet(available: model.available) }
        .task { await model.load(app: app, preferences: preferences) }
        #if DEBUG
            .task { await debugScene() }
            .navigationDestination(isPresented: $debugBigRepo) {
                SourcesRepoPage(
                    title: "Example Novel Plugins",
                    subtitle: "412 sources · signed · 9 installed",
                    items: SourcesDebugSample.bigItems,
                    state: SourcesDebugSample.bigState
                ) { _ in }
            }
        #endif
            .onChange(of: queue.finished) { Task { await model.reloadInstalled(app: app, preferences: preferences) } }
            .alert(
                "Install an unverified source?",
                isPresented: Binding { pendingUnverified != nil } set: {
                    if !$0 {
                        pendingUnverified = nil
                    }
                }
            ) {
                Button("Install") {
                    if let item = pendingUnverified {
                        queue.enqueue([item], app: app)
                    }
                    pendingUnverified = nil
                }
                Button("Cancel", role: .cancel) { pendingUnverified = nil }
            } message: {
                Text(
                    "This source comes from a repo \(Brand.name) doesn't check. Its script runs in its own sandbox, but only install sources you trust."
                )
            }
            .confirmationDialog(
                "Remove \(selection.count) item\(selection.count == 1 ? "" : "s")?",
                isPresented: $confirmingRemoval,
                titleVisibility: .visible
            ) {
                Button("Remove", role: .destructive) {
                    let chosen = items.filter { selection.contains($0.id) }
                    selection = []
                    selecting = false
                    Task {
                        for item in chosen {
                            await model.remove(item, app: app, preferences: preferences)
                        }
                    }
                }
            } message: {
                Text("Library titles from these sources stay in your library and can be migrated.")
            }
            .confirmationDialog(
                "Remove \(removingRepo?.name ?? "this repo")?",
                isPresented: Binding { removingRepo != nil } set: {
                    if !$0 {
                        removingRepo = nil
                    }
                },
                titleVisibility: .visible,
                presenting: removingRepo
            ) { repo in
                if repo.installed > 0 {
                    Button(
                        "Remove and its \(repo.installed) installed source\(repo.installed == 1 ? "" : "s")",
                        role: .destructive
                    ) {
                        Task {
                            await model.removeRepository(repo, withSources: true, app: app, preferences: preferences)
                        }
                    }
                }
                Button(repo.installed > 0 ? "Remove, keep the sources" : "Remove repo", role: .destructive) {
                    Task { await model.removeRepository(repo, withSources: false, app: app, preferences: preferences) }
                }
            } message: { _ in
                Text("Library titles from these sources stay in your library.")
            }
    }

    #if DEBUG
        /// `-uitest-sources <scene>`: opens the sheet or page a screenshot needs.
        private func debugScene() async {
            guard SourcesDebugSample.enabled else { return }
            if let sampleTab = SourcesDebugSample.tab {
                tab = sampleTab
            }
            try? await Task.sleep(for: .milliseconds(700))
            switch SourcesDebugSample.scene {
            case "add": addRequest = AddRequest(link: "")
            case "detail": sheetItem = SourcesDebugSample.installed.first { $0.name == "Nightfall Comics" }
            case "big": debugBigRepo = true
            default: break
            }
        }
    #endif

    // MARK: Toolbar

    @ToolbarContentBuilder
    private func toolbar(_ items: [SourceListItem]) -> some ToolbarContent {
        if showsDone {
            ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            if selecting {
                Button("Done") {
                    selecting = false
                    selection = []
                }
            } else {
                Menu {
                    moreMenu(items)
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .accessibilityLabel("More")
                .accessibilityIdentifier("sources-more")
                Button { addRequest = AddRequest(link: "") } label: {
                    Label("Add", systemImage: "plus")
                        .labelStyle(.titleAndIcon)
                        .font(.subheadline.weight(.bold))
                        .foregroundStyle(palette.onPrimary)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 32)
                        .background(palette.primary, in: Capsule())
                }
                .accessibilityIdentifier("sources-add")
            }
        }
    }

    @ViewBuilder
    private func moreMenu(_ items: [SourceListItem]) -> some View {
        Button("Select", systemImage: "checkmark.circle") { selecting = true }
            .disabled(items.isEmpty)
        let migratable = items.filter { item in
            if case .manga = item.target {
                item.sourceIDs.contains { (model.libraryCounts[$0] ?? 0) > 0 }
            } else {
                false
            }
        }
        if !migratable.isEmpty {
            Menu("Migrate library titles", systemImage: "arrow.left.arrow.right") {
                ForEach(migratable) { item in
                    Button(item.name) {
                        if let id = item.sourceIDs.first(where: { (model.libraryCounts[$0] ?? 0) > 0 }) {
                            navigate(.sourceMigration(id: id))
                        }
                    }
                }
            }
        }
        Button("Check for updates", systemImage: "arrow.clockwise") {
            Task { await model.load(app: app, preferences: preferences, reload: true) }
        }
        Button("Source health", systemImage: "heart.text.square") { navigate(.sourceHealth) }
        Button("Languages", systemImage: "globe") { choosingLanguages = true }
    }

    // MARK: Content

    private func content(_ items: [SourceListItem]) -> some View {
        let shown = items.filter { inTab($0.tabs) && matches($0.name) }
        let problems = items.filter { $0.health.tone == .bad }.count
        return ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Sources").font(.largeTitle.weight(.heavy))
                    Text(SourceHealthWords.summary(installed: items.count, problems: problems))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 20)
                .padding(.top, 8)
                searchField
                chips(items)
                accountRow
                banners
                installing
                if tab == .anime || tab == .moviesTV {
                    SourcesWatchSection(tab: tab, items: items) { open($0) }
                } else {
                    installedCard(shown)
                }
                getMore
                whereFrom(items)
            }
            .padding(.bottom, 32)
        }
        .scrollDismissesKeyboard(.interactively)
        .refreshable {
            Haptics.play(.press)
            await model.load(app: app, preferences: preferences, reload: true)
        }
        .safeAreaInset(edge: .bottom) {
            if selecting {
                Button(role: .destructive) { confirmingRemoval = true } label: {
                    Text(selection.isEmpty ? "Select items to remove" : "Remove \(selection.count)")
                        .font(.body.weight(.bold))
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .foregroundStyle(.white)
                        .background(selection.isEmpty ? Color.red.opacity(0.4) : Color.red, in: Capsule())
                }
                .disabled(selection.isEmpty)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(.bar)
            }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search, or paste any link", text: $query)
                .focused($fieldFocused)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .keyboardType(.URL)
                .submitLabel(.search)
                .onSubmit { openIfLink() }
                .onChange(of: query) { old, new in
                    // A paste brings a whole link at once; typing arrives a character at a time.
                    if new.count - old.count > 8 {
                        openIfLink()
                    }
                }
            if query.isEmpty {
                Button("Paste", action: pasteLink)
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 9)
                    .frame(minHeight: 30)
                    .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                    .accessibilityIdentifier("sources-paste")
            } else {
                Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary) }
                    .accessibilityLabel("Clear search")
            }
        }
        .padding(.leading, 12)
        .padding(.trailing, 6)
        .frame(height: 44)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 20)
        .padding(.top, 14)
    }

    private func looksLikeLink(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return !trimmed
            .contains(" ") &&
            (trimmed.contains("://") || trimmed.hasPrefix("stremio:") || trimmed.hasPrefix("cloudstreamrepo:"))
    }

    private func openIfLink() {
        guard looksLikeLink(query) else { return }
        addRequest = AddRequest(link: query.trimmingCharacters(in: .whitespacesAndNewlines))
        query = ""
        fieldFocused = false
    }

    private func pasteLink() {
        let text = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if looksLikeLink(text) {
            addRequest = AddRequest(link: text)
        } else {
            addRequest = AddRequest(link: "")
        }
    }

    private func chips(_ items: [SourceListItem]) -> some View {
        ScrollViewReader { proxy in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(ExtensionsTab.allCases) { item in
                        let selected = tab == item
                        Button {
                            Motion.animate(.easeInOut(duration: 0.2)) { tab = item }
                            Haptics.play(.selection)
                        } label: {
                            HStack(spacing: 4) {
                                Text(item.title)
                                Text("\(count(item, in: items))").opacity(0.6)
                            }
                            .font(.footnote.weight(selected ? .semibold : .medium))
                            .foregroundStyle(selected ? Color(.systemBackground) : Color.primary)
                            .padding(.horizontal, 12)
                            .frame(minHeight: 36)
                            .background(selected ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(selected ? .isSelected : [])
                        .accessibilityIdentifier("extensions-tab-\(item.rawValue)")
                        .id(item)
                    }
                }
                .padding(.horizontal, 20)
            }
            .onAppear { proxy.scrollTo(tab, anchor: .center) }
        }
        .padding(.top, 12)
    }

    @ViewBuilder
    private var accountRow: some View {
        if let accountSetup, let summary = accountSetup.summary() {
            SourcesAccountRow(summary: summary) { accountSetup.open() }
                .padding(.horizontal, 16)
                .padding(.top, 14)
        }
    }

    @ViewBuilder
    private var banners: some View {
        let updates = model.updates.filter { inTab($0.tabs) }
        if !updates.isEmpty {
            HStack(spacing: 12) {
                Image(systemName: "arrow.down.to.line").font(.title3)
                    .foregroundStyle(palette.readableAccent(on: palette.background))
                Text("\(updates.count) source\(updates.count == 1 ? " has" : "s have") updates")
                    .font(.subheadline.weight(.semibold))
                Spacer(minLength: 8)
                Button("Update all") { queue.enqueue(updates, app: app) }
                    .buttonStyle(.plain)
                    .font(.footnote.weight(.bold))
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 12)
                    .frame(minHeight: 32)
                    .background(palette.primary, in: Capsule())
                    .accessibilityIdentifier("sources-update-all")
            }
            .padding(.leading, 14)
            .padding(.trailing, 12)
            .padding(.vertical, 12)
            .background(palette.primary.opacity(0.12), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 16, style: .continuous).strokeBorder(palette.primary.opacity(0.3)))
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
        if !queue.failures.isEmpty {
            VStack(alignment: .leading, spacing: 4) {
                ForEach(queue.failures, id: \.id) { failure in
                    Label(failure.message, systemImage: "exclamationmark.triangle")
                        .font(.footnote)
                        .foregroundStyle(.red)
                }
                Button("Dismiss") { queue.dismissFailures() }.font(.footnote.weight(.semibold))
            }
            .padding(14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .sourcesCard()
            .padding(.horizontal, 16)
            .padding(.top, 10)
        }
    }

    /// The run in progress: each source with its own progress.
    @ViewBuilder
    private var installing: some View {
        let active = queue.items.filter { queue.state($0.id).isActive }
        if !active.isEmpty {
            SourcesSectionLabel("INSTALLING \(active.count)")
            LazyVStack(spacing: 0) {
                ForEach(Array(active.enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        SourcesDivider()
                    }
                    HStack(spacing: 12) {
                        SourceIcon(name: item.name, url: item.iconURL, size: 40)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                            Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                        }
                        Spacer(minLength: 8)
                        SourceGetControl(state: queue.state(item.id)) {}
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                }
            }
            .sourcesCard()
            .padding(.horizontal, 16)
        }
    }

    // MARK: Installed

    @ViewBuilder
    private func installedCard(_ shown: [SourceListItem]) -> some View {
        if !shown.isEmpty {
            SourcesSectionLabel("INSTALLED")
            let limit = showAllInstalled || !query.isEmpty || selecting ? shown.count : 6
            LazyVStack(spacing: 0) {
                ForEach(Array(shown.prefix(limit).enumerated()), id: \.element.id) { index, item in
                    if index > 0 {
                        SourcesDivider()
                    }
                    installedRow(item)
                }
                if shown.count > limit {
                    SourcesDivider()
                    Button { withAnimation(.snappy) { showAllInstalled = true } } label: {
                        HStack {
                            Text("Show all \(shown.count)").foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .sourcesCard()
            .padding(.horizontal, 16)
        } else if !query.isEmpty {
            Text("Nothing installed matches “\(query)”.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .padding(20)
        }
    }

    private func installedRow(_ item: SourceListItem) -> some View {
        Button {
            if selecting {
                if selection.contains(item.id) {
                    selection.remove(item.id)
                } else {
                    selection.insert(item.id)
                }
            } else {
                open(item)
            }
        } label: {
            HStack(spacing: 12) {
                if selecting {
                    SourceCheckbox(on: selection.contains(item.id))
                }
                SourceMark(name: item.name, url: item.iconURL, tone: item.health.tone)
                VStack(alignment: .leading, spacing: 2) {
                    HStack(spacing: 6) {
                        Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                        SourceKindBadge(text: item.badge)
                    }
                    SourceMetaLine(detail: item.detail, health: item.health)
                }
                Spacer(minLength: 8)
                if !selecting {
                    Image(systemName: "ellipsis")
                        .font(.system(size: 15, weight: .bold))
                        .foregroundStyle(.primary)
                        .frame(width: 34, height: 34)
                        .background(Color.primary.opacity(0.08), in: Circle())
                        .accessibilityHidden(true)
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(minHeight: 60)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(item.name), \(item.badge.lowercased()), \(item.health.text)")
        .contextMenu {
            Button("Remove", systemImage: "trash", role: .destructive) {
                selection = [item.id]
                confirmingRemoval = true
            }
        }
    }

    private func open(_ item: SourceListItem) {
        switch item.target {
        case .manga, .media, .novel: sheetItem = item
        case let .addon(key): navigate(.stremioAddon(key: key))
        case .pluginRepo: navigate(.watchingSettings)
        case let .jellyfin(id): navigate(.mediaServer(sourceID: id))
        case let .share(id): navigate(.mediaShare(sourceID: id, path: ""))
        case let .suwayomi(id): navigate(.suwayomiServer(id: id))
        case let .bookServer(id): navigate(.bookServer(sourceID: id))
        }
    }

    // MARK: Get more

    @ViewBuilder
    private var getMore: some View {
        let offered = getMoreItems()
        if tab != .books, !(offered.isEmpty && model.repos.isEmpty && !model.loading) || !offered.isEmpty {
            let groups = SourceGrouping.groupAvailable(offered.map { $0.grouping() }, languages: languages)
            let byID = Dictionary(offered.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
            let preview = groups.sections.filter(\.open).flatMap(\.ids).prefix(4).compactMap { byID[$0] }
            let repoCount = Set(offered.map { SourcesPageModel.key($0.repository) }).count
            SourcesSectionLabel("GET MORE") {
                Button { choosingLanguages = true } label: {
                    HStack(spacing: 4) {
                        Text(languageSummary)
                        Image(systemName: "chevron.down").font(.system(size: 9, weight: .bold))
                    }
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10)
                    .frame(minHeight: 28)
                    .background(Color.primary.opacity(0.08), in: Capsule())
                }
                .accessibilityLabel("Languages: \(languageSummary)")
            }
            VStack(spacing: 0) {
                if preview.isEmpty {
                    getMoreEmpty(offered: offered)
                } else {
                    ForEach(Array(preview.enumerated()), id: \.element.id) { index, item in
                        if index > 0 {
                            SourcesDivider()
                        }
                        availableRow(item)
                    }
                }
                if !offered.isEmpty {
                    SourcesDivider()
                    NavigationLink {
                        SourcesRepoPage(
                            title: tab == .all ? "Get more" : "Get more · \(tab.title)",
                            subtitle: "\(offered.count) sources from \(repoCount) repo\(repoCount == 1 ? "" : "s")",
                            items: offered
                        ) { queue.enqueue($0, app: app) }
                    } label: {
                        HStack {
                            Text("Browse all \(offered.count) from \(repoCount) repo\(repoCount == 1 ? "" : "s")")
                                .foregroundStyle(.secondary)
                            Spacer()
                            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
                        }
                        .font(.subheadline)
                        .padding(.horizontal, 14)
                        .frame(minHeight: 46)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .sourcesCard()
            .padding(.horizontal, 16)
        }
    }

    private var languageSummary: String {
        let names = languages.map(SourceSections.languageName)
        switch names.count {
        case 0: return "No languages"
        case 1, 2: return names.joined(separator: ", ")
        default: return "\(names[0]) and \(names.count - 1) more"
        }
    }

    private func getMoreEmpty(offered: [AvailableItem]) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            if model.repos.isEmpty {
                Text("No repos yet. Paste a repo's link above, and its sources show up here.")
                FindRepositoriesButton()
            } else if offered.isEmpty {
                Text(query.isEmpty ? "Everything your repos offer is installed." : "Nothing matches “\(query)”.")
            } else {
                Text("Nothing in your languages. Browse all to see the others.")
            }
        }
        .font(.subheadline)
        .foregroundStyle(.secondary)
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func availableRow(_ item: AvailableItem) -> some View {
        HStack(spacing: 12) {
            SourceIcon(name: item.name, url: item.iconURL, size: 40).opacity(0.9)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.name).font(.body.weight(.semibold)).lineLimit(1)
                    SourceKindBadge(text: item.badge)
                }
                Text(item
                    .detail + " · from " +
                    (URL(string: item.repository).map(AppModel.repositoryLabel) ?? item.repository)
                    + (item.unverified ? " · Unverified repo" : ""))
                    .font(.caption)
                    .foregroundStyle(item.unverified ? Color.orange : Color.secondary)
                    .lineLimit(2)
            }
            Spacer(minLength: 8)
            SourceGetControl(state: queue.state(item.id)) {
                if item.unverified {
                    pendingUnverified = item
                } else {
                    queue.enqueue([item], app: app)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .frame(minHeight: 60)
    }

    // MARK: Where they come from

    @ViewBuilder
    private func whereFrom(_ items: [SourceListItem]) -> some View {
        let addons = items.filter {
            if case .addon = $0.target {
                true
            } else {
                false
            }
        }.count
        let servers = items.filter(\.isServer)
        SourcesSectionLabel("WHERE THEY COME FROM")
        VStack(spacing: 0) {
            NavigationLink {
                SourcesReposPage(model: model, removing: $removingRepo) { addRequest = AddRequest(link: "") }
            } label: {
                originRow(
                    "Repos",
                    meta: repoSummary,
                    count: model.repos.count
                )
            }
            .buttonStyle(.plain)
            if addons > 0 {
                SourcesDivider()
                Button { tab = .moviesTV } label: { originRow("Add-ons", meta: "Stremio-compatible", count: addons) }
                    .buttonStyle(.plain)
            }
            if !servers.isEmpty {
                SourcesDivider()
                Button {
                    tab = servers.contains { $0.tabs.contains(.moviesTV) } ? .moviesTV : servers[0].tabs.first ?? .all
                } label: {
                    originRow("Servers", meta: serverSummary(servers), count: servers.count)
                }
                .buttonStyle(.plain)
            }
            SourcesDivider()
            Button { choosingLanguages = true } label: {
                originRow(
                    "Languages",
                    meta: languages.map(SourceSections.languageName).joined(separator: ", "),
                    count: languages.count
                )
            }
            .buttonStyle(.plain)
        }
        .sourcesCard()
        .padding(.horizontal, 16)
    }

    private var repoSummary: String {
        guard let first = model.repos.first else { return "None yet" }
        let rest = model.repos.count - 1
        let signed = model.repos.allSatisfy { $0.signed != false } ? " · none unverified" : " · some unverified"
        return first.name + (rest > 0 ? " and \(rest) more" : "") + signed
    }

    private func serverSummary(_ servers: [SourceListItem]) -> String {
        var kinds: [String] = []
        for server in servers {
            let name = switch server.target {
            case .jellyfin: "Jellyfin"
            case .share: "Folders"
            case .suwayomi: "Suwayomi"
            default: "OPDS"
            }
            if !kinds.contains(name) {
                kinds.append(name)
            }
        }
        return kinds.joined(separator: ", ")
    }

    private func originRow(_ title: String, meta: String, count: Int) -> some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.medium))
                Text(meta).font(.caption).foregroundStyle(.secondary).lineLimit(1)
            }
            Spacer(minLength: 8)
            Text("\(count)").font(.subheadline).foregroundStyle(.secondary)
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .frame(minHeight: 56)
        .contentShape(Rectangle())
    }
}

/// The repos, each opening its own page.
struct SourcesReposPage: View {
    let model: SourcesPageModel
    @Binding var removing: SourceRepoItem?
    let add: () -> Void

    @Environment(AppModel.self) private var app
    @Environment(\.palette) private var palette
    private var queue = SourceInstallQueue.shared

    init(model: SourcesPageModel, removing: Binding<SourceRepoItem?>, add: @escaping () -> Void) {
        self.model = model
        _removing = removing
        self.add = add
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("Repos").font(.largeTitle.weight(.heavy)).padding(.horizontal, 20).padding(.top, 8)
                if model.repos.isEmpty {
                    Text("No repos yet. Add one by pasting its link.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(20)
                } else {
                    LazyVStack(spacing: 0) {
                        ForEach(Array(model.repos.enumerated()), id: \.element.id) { index, repo in
                            if index > 0 {
                                Divider().padding(.leading, 14)
                            }
                            repoRow(repo)
                        }
                    }
                    .sourcesCard()
                    .padding(.horizontal, 16)
                    .padding(.top, 14)
                }
                HStack {
                    Button("Add a repo", action: add)
                        .buttonStyle(SourcesPrimaryButtonStyle())
                }
                .padding(16)
                FindRepositoriesButton().padding(.horizontal, 20)
            }
        }
        .themedBackground()
        .navigationTitle("")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func repoRow(_ repo: SourceRepoItem) -> some View {
        NavigationLink {
            SourcesRepoPage(
                title: repo.name,
                subtitle: "\(repo.offered) sources" +
                    (repo.signed == true ? " · signed" : repo.signed == false ? " · unverified" : "")
                    + " · \(repo.installed) installed",
                items: model.items(of: repo)
            ) { queue.enqueue($0, app: app) }
        } label: {
            HStack(spacing: 12) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(repo.name).font(.body.weight(.medium)).lineLimit(1)
                    Text(repo.detail + " · \(repo.installed) installed").font(.caption).foregroundStyle(.secondary)
                        .lineLimit(1)
                }
                Spacer(minLength: 8)
                Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 56)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button("Copy link", systemImage: "doc.on.doc") { UIPasteboard.general.string = repo.url }
            Button("Remove repo", systemImage: "trash", role: .destructive) { removing = repo }
        }
    }
}

/// Which languages are open on the page (the rest stay folded).
struct SourcesLanguagesSheet: View {
    let available: [AvailableItem]

    @Environment(AppPreferences.self) private var preferences
    @Environment(\.dismiss) private var dismiss
    @Environment(\.palette) private var palette

    private var codes: [String] {
        let offered = Set(available.map { $0.lang.lowercased() == "multi" ? "all" : $0.lang })
        return SourceSections
            .sortedLanguages(Set(ExtensionSettingsView.commonLanguages).union(preferences.enabledLanguages)
                .union(offered))
    }

    var body: some View {
        NavigationStack {
            List {
                Section {
                    ForEach(codes, id: \.self) { code in
                        Toggle(SourceSections.languageName(code), isOn: Binding {
                            preferences.enabledLanguages.contains(code)
                        } set: { on in
                            if on {
                                preferences.enabledLanguages.insert(code)
                            } else {
                                preferences.enabledLanguages.remove(code)
                            }
                        })
                        .tint(palette.primary)
                    }
                } footer: {
                    Text("Your languages open first in Get more and in each repo; the others stay folded.")
                }
                .themedRows()
            }
            .themedBackground()
            .navigationTitle("Languages")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
        }
        .presentationDetents([.medium, .large])
    }
}
