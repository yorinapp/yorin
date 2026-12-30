import MangaCore
import SwiftUI

/// Settings › Source languages (board sc-i-languages): your languages in order, how a multi-language source opens,
/// "Show every language", and the languages to add with how many sources each has.
struct SourceLanguagesView: View {
    /// Shown in a sheet: adds a Done button.
    var inSheet = false

    @Environment(AppModel.self) private var app
    @Environment(AppPreferences.self) private var preferences
    @Environment(\.palette) private var palette
    @Environment(\.dismiss) private var dismiss
    @State private var query = ""
    @State private var editing = EditMode.inactive
    private let model = SourcesPageModel.shared

    /// `all` is not a language of yours: multi-language sources always show.
    private var mine: [String] {
        preferences.languageOrder.filter { SourceLanguageGroups.code($0) != "all" }
    }

    /// Sources offered per language code, one per source.
    private var counts: [String: Int] {
        var counts: [String: Int] = [:]
        for item in model.available {
            for code in Set(item.languages.map(SourceLanguageGroups.code)) where code != "all" {
                counts[code, default: 0] += 1
            }
        }
        return counts
    }

    private var others: [String] {
        let chosen = Set(mine.map(SourceLanguageGroups.code))
        var seen = Set<String>()
        let offered = model.available.flatMap(\.languages) + ExtensionSettingsView.commonLanguages
        let codes = offered.filter {
            let code = SourceLanguageGroups.code($0)
            return code != "all" && code != "other" && !chosen.contains(code) && seen.insert(code).inserted
        }
        let text = query.trimmingCharacters(in: .whitespaces)
        return SourceSections.sortedLanguages(codes).filter {
            text.isEmpty || SourceSections.languageName($0).localizedCaseInsensitiveContains(text)
        }
    }

    var body: some View {
        @Bindable var preferences = preferences
        let counts = counts
        List {
            Section {
                Text("Browse, search and every Add repo screen show only these languages, for all kinds of sources "
                    + "and repos, on this device and your others.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 0, leading: 16, bottom: 0, trailing: 16))
            }
            Section {
                ForEach(mine, id: \.self) { code in
                    HStack {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(SourceSections.languageName(code))
                            if code == mine.first {
                                Text("Opens first").font(.caption).foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        if !editing.isEditing {
                            Image(systemName: "line.3.horizontal")
                                .foregroundStyle(.secondary)
                                .accessibilityHidden(true)
                        }
                    }
                }
                .onMove(perform: move)
                .onDelete { offsets in
                    let removed = Set(offsets.map { mine[$0] })
                    preferences.languageOrder.removeAll(where: removed.contains)
                }
            } header: {
                HStack {
                    Text("Your languages")
                    Spacer()
                    Button(editing.isEditing ? "Done" : "Edit") {
                        withAnimation { editing = editing.isEditing ? .inactive : .active }
                    }
                    .font(.footnote.weight(.semibold))
                    .textCase(nil)
                }
            }
            .themedRows()
            Section("Multi-language sources") {
                LabeledContent("Open in", value: "First of mine")
                Toggle(isOn: $preferences.showEveryLanguage) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text("Show every language")
                        Text("Off: one row per source").font(.caption).foregroundStyle(.secondary)
                    }
                }
                .tint(palette.primary)
                .accessibilityIdentifier("sources.languages.showEvery")
            }
            .themedRows()
            Section("Add a language") {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                    TextField("Search languages", text: $query)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                }
                ForEach(others, id: \.self) { code in
                    Toggle(isOn: Binding(get: { false }, set: {
                        if $0 {
                            withAnimation { add(code) }
                        }
                    })) {
                        VStack(alignment: .leading, spacing: 1) {
                            Text(SourceSections.languageName(code))
                            if let count = counts[SourceLanguageGroups.code(code)] {
                                Text("\(count) source\(count == 1 ? "" : "s")")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                        }
                    }
                    .tint(palette.primary)
                }
            }
            .themedRows()
        }
        .environment(\.editMode, $editing)
        .scrollDismissesKeyboard(.interactively)
        .themedBackground()
        .navigationTitle("Source languages")
        .toolbar {
            if inSheet {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .task {
            if !model.loadedOnce {
                await model.load(app: app, preferences: preferences)
            }
        }
    }

    private func add(_ code: String) {
        preferences.languageOrder.append(code)
    }

    private func move(from source: IndexSet, to destination: Int) {
        var order = mine
        order.move(fromOffsets: source, toOffset: destination)
        // `all` keeps its place at the end.
        preferences.languageOrder = order + preferences.languageOrder.filter { SourceLanguageGroups.code($0) == "all" }
    }
}
