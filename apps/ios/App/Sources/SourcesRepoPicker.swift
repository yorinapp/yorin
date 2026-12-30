// swiftlint:disable file_length
import MangaCore
import SwiftUI

// The one result screen of the Add sheet, for every format (board "Sources cleanup"): the repository's card, then
// "Pick what to install" with one row per source whatever its languages; the loading and error states around it.

/// One entry a repository offers, of any format.
struct SourcePick: Identifiable, Hashable {
    let id: String
    let name: String
    /// Its one language code, as grouping reads it; empty for entries without one.
    let lang: String
    /// Every language it serves (a Mihon extension has several); empty for entries without one.
    let languages: [String]
    /// Before the languages: "Anime torrents", "Torrent source".
    var lead = ""
    /// After them: "v1.4.12".
    var tail = ""
    var iconURL: URL?
    var repository = ""
    /// The extension package (Mihon and Aniyomi APKs only).
    var package: String?
    var badges: [String] = []
    /// Why it cannot run here, in words.
    var reason: String?
    var installed = false

    var runnable: Bool {
        reason == nil
    }

    /// Languages in words: names up to `named`, else "12 languages".
    static func languageText(_ codes: [String], named: Int) -> String {
        if codes.count > named {
            return "\(codes.count) languages"
        }
        return codes.map { SourceSections.languageName($0) }.joined(separator: ", ")
    }

    /// The languages of `items` that show, in the user's order.
    @MainActor
    static func languages(of items: [AvailableItem], preferences: AppPreferences) -> [String] {
        var seen = Set<String>()
        let codes = items.flatMap(\.candidate.spoken)
            .filter { preferences.showsLanguage($0) && seen.insert(SourceLanguageGroups.code($0)).inserted }
        return SourceLanguageGroups.ordered(codes, languages: preferences.languageOrder) { $0 }
    }
}

extension SourcePick {
    init(_ item: AvailableItem) {
        let isProvider = if case .provider = item.origin {
            true
        } else {
            false
        }
        let parts = item.detail.components(separatedBy: " · ")
        self.init(
            id: item.id,
            name: item.name,
            lang: item.lang,
            languages: isProvider ? [] : item.languages,
            tail: isProvider ? item.detail : parts.last { $0.hasPrefix("v") } ?? "",
            iconURL: item.iconURL,
            repository: item.repository,
            package: item.package,
            badges: (item.popular ? ["POPULAR"] : []) + (item.nsfw ? ["18+"] : [])
                + (item.unverified ? ["UNVERIFIED"] : []),
            reason: item.runnable ? nil : "Doesn't run on this device",
            installed: item.installed
        )
    }
}

/// A source of the repository in every language it has.
struct SourcePickGroup: Identifiable {
    let id: String
    let name: String
    let picks: [SourcePick]
    /// The languages that show, in the user's order; empty when the source has none to say.
    let languages: [String]
    /// What installing it takes: the picks in a language that shows, or all when none does.
    let wanted: [SourcePick]

    var installed: Bool {
        wanted.allSatisfy(\.installed)
    }

    var runnable: Bool {
        wanted.contains(where: \.runnable)
    }

    /// The ids a tick on this row ticks.
    var ids: [String] {
        wanted.filter { $0.runnable && !$0.installed }.map(\.id)
    }

    func isTicked(_ ticked: Set<String>) -> Bool {
        picks.contains { ticked.contains($0.id) }
    }
}

/// A repository's sources as the user sees them: theirs, and the ones only in other languages.
struct SourcePickList {
    var shown: [SourcePickGroup] = []
    var others: [SourcePickGroup] = []
    /// Entries only in other languages.
    var hiddenEntries = 0
    var entries = 0
    /// Every language of the repository.
    var languageCount = 0

    var all: [SourcePickGroup] {
        shown + others
    }

    init() {}

    @MainActor
    init(_ picks: [SourcePick], preferences: AppPreferences) {
        entries = picks.count
        languageCount = Set(picks.flatMap(\.languages).map(SourceLanguageGroups.code).filter { $0 != "all" }).count
        let byID = Dictionary(picks.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let grouped = SourceLanguageGroups.group(picks.map {
            .init(
                id: $0.id, name: $0.name, lang: $0.lang,
                repository: SourcesPageModel.key($0.repository), package: $0.package
            )
        })
        for group in grouped {
            let members = group.sources.compactMap { byID[$0.id] }
            var seen = Set<String>()
            let visible = members.flatMap(\.languages).filter {
                preferences.showsLanguage($0) && seen.insert(SourceLanguageGroups.code($0)).inserted
            }
            let wanted = members
                .filter { $0.languages.isEmpty || $0.languages.contains(where: preferences.showsLanguage) }
            let row = SourcePickGroup(
                id: group.id,
                name: group.name,
                picks: members,
                languages: SourceLanguageGroups.ordered(
                    wanted.isEmpty ? members.flatMap(\.languages) : visible,
                    languages: preferences.languageOrder
                ) { $0 },
                wanted: wanted.isEmpty ? members : wanted
            )
            if wanted.isEmpty {
                others.append(row)
                hiddenEntries += members.count
            } else {
                shown.append(row)
            }
        }
        // Popular first, then A to Z; what does not run here goes last.
        let order: (SourcePickGroup, SourcePickGroup) -> Bool = { lhs, rhs in
            if lhs.runnable != rhs.runnable {
                return lhs.runnable
            }
            let (left, right) = (
                lhs.picks.contains { $0.badges.contains("POPULAR") },
                rhs.picks.contains { $0.badges.contains("POPULAR") }
            )
            if left != right {
                return left
            }
            return lhs.name.localizedCaseInsensitiveCompare(rhs.name) == .orderedAscending
        }
        shown.sort(by: order)
        others.sort(by: order)
    }

    /// How many of the shown sources are in a language.
    func count(language: String) -> Int {
        let code = SourceLanguageGroups.code(language)
        return shown.count { $0.languages.contains { SourceLanguageGroups.code($0) == code } }
    }

    /// The rows ticked when a repository opens: the popular ones, or all of a short list.
    var seed: Set<String> {
        let popular = shown.filter { $0.picks.contains { $0.badges.contains("POPULAR") } }
        let chosen = popular.isEmpty && shown.count { !$0.ids.isEmpty } <= 3 ? shown : popular
        return Set(chosen.flatMap(\.ids))
    }

    /// Rows with something ticked: what "install N" counts.
    func chosen(_ ticked: Set<String>) -> Int {
        all.count { $0.isTicked(ticked) }
    }
}

/// The repository's card: icon, name, "Mihon extensions · 214 sources · 31 languages" and its chips.
struct SourcePickHeader: Hashable {
    let name: String
    var iconURL: URL?
    let line: String
    /// Checked by hash (true), not checked (false), or not applicable (nil).
    var signed: Bool?

    static func line(_ format: String, _ list: SourcePickList) -> String {
        var parts = [format, "\(list.entries) source\(list.entries == 1 ? "" : "s")"]
        if list.languageCount > 0 {
            parts.append("\(list.languageCount) language\(list.languageCount == 1 ? "" : "s")")
        }
        return parts.joined(separator: " · ")
    }
}

struct SourcePickHeaderCard: View {
    let header: SourcePickHeader

    var body: some View {
        let device = UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                SourceIcon(name: header.name, url: header.iconURL, size: 46)
                VStack(alignment: .leading, spacing: 2) {
                    Text(header.name).font(.headline)
                    Text(header.line).font(.caption).foregroundStyle(.secondary)
                }
            }
            ChipFlow(spacing: 6, maxRows: 2) {
                if let signed = header.signed {
                    SourceFactChip(
                        text: signed ? "Signed" : "Unverified",
                        systemImage: signed ? "checkmark" : "exclamationmark.triangle.fill",
                        tint: signed ? .green : .orange
                    )
                }
                SourceFactChip(text: "Works on \(device)", tint: .secondary)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sourcesCard()
    }
}

struct SourceFactChip: View {
    let text: String
    var systemImage: String?
    let tint: Color

    var body: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage).font(.caption2.weight(.bold))
            }
            Text(text).font(.caption.weight(.semibold))
        }
        .foregroundStyle(tint)
        .padding(.horizontal, 9)
        .frame(minHeight: 26)
        .background(tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// "English 6", "Japanese 3", "+ 29 languages": yours, then how many more the repository has.
struct SourceLanguageChips: View {
    let list: SourcePickList

    @Environment(AppPreferences.self) private var preferences

    var body: some View {
        let mine = preferences.languageOrder.filter {
            SourceLanguageGroups.code($0) != "all" && list.count(language: $0) > 0
        }
        let more = max(0, list.languageCount - mine.count)
        if !mine.isEmpty || more > 0 {
            ChipFlow(spacing: 6, maxRows: 2) {
                ForEach(mine, id: \.self) { code in
                    chip("\(SourceSections.languageName(code)) \(list.count(language: code))", on: true)
                }
                if more > 0 {
                    chip("+ \(more) language\(more == 1 ? "" : "s")", on: false)
                }
            }
        }
    }

    private func chip(_ title: String, on: Bool) -> some View {
        Text(title)
            .font(.footnote.weight(on ? .semibold : .medium))
            .foregroundStyle(on ? Color(.systemBackground) : Color.primary)
            .lineLimit(1)
            .padding(.horizontal, 12)
            .frame(minHeight: 32)
            .background(on ? Color.primary : Color.primary.opacity(0.08), in: Capsule())
    }
}

/// One row of the pick list: checkbox (or Installed and Get once the repo is added), icon or letter tile, name,
/// badges and detail.
struct SourcePickRow: View {
    let group: SourcePickGroup
    let ticked: Bool
    /// The repository is added already: rows say Installed or offer Get.
    let added: Bool
    var state: SourceInstallQueue.State = .idle
    let action: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        if added {
            content
                .accessibilityElement(children: .contain)
        } else {
            Button(action: action) { content.contentShape(Rectangle()) }
                .buttonStyle(.plain)
                .disabled(group.ids.isEmpty)
                .accessibilityElement(children: .combine)
                .accessibilityAddTraits(ticked ? .isSelected : [])
        }
    }

    private var content: some View {
        HStack(spacing: 12) {
            if !added {
                if group.installed {
                    Image(systemName: "checkmark.circle.fill")
                        .font(.title3)
                        .foregroundStyle(.green)
                        .frame(width: 24, height: 24)
                } else {
                    SourceCheckbox(on: ticked)
                        .opacity(group.runnable ? 1 : 0.3)
                }
            }
            SourceIcon(name: group.name, url: group.picks.lazy.compactMap(\.iconURL).first, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(group.name).font(.subheadline.weight(.semibold)).lineLimit(1)
                    ForEach(group.picks.first?.badges ?? [], id: \.self) { badge in
                        SourceKindBadge(text: badge)
                    }
                }
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(group.runnable ? Color.secondary : Color.orange)
                    .lineLimit(2)
            }
            Spacer(minLength: 0)
            if added {
                if group.installed {
                    Text("Installed").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                } else if group.runnable {
                    SourceGetControl(state: state, action: action)
                }
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 9)
        .frame(minHeight: 56)
    }

    private var detail: String {
        guard let first = group.picks.first else { return "" }
        if !group.runnable {
            return first.reason ?? "Doesn't run on this device"
        }
        return [
            first.lead,
            SourcePick.languageText(group.languages, named: SourceLanguageGroups.namedLanguages),
            first.tail,
            !added && group.installed ? "Installed" : "",
        ]
        .filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

/// What a pick list does with its rows.
struct SourcePickActions {
    /// The repository is added already.
    var added = false
    var toggle: (SourcePickGroup) -> Void
    var get: (SourcePickGroup) -> Void
    var state: (SourcePickGroup) -> SourceInstallQueue.State = { _ in .idle }
}

/// A card of pick rows.
struct SourcePickCard<Footer: View>: View {
    let groups: [SourcePickGroup]
    let ticked: Set<String>
    let actions: SourcePickActions
    @ViewBuilder var footer: () -> Footer

    var body: some View {
        LazyVStack(spacing: 0) {
            ForEach(groups) { group in
                if group.id != groups.first?.id {
                    Divider().padding(.leading, 14)
                }
                SourcePickRow(
                    group: group, ticked: group.isTicked(ticked), added: actions.added, state: actions.state(group)
                ) {
                    actions.added ? actions.get(group) : actions.toggle(group)
                }
            }
            footer()
        }
        .sourcesCard()
    }
}

/// The whole list, with search: your languages first, the others folded under them.
struct SourcePickPage: View {
    let title: String
    let list: SourcePickList
    @Binding var ticked: Set<String>
    let actions: SourcePickActions

    @State private var query = ""
    @State private var showingOthers = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                SourcePickSearchField(query: $query, count: list.entries)
                    .padding(.top, 8)
                let shown = matching(list.shown)
                let others = matching(list.others)
                if !shown.isEmpty {
                    SourcesSectionLabel("IN YOUR LANGUAGES · \(shown.count)")
                    SourcePickCard(groups: shown, ticked: ticked, actions: actions) { EmptyView() }
                        .padding(.horizontal, 16)
                }
                if !others.isEmpty {
                    SourcesSectionLabel("OTHER LANGUAGES · \(others.count)") {
                        Button(showingOthers || !query.isEmpty ? "Hide" : "Show") { showingOthers.toggle() }
                            .font(.footnote.weight(.semibold))
                            .disabled(!query.isEmpty)
                    }
                    if showingOthers || !query.isEmpty {
                        SourcePickCard(groups: others, ticked: ticked, actions: actions) { EmptyView() }
                            .padding(.horizontal, 16)
                    }
                }
                if shown.isEmpty, others.isEmpty {
                    Text("Nothing matches “\(query)”.")
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .padding(20)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .themedBackground()
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func matching(_ groups: [SourcePickGroup]) -> [SourcePickGroup] {
        let text = query.trimmingCharacters(in: .whitespaces)
        return text.isEmpty ? groups : groups.filter { $0.name.localizedCaseInsensitiveContains(text) }
    }
}

struct SourcePickSearchField: View {
    @Binding var query: String
    let count: Int

    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
            TextField("Search \(count) sources", text: $query)
                .textInputAutocapitalization(.never)
                .autocorrectionDisabled()
                .submitLabel(.search)
            if !query.isEmpty {
                Button { query = "" } label: {
                    Image(systemName: "xmark.circle.fill").foregroundStyle(.secondary)
                }
                .accessibilityLabel("Clear search")
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 42)
        .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
        .padding(.horizontal, 16)
    }
}

// MARK: - States

/// Loading: the card and five rows as grey shapes, "Reading the repo…" between them.
struct SourcePickSkeleton: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                block(46, 46, radius: 12)
                VStack(alignment: .leading, spacing: 7) {
                    block(170, 14, radius: 7)
                    block(230, 10, radius: 5)
                }
                Spacer(minLength: 0)
            }
            .padding(14)
            .sourcesCard()
            Text("Reading the repo…").font(.footnote).foregroundStyle(.secondary)
            VStack(spacing: 0) {
                ForEach(0 ..< 5, id: \.self) { row in
                    if row > 0 {
                        Divider().padding(.leading, 14)
                    }
                    HStack(spacing: 12) {
                        block(24, 24, radius: 12)
                        block(36, 36, radius: 10)
                        VStack(alignment: .leading, spacing: 6) {
                            block([190, 150, 220, 170, 140][row], 12, radius: 6)
                            block([120, 80, 150, 100, 70][row], 10, radius: 5)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                }
            }
            .sourcesCard()
        }
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Reading the repo")
    }

    private func block(_ width: CGFloat, _ height: CGFloat, radius: CGFloat) -> some View {
        RoundedRectangle(cornerRadius: radius, style: .continuous)
            .fill(Color.primary.opacity(0.08))
            .frame(width: width, height: height)
    }
}

/// "Couldn't read this repo", why, Try again and Edit link.
struct SourcePickError: View {
    let message: String
    let retry: () -> Void
    let edit: () -> Void

    @Environment(\.palette) private var palette

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: "exclamationmark.circle")
                .font(.title2.weight(.semibold))
                .foregroundStyle(.red)
            Text("Couldn’t read this repo").font(.headline)
            Text(message).font(.subheadline).foregroundStyle(.secondary)
            HStack(spacing: 8) {
                Button("Try again", action: retry)
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(palette.onPrimary)
                    .padding(.horizontal, 18)
                    .frame(minHeight: 40)
                    .background(palette.primary, in: Capsule())
                Button("Edit link", action: edit)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 14)
                    .frame(minHeight: 40)
                    .background(Color.primary.opacity(0.08), in: Capsule())
            }
            .buttonStyle(.plain)
            .padding(.top, 6)
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .sourcesCard()
        .padding(.horizontal, 16)
        .padding(.top, 14)
        .accessibilityIdentifier("sources.add.error")
    }
}

/// "Already added · 2 installed. Pick more below."
struct SourcePickAddedBanner: View {
    let installed: Int

    var body: some View {
        Text(installed > 0 ? "Already added · \(installed) installed. Pick more below."
            : "Already added. Pick what to install below.")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.green)
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.green.opacity(0.14), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
    }
}
