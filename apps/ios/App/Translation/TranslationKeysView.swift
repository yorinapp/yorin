import SwiftUI
import TranslationCore

/// Settings › Translation › My AI keys: the keys you added first, then every provider with Add.
struct TranslationKeysView: View {
    @Bindable var prefs: TranslationPreferences = .shared
    @State private var editing: TranslationProviderEditor.Target?

    private var providers: [TranslationProvider] {
        TranslationProviders.all.filter { $0.mode == "key" }
    }

    /// A provider counts as added when it has a key, or needs none and is the one in use.
    private func isAdded(_ p: TranslationProvider) -> Bool {
        p.key == .none ? prefs.provider == p.id && prefs.mode == .key : TranslationKeys.has(p.id)
    }

    static var addedCount: Int {
        TranslationProviders.all.filter { $0.mode == "key" && TranslationKeys.has($0.id) }.count
    }

    var body: some View {
        let added = providers.filter(isAdded)
        let rest = providers.filter { !isAdded($0) }
        List {
            Section {
                Text(
                    "Use your own key: translations follow the story better. Keys stay on this device, never in backups or sync."
                )
                .font(.subheadline).foregroundStyle(.secondary)
                .listRowBackground(Color.clear)
                .listRowInsets(.init(top: 4, leading: 20, bottom: 4, trailing: 20))
            }
            if !added.isEmpty {
                Section("Added") {
                    ForEach(added, id: \.id) { p in
                        Button { editing = .init(provider: p.id) } label: {
                            HStack(spacing: 12) {
                                tile(p)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(p.name).foregroundStyle(.primary)
                                    Text(detail(p)).font(.footnote).foregroundStyle(.secondary)
                                }
                                Spacer()
                                Label("Added", systemImage: "checkmark")
                                    .font(.subheadline.weight(.medium)).foregroundStyle(.green)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                    }
                }
                .themedRows()
            }
            Section {
                ForEach(rest, id: \.id) { p in
                    Button { editing = .init(provider: p.id) } label: {
                        HStack(spacing: 12) {
                            tile(p)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(p.name).foregroundStyle(.primary)
                                Text(blurb(p)).font(.footnote).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Text("Add").font(.subheadline.weight(.semibold))
                                .padding(.horizontal, 14).padding(.vertical, 6)
                                .background(Color.accentColor.opacity(0.14), in: Capsule())
                                .foregroundStyle(Color.accentColor)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            } header: {
                Text("Add a key")
            } footer: {
                Text("Provider logos from Simple Icons, CC0; trademarks belong to their owners.")
                    .frame(maxWidth: .infinity, alignment: .center).multilineTextAlignment(.center)
                    .padding(.top, 8)
            }
            .themedRows()
        }
        .navigationTitle("My AI keys")
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editing) { target in
            NavigationStack { TranslationProviderEditor(target: target) }
        }
    }

    /// The provider's logo as one colour on the tile, or its first letter when Simple Icons has none (OpenAI, Groq,
    /// Other).
    private func tile(_ p: TranslationProvider) -> some View {
        ProviderTile(provider: p)
    }

    private func detail(_ p: TranslationProvider) -> String {
        let model = prefs.provider == p.id && !prefs.model.isEmpty ? prefs.model : p.defaultModel
        if p.key == .none {
            return model.isEmpty ? "No key needed" : model
        }
        let masked = TranslationKeys.masked(p.id) ?? ""
        return model.isEmpty ? masked : "\(masked) · \(model)"
    }

    private func blurb(_ p: TranslationProvider) -> String {
        switch p.id {
        case "ollama", "lmstudio": "A model on your computer, no key needed"
        case "custom": "Any OpenAI-compatible server"
        case "openrouter": "Many models, one key" + (p.freeTier ? ", some free" : "")
        default: p.freeTier ? "Has a free tier" : "Your own key"
        }
    }
}

/// The tile at the start of a provider row and in the key editor's header.
struct ProviderTile: View {
    let provider: TranslationProvider
    var size: CGFloat = 36

    /// Brand colours from Simple Icons; near-black brands use the label colour so they stay visible in dark mode.
    private static let brand: [String: Color?] = [
        "anthropic": Color(red: 0.851, green: 0.467, blue: 0.341),
        "gemini": Color(red: 0.557, green: 0.459, blue: 0.698),
        "deepseek": Color(red: 0.341, green: 0.525, blue: 0.996),
        "openrouter": Color(red: 0.580, green: 0.639, blue: 0.722),
        "deepl": nil, "ollama": nil, "lmstudio": nil,
    ]

    var body: some View {
        Group {
            if let colour = Self.brand[provider.id] {
                Image("ProviderLogos/\(provider.id)")
                    .resizable().scaledToFit()
                    .padding(size * 0.22)
                    .foregroundStyle(colour ?? Color.primary)
            } else {
                Text(String(provider.name.first(where: \.isLetter) ?? "?"))
                    .font(.subheadline.weight(.bold))
                    .foregroundStyle(.primary)
            }
        }
        .frame(width: size, height: size)
        .background(Color.primary.opacity(0.1), in: RoundedRectangle(cornerRadius: size * 0.28, style: .continuous))
        .accessibilityHidden(true)
    }
}
