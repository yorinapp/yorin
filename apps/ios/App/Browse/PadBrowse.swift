import MangaCore
import SwiftUI

/// Browse on the iPad (browse board): beside the sidebar, the mode's sources in a list (pinned first, a filter field
/// on top), and the one picked as its catalogue on the right. A title opened in the catalogue takes the whole page.
/// Anime, Movies & TV and Books start on Discover, the first row of the list.
struct PadBrowse: View {
    let mode: MediaMode

    /// One row of the source list.
    private struct Row: Identifiable {
        let group: SourceGroupRow
        let subtitle: String
        let pinned: Bool

        /// The source the row opens.
        var id: Int64 {
            group.open.id
        }

        var name: String {
            group.name
        }

        var iconURL: URL? {
            group.open.iconURL
        }

        /// Whether `source` is one of its languages.
        func contains(_ source: Int64?) -> Bool {
            source.map(group.contains) ?? false
        }
    }

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.palette) private var palette
    @Environment(\.navigate) private var navigate
    @State private var query = ""
    /// Repository names by address, for the "<family> · <repo>" line.
    @State private var repoNames: [String: String] = [:]
    /// The source whose catalogue shows; nil is Discover (or nothing, in Manga).
    @State private var selected: Int64?
    @State private var discoverSelected = true
    @FocusState private var filtering: Bool
    /// Whether the sources column is open; remembered.
    @AppStorage("pad_browse_sources_open") private var sourcesOpen = true

    private var hasDiscover: Bool {
        mode != .manga
    }

    var body: some View {
        HStack(spacing: 0) {
            if sourcesOpen {
                sourceList
                    .frame(width: 272)
                    .background(palette.background)
                    .overlay(alignment: .trailing) {
                        Rectangle().fill(.primary.opacity(0.1)).frame(width: 0.5).ignoresSafeArea()
                    }
                    .transition(.move(edge: .leading).combined(with: .opacity))
            }
            catalogue
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .themedBackground()
        .task {
            await app.media.start()
            let repos = await (try? app.media.manager.repositories()) ?? []
            repoNames = Dictionary(repos.map { ($0.url, $0.name) }, uniquingKeysWith: { first, _ in first })
        }
        .onChange(of: mode) {
            selected = nil
            discoverSelected = hasDiscover
        }
        .onAppear {
            discoverSelected = hasDiscover && selected == nil
            if !hasDiscover, selected == nil {
                selected = rows.first?.id
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                if !sourcesOpen {
                    sourceMenu
                }
                Button(sourcesOpen ? "Hide sources" : "Show sources", systemImage: "sidebar.squares.left") {
                    Motion.animate(.snappy) { sourcesOpen.toggle() }
                }
                Button("Manage sources", systemImage: "slider.horizontal.3") { navigate(.manageSources(mode)) }
            }
        }
    }

    // MARK: Sources

    private var rows: [Row] {
        let installed: [SourceItem] = switch mode {
        case .manga:
            app.sources.map(SourceItem.init)
        case .anime, .moviesTV:
            app.media.sources(for: mode).map { source in
                SourceItem(
                    id: source.id, name: source.name, lang: source.lang, supportsLatest: false,
                    iconURL: source.iconURL,
                    runtime: [
                        source.isAniyomi ? "Aniyomi" : "Extension",
                        repoNames[source.repository.absoluteString].flatMap { $0.isEmpty ? nil : $0 } ?? source
                            .repository.host,
                    ]
                    .compactMap(\.self).joined(separator: " · ")
                )
            }
        case .novels:
            app.novels.installed.map {
                SourceItem(
                    id: $0.id, name: $0.name, lang: $0.lang, supportsLatest: false,
                    iconURL: $0.iconURL.flatMap(URL.init(string:))
                )
            }
        }
        let text = query.trimmingCharacters(in: .whitespaces)
        return SourceGroupRow.make(
            sources: installed,
            origins: SourceGroupRow.origins(app: app),
            hidden: preferences.hiddenSources,
            languages: preferences.languageOrder,
            showEvery: preferences.showEveryLanguage,
            always: [app.localSource.id],
            remembered: SourceLanguageMemory.shared.code
        )
        .filter { text.isEmpty || $0.name.localizedCaseInsensitiveContains(text) }
        .map { group in
            Row(
                group: group,
                subtitle: [group.languageLine, group.open.runtime].compactMap(\.self).joined(separator: " · "),
                pinned: group.isPinned(preferences.pinnedSources)
            )
        }
        .sorted { lhs, rhs in
            if lhs.pinned != rhs.pinned {
                return lhs.pinned
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
    }

    /// The source picker while the column is collapsed: Discover and the sources, the one on show ticked.
    private var sourceMenu: some View {
        Menu {
            if hasDiscover {
                Button {
                    selected = nil
                    discoverSelected = true
                } label: {
                    Label("Discover", systemImage: discoverSelected ? "checkmark" : "sparkles")
                }
            }
            ForEach(rows) { row in
                Button {
                    selected = row.id
                    discoverSelected = false
                } label: {
                    if row.contains(selected) {
                        Label(row.name, systemImage: "checkmark")
                    } else {
                        Text(row.name)
                    }
                }
            }
        } label: {
            Label(currentSourceName, systemImage: "list.bullet")
                .labelStyle(.titleAndIcon)
        }
        .accessibilityLabel("Source: \(currentSourceName)")
    }

    private var currentSourceName: String {
        if let selected, let row = rows.first(where: { $0.contains(selected) }) {
            return row.name
        }
        return hasDiscover ? "Discover" : "Sources"
    }

    private var sourceList: some View {
        let rows = rows
        return ScrollView {
            LazyVStack(alignment: .leading, spacing: 4) {
                Text("Browse").font(.largeTitle.bold())
                Text("\(mode.title) sources").font(.subheadline).foregroundStyle(.secondary)
                filterField.padding(.vertical, 12)
                if hasDiscover, query.isEmpty {
                    discoverRow
                }
                if rows.contains(where: \.pinned) {
                    sectionLabel("Pinned")
                    ForEach(rows.filter(\.pinned)) { sourceRow($0) }
                    if rows.contains(where: { !$0.pinned }) {
                        sectionLabel("Sources")
                    }
                    ForEach(rows.filter { !$0.pinned }) { sourceRow($0) }
                } else {
                    ForEach(rows) { sourceRow($0) }
                }
                if rows.isEmpty {
                    ContentUnavailableView(
                        query.isEmpty ? "No sources" : "No matching sources",
                        systemImage: "tray",
                        description: Text(query.isEmpty ? "Add sources in Settings › Sources." : "")
                    )
                    .padding(.top, 20)
                }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .padding(.bottom, 24)
        }
    }

    private var filterField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Filter sources", text: $query)
                .focused($filtering)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
            if !query.isEmpty {
                Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                    .labelStyle(.iconOnly)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 40)
        .background(palette.onSurface.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    private func sectionLabel(_ title: String) -> some View {
        Text(title.uppercased())
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .padding(.horizontal, 6)
            .padding(.top, 12)
            .padding(.bottom, 2)
            .accessibilityAddTraits(.isHeader)
    }

    private var discoverRow: some View {
        Button {
            selected = nil
            discoverSelected = true
        } label: {
            HStack(spacing: 12) {
                Image(systemName: "sparkles")
                    .font(.title3)
                    .foregroundStyle(palette.primary)
                    .frame(width: 40, height: 40)
                    .background(
                        palette.primary.opacity(0.14),
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous)
                    )
                Text("Discover").font(.headline)
                Spacer()
            }
            .padding(8)
            .background(
                discoverSelected ? palette.onSurface.opacity(0.1) : .clear,
                in: RoundedRectangle(cornerRadius: 12, style: .continuous)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func sourceRow(_ row: Row) -> some View {
        HStack(spacing: 4) {
            sourceButton(row)
            if row.group.members.count > 1 {
                SourceLanguageMenu(row: row.group, selected: row.group.open) { member in
                    SourceLanguageMemory.shared.remember(row.group.id, lang: member.lang)
                    if row.contains(selected) {
                        selected = member.id
                    }
                }
            }
        }
        .background(
            row.contains(selected) ? palette.onSurface.opacity(0.1) : .clear,
            in: RoundedRectangle(cornerRadius: 12, style: .continuous)
        )
    }

    private func sourceButton(_ row: Row) -> some View {
        Button {
            selected = row.id
            discoverSelected = false
        } label: {
            HStack(spacing: 12) {
                SourceIcon(name: row.name, url: row.iconURL, size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    Text(row.name).font(.headline).lineLimit(2)
                        .multilineTextAlignment(.leading)
                    if !row.subtitle.isEmpty {
                        Text(row.subtitle).font(.footnote).foregroundStyle(.secondary).lineLimit(1)
                    }
                }
                Spacer()
            }
            .padding(8)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(row.contains(selected) ? .isSelected : [])
    }

    // MARK: Catalogue

    @ViewBuilder
    private var catalogue: some View {
        if let selected {
            RouteDestination(route: route(for: selected))
                .id(selected)
        } else if discoverSelected {
            switch mode {
            case .anime: DiscoverView().catalogOpener()
            case .moviesTV: TVDiscoverView()
            default: NovelBrowseView()
            }
        } else {
            ContentUnavailableView(
                "Pick a source",
                systemImage: "safari",
                description: Text("Its catalogue shows here.")
            )
        }
    }

    private func route(for id: Int64) -> Route {
        switch mode {
        case .manga: .source(id: id, listing: .popular)
        case .anime, .moviesTV: .mediaSource(id: id)
        case .novels: .novelSource(id: id)
        }
    }
}
