import SwiftUI
import TranslationCore
import TranslationRuntime

/// A language list with search, for "Translate into" and "From".
struct TranslationLanguagePicker: View {
    let title: String
    @Binding var selection: String
    var allowsDetect = false
    /// `""` as "App language (X)" (the setting's own value).
    var allowsAppLanguage = false

    @Environment(\.dismiss) private var dismiss
    @State private var query = ""

    private var languages: [TranslationLanguage] {
        let all = TranslationLanguages.all
        guard !query.isEmpty else { return all }
        return all.filter {
            TranslationLanguageNames.name($0.code).localizedCaseInsensitiveContains(query)
                || $0.name.localizedCaseInsensitiveContains(query)
        }
    }

    var body: some View {
        List {
            if query.isEmpty {
                if allowsDetect {
                    row("Detect", code: TranslationLanguages.auto)
                }
                if allowsAppLanguage {
                    row("App language (\(TranslationLanguageNames.name(TranslationPreferences.appTarget)))", code: "")
                }
            }
            ForEach(languages, id: \.code) { language in
                row(TranslationLanguageNames.name(language.code), code: language.code)
            }
        }
        .searchable(text: $query)
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
    }

    private func row(_ name: String, code: String) -> some View {
        Button {
            selection = code
            dismiss()
        } label: {
            HStack {
                Text(name).foregroundStyle(.primary)
                Spacer()
                if selection == code {
                    Image(systemName: "checkmark").foregroundStyle(Color.accentColor)
                }
            }
        }
    }
}

/// From ⇄ To, "Translate with" and the engine row: the top of every Translate sheet (the boards' "Translate with"
/// control), in plain rows so it sits in a scroll view on the player's dark glass or in a normal sheet. It edits the
/// stored defaults.
struct TranslationOptionsCard: View {
    @Bindable var prefs: TranslationPreferences = .shared
    @State private var editing: TranslationProviderEditor.Target?
    @State private var status: OnDeviceStatus?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .bottom, spacing: 8) {
                languageMenu("From", selection: $prefs.source, detect: true)
                Button(action: swap) {
                    Image(systemName: "arrow.left.arrow.right").font(.body.weight(.semibold))
                        .frame(width: 36, height: 44)
                }
                .buttonStyle(.plain)
                .disabled(prefs.source == TranslationLanguages.auto)
                .accessibilityLabel("Swap languages")
                languageMenu("To", selection: $prefs.targetSetting, detect: false)
            }
            Text("Translate with").font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Picker("Translate with", selection: $prefs.mode) {
                ForEach(TranslationPreferences.Mode.allCases) { Text($0.title).tag($0) }
            }
            .pickerStyle(.segmented)
            engineRow
            footer
        }
        .sheet(item: $editing) { target in
            NavigationStack { TranslationProviderEditor(target: target) }
        }
        .task(id: statusKey) { await refreshStatus() }
    }

    private var statusKey: String {
        "\(prefs.mode.rawValue)|\(prefs.source)|\(prefs.target)|\(prefs.deviceModel)"
    }

    private func languageMenu(_ title: String, selection: Binding<String>, detect: Bool) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title).font(.caption.weight(.semibold)).foregroundStyle(.secondary).textCase(.uppercase)
            Menu {
                Picker(title, selection: selection) {
                    if detect {
                        Text("Detect").tag(TranslationLanguages.auto)
                    }
                    if !detect {
                        Text("App language (\(TranslationLanguageNames.name(TranslationPreferences.appTarget)))")
                            .tag("")
                    }
                    ForEach(TranslationLanguages.all, id: \.code) {
                        Text(TranslationLanguageNames.name($0.code)).tag($0.code)
                    }
                }
            } label: {
                HStack {
                    Text(detect ? TranslationLanguageNames.name(selection.wrappedValue)
                        : TranslationLanguageNames.name(prefs.target))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Image(systemName: "chevron.up.chevron.down").font(.caption2)
                }
                .padding(.horizontal, 12)
                .frame(height: 44)
                .frame(maxWidth: .infinity)
                .background(Color.primary.opacity(0.08), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            }
            .accessibilityIdentifier("translate.\(title.lowercased())")
        }
    }

    private func swap() {
        let old = prefs.source
        guard old != TranslationLanguages.auto else { return }
        prefs.source = prefs.target
        prefs.targetSetting = old
    }

    private func refreshStatus() async {
        guard prefs.mode == .device else { status = nil; return }
        status = await OnDeviceEngine.status(source: prefs.source, target: prefs.target, deviceModel: prefs.deviceModel)
    }

    private func row(_ title: String, _ detail: String, action: String? = nil, run: (() -> Void)? = nil) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            if let action, let run {
                Button(action, action: run).font(.subheadline.weight(.semibold))
            }
        }
        .padding(12)
        .background(Color.primary.opacity(0.06), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
    }

    @ViewBuilder private var engineRow: some View {
        let summary = TranslationService.shared.engineSummary(prefs)
        switch prefs.mode {
        case .online:
            row(summary.title, summary.detail)
        case .device:
            Picker("Engine", selection: $prefs.deviceModel) {
                Text("Apple Translation").tag("")
                Text("Apple Intelligence").tag(TranslationPreferences.appleIntelligenceModel)
                ForEach(DeviceModelCenter.shared.downloaded) { Text($0.name).tag($0.id) }
            }
            .pickerStyle(.menu)
            if let status {
                row(summary.title, status.label)
            } else {
                row(summary.title, summary.detail)
            }
        case .key:
            if let preset = prefs.providerPreset, TranslationKeys.has(preset.id) || preset.key != .required {
                row(summary.title, summary.detail, action: "Change") { editing = .init(provider: preset.id) }
            } else {
                row("No key yet", "Add one from your provider to use your own AI.", action: "Add a key") {
                    editing = .init(provider: prefs.provider)
                }
            }
        }
    }

    private var footer: some View {
        Group {
            switch prefs.mode {
            case .online: Text("Free, no key. Quality is good for most languages.")
            case .device: Text("Nothing leaves your iPhone. Quality depends on the language pair.")
            case .key: Text(
                    "Free options: a Gemini or Groq key from their sites, or a model on your computer with Ollama or LM Studio."
                )
            }
        }
        .font(.footnote)
        .foregroundStyle(.secondary)
    }
}

/// A provider's key, model and address, opened from "Change" and from Settings › Translation.
struct TranslationProviderEditor: View {
    struct Target: Identifiable {
        var provider: String
        var id: String {
            provider
        }
    }

    @State var target: Target
    @Bindable private var prefs = TranslationPreferences.shared
    @State private var provider: String
    @State private var key = ""
    @State private var model = ""
    @State private var baseURL = ""
    @State private var models: [String] = []
    @State private var loading = false
    @State private var loadError: String?
    @Environment(\.dismiss) private var dismiss

    init(target: Target) {
        _target = State(initialValue: target)
        _provider = State(initialValue: target.provider)
    }

    private var preset: TranslationProvider {
        TranslationProviders.provider(provider) ?? TranslationProviders.all[1]
    }

    var body: some View {
        Form {
            Section {
                HStack(spacing: 12) {
                    ProviderTile(provider: preset, size: 44)
                    Text(preset.name).font(.headline)
                }
                .listRowBackground(Color.clear)
                Picker("Provider", selection: $provider) {
                    ForEach(TranslationProviders.all.filter { $0.mode == "key" }, id: \.id) { Text($0.name).tag($0.id) }
                }
                .onChange(of: provider) { _, _ in load() }
            } footer: {
                if let url = preset.keyURL, let link = URL(string: url) {
                    Link("Get a key", destination: link)
                }
            }
            if preset.key != .none {
                Section {
                    SecureField(preset.key == .optional ? "Key (optional)" : "Key", text: $key)
                        .textContentType(.password)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if let masked = TranslationKeys.masked(provider) {
                        LabeledContent("Saved key", value: masked)
                        Button("Remove key", role: .destructive) {
                            TranslationKeys.set("", for: provider)
                            key = ""
                        }
                    }
                } header: {
                    Text("Key")
                } footer: {
                    Text("Keys stay in the Keychain on this iPhone. They are never in backups or synced.")
                }
            }
            if preset.baseURLEditable {
                Section {
                    TextField("http://localhost:11434/v1", text: $baseURL)
                        .keyboardType(.URL)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                } header: {
                    Text("Address")
                } footer: {
                    Text("An OpenAI-compatible address, such as one on your computer.")
                }
            }
            if preset.family != .deepl {
                Section {
                    TextField(preset.defaultModel.isEmpty ? "Model" : preset.defaultModel, text: $model)
                        .autocorrectionDisabled()
                        .textInputAutocapitalization(.never)
                    if preset.modelsPath != nil {
                        Button {
                            Task { await fetchModels() }
                        } label: {
                            if loading {
                                ProgressView()
                            } else {
                                Text("List the provider's models")
                            }
                        }
                        .disabled(loading)
                        if !models.isEmpty {
                            Picker("Models", selection: $model) {
                                Text("Default").tag("")
                                ForEach(models, id: \.self) { Text($0).tag($0) }
                            }
                        }
                        if let loadError {
                            Text(loadError).font(.footnote).foregroundStyle(.red)
                        }
                    }
                } header: {
                    Text("Model")
                }
            }
            Section {
                Button("Use \(preset.name)") { save(); dismiss() }
                    .fontWeight(.semibold)
            }
        }
        .navigationTitle(preset.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
        .onAppear(perform: load)
    }

    private func load() {
        key = ""
        models = []
        loadError = nil
        model = provider == prefs.provider ? prefs.model : ""
        baseURL = provider == prefs.provider ? prefs.baseURL : ""
    }

    private func save() {
        if !key.trimmingCharacters(in: .whitespaces).isEmpty {
            TranslationKeys.set(key, for: provider)
        }
        prefs.provider = provider
        prefs.model = model.trimmingCharacters(in: .whitespaces)
        prefs.baseURL = baseURL.trimmingCharacters(in: .whitespaces)
        prefs.mode = .key
    }

    private func fetchModels() async {
        loading = true
        loadError = nil
        defer { loading = false }
        let typed = key.trimmingCharacters(in: .whitespaces)
        do {
            models = try await TranslationModelList.fetch(
                provider: preset, baseURL: baseURL, key: typed.isEmpty ? TranslationKeys.key(for: provider) : typed
            )
            if models.isEmpty {
                loadError = "The provider listed no models."
            }
        } catch let e as TranslationError {
            loadError = e.message
        } catch {
            loadError = error.localizedDescription
        }
    }
}
