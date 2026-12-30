import MangaCore
import Observation
import SourceRuntime
import SwiftUI

// One row per source, whatever its languages (contracts/fixtures/sources/language-groups.json): the row a source
// list shows, the language used last for it, the "EN ▾" switcher, and the source page's title.

/// Where an installed source came from, as grouping reads it.
struct SourceOrigin: Equatable {
    var repository: String
    /// The extension package, for Mihon and Aniyomi extensions only.
    var package: String?
}

/// A source in every language it has, as a list shows it.
struct SourceGroupRow: Identifiable, Hashable {
    let id: String
    let name: String
    /// The languages that show, in menu order; never empty.
    let members: [SourceItem]
    /// What tapping the row opens.
    let open: SourceItem
    /// Languages left out by the Source languages setting.
    let otherLanguages: Int
    /// Its name appears in another row too, so the row says which runtime it is.
    var ambiguous = false

    func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }

    /// The source a Modern Browse shelf is saved under, the same whichever language is picked: the one the layout
    /// already knows, else the first in your languages.
    func shelfAnchor(in layout: BrowseLayout) -> Int64 {
        members.first { member in
            let shelf = BrowseSection.sourceShelf(member.id)
            return layout.visibility[shelf] != nil || layout.order.contains(shelf)
                || layout.latestShelves.contains(shelf)
        }?.id ?? members[0].id
    }

    /// The installed anime (or movie) sources not hidden from Browse, one per source, A to Z.
    @MainActor
    static func media(mode: MediaMode, app: AppModel, preferences: AppPreferences) -> [SourceGroupRow] {
        make(
            sources: app.media.sources(for: mode).map { source in
                SourceItem(
                    id: source.id, name: source.name, lang: source.lang, supportsLatest: false,
                    iconURL: source.iconURL, runtime: source.isVerified ? nil : "External"
                )
            },
            origins: origins(app: app),
            hidden: preferences.hiddenSources,
            languages: preferences.languageOrder,
            showEvery: preferences.showEveryLanguage,
            remembered: SourceLanguageMemory.shared.code
        )
    }

    /// What Browse pins and hides it by: every language's source ID.
    var keys: [String] {
        members.map { String($0.id) }
    }

    func isPinned(_ pinned: Set<String>) -> Bool {
        keys.contains(where: pinned.contains)
    }

    func contains(_ id: Int64) -> Bool {
        members.contains { $0.id == id }
    }

    /// "English", or "12 languages".
    var languageLine: String {
        members.count == 1 ? SourceSections.languageName(open.lang) : "\(members.count) languages"
    }

    /// The groups of `sources`, A to Z, without hidden sources and languages the settings leave out. Groups are
    /// made from every source first, so their ids don't change with the filters.
    static func make(
        sources: [SourceItem],
        origins: [Int64: SourceOrigin],
        hidden: Set<String> = [],
        languages: [String],
        showEvery: Bool,
        always: Set<Int64> = [],
        remembered: (String) -> String? = { _ in nil }
    ) -> [SourceGroupRow] {
        var items: [String: SourceItem] = [:]
        let inputs = sources.map { source in
            let id = String(source.id)
            items[id] = source
            let origin = source.server.map { SourceOrigin(repository: "suwayomi:\($0.id)") } ?? origins[source.id]
            return SourceLanguageGroups.Source(
                id: id, name: source.name, lang: source.lang,
                repository: origin?.repository ?? "", package: origin?.package
            )
        }
        var rows = SourceLanguageGroups.group(inputs).compactMap { group -> SourceGroupRow? in
            let present = group.sources.filter { !hidden.contains($0.id) }
            let shown = SourceLanguageGroups.ordered(
                present.filter { source in
                    items[source.id].map { always.contains($0.id) } == true
                        || SourceLanguageGroups.isVisible(source.lang, languages: languages, showEvery: showEvery)
                },
                languages: languages,
                lang: \.lang
            )
            guard let first = SourceLanguageGroups.opens(shown, lastUsed: remembered(group.id)),
                  let open = items[first.id] else { return nil }
            return SourceGroupRow(
                id: group.id, name: group.name, members: shown.compactMap { items[$0.id] }, open: open,
                otherLanguages: present.count - shown.count
            )
        }
        let names = Dictionary(grouping: rows, by: { $0.name.lowercased() })
        for index in rows.indices where (names[rows[index].name.lowercased()]?.count ?? 0) > 1 {
            rows[index].ambiguous = true
        }
        return rows.sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    /// The origins of everything installed, from the sources page's lists.
    @MainActor
    static func origins(app: AppModel) -> [Int64: SourceOrigin] {
        var origins: [Int64: SourceOrigin] = [:]
        for item in SourcesPageModel.shared.installedItems(app: app) where item.isSource {
            var package: String?
            if case let .local(pkg) = item.target,
               let record = app.localExtensions.installedRecord(pkg), record.info.format == nil {
                package = pkg
            }
            for id in item.sourceIDs {
                origins[id] = SourceOrigin(repository: item.repository ?? "", package: package)
            }
        }
        return origins
    }
}

/// The language used last for each source, on this device.
@MainActor
@Observable
final class SourceLanguageMemory {
    static let shared = SourceLanguageMemory()
    static let key = "source_group_language"

    private var codes: [String: String]
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        codes = defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    func code(_ group: String) -> String? {
        codes[group]
    }

    func remember(_ group: String, lang: String) {
        let code = SourceLanguageGroups.code(lang)
        guard codes[group] != code else { return }
        codes[group] = code
        defaults.set(codes, forKey: Self.key)
    }

    /// "EN", "PT-BR", "MULTI".
    static func short(_ lang: String) -> String {
        let code = SourceLanguageGroups.code(lang)
        return code == "all" ? "MULTI" : code.uppercased()
    }
}

/// The "EN ▾" button of a source with several languages.
struct SourceLanguageMenu: View {
    let row: SourceGroupRow
    let selected: SourceItem
    let pick: (SourceItem) -> Void

    @Environment(\.navigate) private var navigate

    var body: some View {
        Menu {
            Section("\(row.name) opens in") {
                ForEach(row.members) { member in
                    Toggle(SourceSections.languageName(member.lang), isOn: Binding(
                        get: { member.id == selected.id },
                        set: { _ in pick(member) }
                    ))
                }
            }
            if row.otherLanguages > 0 {
                Button("\(row.otherLanguages) more · Source languages…") { navigate(.sourceLanguages) }
            }
        } label: {
            SourceLanguageChip(lang: selected.lang)
        }
        .accessibilityLabel("Language for \(row.name)")
        .accessibilityValue(SourceSections.languageName(selected.lang))
        .accessibilityIdentifier("source.language")
    }
}

struct SourceLanguageChip: View {
    let lang: String

    var body: some View {
        HStack(spacing: 3) {
            Text(SourceLanguageMemory.short(lang))
            Image(systemName: "chevron.down").font(.system(size: 8, weight: .heavy))
        }
        .font(.caption.weight(.bold))
        .foregroundStyle(.primary)
        .padding(.leading, 10)
        .padding(.trailing, 8)
        .frame(minHeight: 28)
        .background(Color.primary.opacity(0.08), in: Capsule())
        .frame(minHeight: 44)
        .contentShape(Rectangle())
    }
}

/// A source page whose language can change in place: the page is made again for the picked source.
struct SwitchingSource<Content: View>: View {
    @State private var sourceID: Int64
    private let content: (Int64) -> Content

    init(_ sourceID: Int64, @ViewBuilder content: @escaping (Int64) -> Content) {
        _sourceID = State(initialValue: sourceID)
        self.content = content
    }

    var body: some View {
        content(sourceID)
            .id(sourceID)
            .environment(\.switchSource) { sourceID = $0 }
    }
}

extension EnvironmentValues {
    @Entry var switchSource: (@MainActor (Int64) -> Void)?
}

extension View {
    /// The source page's title with its language button, for a source that has several. Also remembers the
    /// language the page was opened in.
    func sourceLanguageTitle(_ sourceID: Int64, kind: SourceLanguageTitle.Kind) -> some View {
        modifier(SourceLanguageTitle(sourceID: sourceID, kind: kind))
    }
}

struct SourceLanguageTitle: ViewModifier {
    enum Kind {
        case manga, media, novel
    }

    let sourceID: Int64
    let kind: Kind

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.switchSource) private var switchSource

    private var sources: [SourceItem] {
        switch kind {
        case .manga:
            app.sources.map(SourceItem.init)
        case .media:
            app.media.installed.map {
                SourceItem(id: $0.id, name: $0.name, lang: $0.lang, supportsLatest: false)
            }
        case .novel:
            app.novels.installed.map {
                SourceItem(id: $0.id, name: $0.name, lang: $0.lang, supportsLatest: false)
            }
        }
    }

    private var row: SourceGroupRow? {
        SourceGroupRow.make(
            sources: sources,
            origins: SourceGroupRow.origins(app: app),
            languages: preferences.languageOrder,
            showEvery: preferences.showEveryLanguage,
            // The open source stays listed even when its language is filtered out.
            always: [sourceID]
        ).first { $0.contains(sourceID) }
    }

    func body(content: Content) -> some View {
        let row = row
        content
            .toolbar {
                if let row, let switchSource, row.members.count > 1,
                   let current = row.members.first(where: { $0.id == sourceID }) {
                    ToolbarItem(placement: .principal) {
                        HStack(spacing: 8) {
                            Text(row.name).font(.headline).lineLimit(1)
                            SourceLanguageMenu(row: row, selected: current) { member in
                                SourceLanguageMemory.shared.remember(row.id, lang: member.lang)
                                switchSource(member.id)
                            }
                        }
                    }
                }
            }
            .task {
                if !SourcesPageModel.shared.loadedOnce {
                    await SourcesPageModel.shared.reloadInstalled(app: app, preferences: preferences)
                }
                if let row = self.row, let current = row.members.first(where: { $0.id == sourceID }) {
                    SourceLanguageMemory.shared.remember(row.id, lang: current.lang)
                }
            }
    }
}
