import SwiftUI
import TranslationCore
import TranslationRuntime

/// Settings › Translation: the language and engine on top, one page per kind of content, then engines and storage.
struct TranslationSettingsView: View {
    enum Page: String, Identifiable, Hashable {
        case subtitles, books, manga, keys, onDevice
        var id: String {
            rawValue
        }
    }

    @Bindable var prefs: TranslationPreferences = .shared
    @State private var cacheSize: Int64 = 0
    @State private var page: Page?
    @State private var languages = OnDeviceLanguageList()
    @State private var center = DeviceModelCenter.shared
    @State private var confirmClear = false

    var body: some View {
        Form {
            Section {
                NavigationLink {
                    TranslationLanguagePicker(
                        title: "Translate into",
                        selection: $prefs.targetSetting,
                        allowsAppLanguage: true
                    )
                } label: {
                    LabeledContent("Translate into", value: TranslationLanguageNames.name(prefs.target))
                }
                Picker("Translate with", selection: $prefs.mode) {
                    ForEach(TranslationPreferences.Mode.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .accessibilityLabel("Translate with")
            } footer: {
                Text(engineLine)
            }
            .themedRows()

            Section("What to translate") {
                row(.subtitles, "captions.bubble.fill", .blue, "Subtitles", "Translated track in the player")
                row(
                    .books,
                    "book.fill",
                    .orange,
                    "Books",
                    "Show translation, original or both",
                    value: booksValue
                )
                row(.manga, "text.bubble.fill", .pink, "Manga & comics", "Lettering, colours and reading")
            }
            .themedRows()

            Section("Engines") {
                row(
                    .keys,
                    "key.fill",
                    .indigo,
                    "My AI keys",
                    "Claude, Gemini, OpenAI and more",
                    value: "\(TranslationKeysView.addedCount) added"
                )
                row(
                    .onDevice,
                    "iphone",
                    .green,
                    "On device",
                    "AI models and languages, offline",
                    value: onDeviceValue
                )
            }
            .themedRows()

            Section {
                Button { confirmClear = true } label: {
                    HStack(spacing: 12) {
                        icon("trash.fill", .red)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Clear translations").foregroundStyle(.red)
                            Text("\(Self.format(cacheSize)) of subtitles, chapters and pages")
                                .font(.footnote).foregroundStyle(.secondary)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } header: {
                Text("Storage")
            } footer: {
                Text("Nothing is translated until you ask, from the player, a book or a page.")
            }
            .themedRows()
        }
        .navigationTitle("Translation")
        .navigationDestination(item: $page) { page in
            switch page {
            case .subtitles: TranslationSubtitlesSettings(prefs: prefs)
            case .books: TranslationBooksSettings(prefs: prefs)
            case .manga: MangaSettingsView(prefs: prefs)
            case .keys: TranslationKeysView(prefs: prefs)
            case .onDevice: OnDeviceLanguagesView(list: languages, prefs: prefs)
            }
        }
        .confirmationDialog("Clear all translations?", isPresented: $confirmClear, titleVisibility: .visible) {
            Button("Clear translations", role: .destructive) {
                TranslationService.shared.cache.clear()
                refreshSize()
            }
        }
        .task {
            refreshSize()
            await languages.refresh()
        }
        #if DEBUG
        .onAppear {
            let arguments = ProcessInfo.processInfo.arguments
            if let i = arguments.firstIndex(of: "-uitest-translation-page"), arguments.indices.contains(i + 1) {
                page = Page(rawValue: arguments[i + 1])
            }
            // Simulator check: `-uitest-device-model gemma-3-1b` downloads it, uses it, translates two lines and
            // writes the result and the timings to Documents/device-translate-result.txt.
            if let i = arguments.firstIndex(of: "-uitest-device-model"), arguments.indices.contains(i + 1),
               let model = DeviceModels.model(arguments[i + 1]) {
                Task { await DeviceModelCheck.run(model) }
            }
        }
        #endif
    }

    private var engineLine: String {
        switch prefs.mode {
        case .online: "Free, with Google. Only the text you translate is sent."
        case .device: "Nothing leaves your iPhone. Quality depends on the language pair."
        case .key: "Uses your own key. Billed by your provider."
        }
    }

    /// "N · size": downloaded language packs and models, with the models' size.
    private var onDeviceValue: String? {
        guard languages.loaded else { return nil }
        let count = languages.downloadedCount + center.downloaded.count
        let bytes = center.downloadedBytes
        return bytes > 0 ? "\(count) · \(Self.format(bytes))" : "\(count)"
    }

    private var booksValue: String {
        switch prefs.booksShow {
        case "original": "Original"
        case "both": "Side by side"
        default: "Translated"
        }
    }

    private func icon(_ name: String, _ tint: Color) -> some View {
        Image(systemName: name)
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(.white)
            .frame(width: 30, height: 30)
            .background(tint, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            .accessibilityHidden(true)
    }

    private func row(
        _ target: Page, _ symbol: String, _ tint: Color, _ title: String, _ subtitle: String, value: String? = nil
    ) -> some View {
        Button { page = target } label: {
            HStack(spacing: 12) {
                icon(symbol, tint)
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).foregroundStyle(.primary)
                    Text(subtitle).font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                if let value {
                    Text(value).foregroundStyle(.secondary)
                }
                Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("translation.\(target.rawValue)")
    }

    private func refreshSize() {
        let cache = TranslationService.shared.cache
        Task.detached {
            let n = cache.size()
            await MainActor.run { cacheSize = n }
        }
    }

    static func format(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}

struct TranslationSubtitlesSettings: View {
    @Bindable var prefs: TranslationPreferences

    var body: some View {
        Form {
            Section {
                Toggle("Show the translated track when ready", isOn: $prefs.subtitlesSelectWhenReady)
                Toggle("Keep translated subtitles with downloads", isOn: $prefs.subtitlesSaveWithDownloads)
            }
            .themedRows()
        }
        .navigationTitle("Subtitles")
        .navigationBarTitleDisplayMode(.inline)
    }
}

struct TranslationBooksSettings: View {
    @Bindable var prefs: TranslationPreferences

    var body: some View {
        Form {
            Section {
                Picker("Show", selection: $prefs.booksShow) {
                    Text("Translated").tag("translated")
                    Text("Original").tag("original")
                    Text("Side by side").tag("both")
                }
                Stepper("Translate \(prefs.booksAhead) paragraphs ahead", value: $prefs.booksAhead, in: 1 ... 10)
            }
            .themedRows()
        }
        .navigationTitle("Books")
        .navigationBarTitleDisplayMode(.inline)
    }
}

#if DEBUG
    enum DeviceModelCheck {
        @MainActor
        static func run(_ model: DeviceModel) async {
            let center = DeviceModelCenter.shared
            let prefs = TranslationPreferences.shared
            let out = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
                .appendingPathComponent("device-translate-result.txt")
            var log = ""
            func note(_ line: String) {
                log += line + "\n"
                try? log.write(to: out, atomically: true, encoding: .utf8)
            }
            let t0 = Date()
            if center.state(of: model) != .downloaded {
                center.start(model)
                while center.state(of: model) != .downloaded {
                    if case let .failed(message) = center
                        .state(of: model) {
                        note("download failed: \(message)"); return
                    }
                    try? await Task.sleep(for: .seconds(1))
                }
            }
            note("download+verify: \(Int(Date().timeIntervalSince(t0))) s")
            center.use(model, prefs: prefs)
            prefs.targetSetting = "sr-Latn"
            guard case let .success(translator) = TranslationService.shared.translator(prefs) else {
                note("no translator")
                return
            }
            let t1 = Date()
            let outcome = await translator.translate(
                texts: ["Good morning! I did not expect to see you here.", "Let's go home before it rains."],
                source: "en", target: "sr-Latn", kind: .subtitles, bypassCache: true
            )
            note("translate: \(String(format: "%.1f", Date().timeIntervalSince(t1))) s")
            note("result: \(outcome.texts.map { $0 ?? "nil" })")
            note("failure: \(String(describing: outcome.failure))")
        }
    }
#endif
