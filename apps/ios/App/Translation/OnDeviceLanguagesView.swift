import SwiftUI
import TranslationCore
import TranslationRuntime
#if canImport(Translation)
    import Translation
#endif

/// The language packs Apple Translation can hold, with their state. English is the other side of every pair, so a
/// pack is "downloaded" when `language → English` is installed.
@MainActor
@Observable
final class OnDeviceLanguageList {
    enum State: Equatable {
        case downloaded, available, downloading
    }

    struct Entry: Identifiable, Equatable {
        let code: String
        let name: String
        var state: State
        var id: String {
            code
        }
    }

    private(set) var entries: [Entry] = []
    private(set) var loaded = false

    var downloadedCount: Int {
        entries.filter { $0.state == .downloaded }.count
    }

    func refresh() async {
        var seen = Set<String>()
        var list: [Entry] = []
        for language in TranslationLanguages.all {
            let base = TranslationLanguages.baseCode(language.code)
            guard base != "en", seen.insert(language.code).inserted else { continue }
            let status = await OnDeviceEngine.appleTranslationStatus(source: language.code, target: "en")
            guard status == .ready || status == .needsDownload else { continue }
            let was = entries.first { $0.code == language.code }?.state
            let state: State = status == .ready ? .downloaded : (was == .downloading ? .downloading : .available)
            list.append(.init(code: language.code, name: TranslationLanguageNames.name(language.code), state: state))
        }
        entries = list
        loaded = true
    }

    func mark(_ code: String, _ state: State) {
        if let i = entries.firstIndex(where: { $0.code == code }) {
            entries[i].state = state
        }
    }
}

/// Settings › Translation › On device: AI models to download, then the system's language packs.
struct OnDeviceLanguagesView: View {
    @Bindable var list: OnDeviceLanguageList
    @Bindable var prefs: TranslationPreferences = .shared
    @State private var center = DeviceModelCenter.shared
    @State private var request: String?
    @State private var failure: String?
    @State private var cellularAsk: DeviceModel?
    @State private var deleteAsk: DeviceModel?

    var body: some View {
        List {
            Section {
                Text("Downloaded languages and models work without internet. Nothing leaves this iPhone.")
                    .font(.subheadline).foregroundStyle(.secondary)
                    .listRowBackground(Color.clear)
                    .listRowInsets(.init(top: 4, leading: 20, bottom: 4, trailing: 20))
            }
            Section {
                ForEach(DeviceModels.all) { model in
                    modelRow(model)
                }
            } header: {
                Text("AI model: best quality offline")
            } footer: {
                Text(modelFooter)
            }
            .themedRows()
            Section {
                if !list.loaded {
                    HStack { Spacer(); ProgressView(); Spacer() }
                }
                if list.loaded, list.entries.isEmpty {
                    Text("No language packs are available on this device.").foregroundStyle(.secondary)
                }
                ForEach(list.entries) { entry in
                    row(entry)
                }
            } header: {
                Text("Languages: quick, small")
            } footer: {
                VStack(alignment: .leading, spacing: 6) {
                    if let failure {
                        Text(failure).foregroundStyle(.red)
                    }
                    Text("Apple keeps these. To remove one: Settings › Apps › Translate › Downloaded Languages.")
                }
            }
            .themedRows()
        }
        .navigationTitle("On device")
        .navigationBarTitleDisplayMode(.inline)
        .task { await list.refresh() }
        .confirmationDialog(
            "Download over cellular?", isPresented: .init(
                get: { cellularAsk != nil },
                set: {
                    if !$0 {
                        cellularAsk = nil
                    }
                }
            ),
            titleVisibility: .visible, presenting: cellularAsk
        ) { model in
            Button("Download \(Self.size(model.bytes))") { center.start(model) }
        } message: { model in
            Text("\(model.name) is \(Self.size(model.bytes)). You are not on Wi-Fi.")
        }
        .confirmationDialog(
            "Delete this model?", isPresented: .init(
                get: { deleteAsk != nil },
                set: {
                    if !$0 {
                        deleteAsk = nil
                    }
                }
            ),
            titleVisibility: .visible, presenting: deleteAsk
        ) { model in
            Button("Delete \(model.name)", role: .destructive) { center.delete(model, prefs: prefs) }
        } message: { model in
            Text("This frees \(Self.size(model.bytes)). You can download it again later.")
        }
        .languageDownloadHost(request: $request) { code, error in
            list.mark(code, error == nil ? .downloaded : .available)
            failure = error
            Task { await list.refresh() }
        }
    }

    static func size(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file).replacingOccurrences(
            of: " ",
            with: "\u{00A0}"
        )
    }

    private var modelFooter: String {
        "Bigger models translate better and need more memory: about 1.5 GB for the 1B and 1.7B models while translating."
    }

    private func tile(_ letter: String, active: Bool) -> some View {
        Text(letter)
            .font(.subheadline.weight(.bold))
            .frame(width: 36, height: 36)
            .background(
                Color.accentColor.opacity(active ? 0.22 : 0.12),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous)
            )
            .foregroundStyle(Color.accentColor)
            .accessibilityHidden(true)
    }

    private func pill(_ title: String, prominent: Bool = false) -> some View {
        Text(title).font(.subheadline.weight(.semibold))
            .padding(.horizontal, 12).padding(.vertical, 6)
            .background(Color.accentColor.opacity(prominent ? 0.22 : 0.14), in: Capsule())
            .foregroundStyle(Color.accentColor)
    }

    @ViewBuilder
    private func modelRow(_ model: DeviceModel) -> some View {
        let state = center.state(of: model)
        let supported = DeviceModelCenter.isSupported(model)
        let inUse = prefs.mode == .device && prefs.deviceModel == model.id
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 12) {
                tile(model.tileLetter, active: inUse)
                VStack(alignment: .leading, spacing: 2) {
                    Text(model.name)
                    Text(supported ? "\(model.blurb) · \(Self.size(model.bytes))" :
                        "Needs a device with \(model.iosMinMemoryGB) GB of memory")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Spacer()
                modelAction(model, state: state, supported: supported, inUse: inUse)
                if state == .downloaded {
                    Button { deleteAsk = model } label: {
                        Image(systemName: "trash").font(.subheadline)
                    }
                    .buttonStyle(.borderless)
                    .foregroundStyle(.red)
                    .accessibilityLabel("Delete \(model.name)")
                    .accessibilityIdentifier("translation.model.\(model.id).delete")
                }
            }
            if case let .downloading(done) = state {
                ProgressView(value: Double(min(done, model.bytes)), total: Double(model.bytes))
                Text("Downloading \(model.name)\n\(Self.size(done)) of \(Self.size(model.bytes))")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if case let .failed(message) = state {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("translation.model.\(model.id)")
        .swipeActions(edge: .trailing) {
            if state == .downloaded {
                Button("Delete", role: .destructive) { center.delete(model, prefs: prefs) }
            }
        }
        .contextMenu {
            if state == .downloaded {
                Button("Delete", role: .destructive) { center.delete(model, prefs: prefs) }
            }
        }
    }

    @ViewBuilder
    private func modelAction(
        _ model: DeviceModel,
        state: DeviceModelCenter.State,
        supported: Bool,
        inUse: Bool
    ) -> some View {
        if supported {
            switch state {
            case .notDownloaded:
                Button { download(model) } label: { pill("Download") }.buttonStyle(.plain)
            case .failed:
                Button { download(model) } label: { pill("Retry") }.buttonStyle(.plain)
            case .downloading:
                Button { center.cancel(model) } label: { pill("Cancel") }.buttonStyle(.plain)
            case .downloaded:
                if inUse {
                    Label("In use", systemImage: "checkmark").font(.subheadline.weight(.medium)).foregroundStyle(.green)
                } else {
                    Button { center.use(model, prefs: prefs) } label: { pill("Use") }.buttonStyle(.plain)
                }
            }
        }
    }

    private func download(_ model: DeviceModel) {
        if center.onCellular {
            cellularAsk = model
        } else {
            center.start(model)
        }
    }

    private func row(_ entry: OnDeviceLanguageList.Entry) -> some View {
        HStack(spacing: 12) {
            Text(entry.code.prefix(2).uppercased())
                .font(.caption.weight(.bold))
                .frame(width: 36, height: 36)
                .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .foregroundStyle(Color.accentColor)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(entry.name)
                Text(entry.state == .downloaded ? "Downloaded" : entry
                    .state == .downloading ? "Downloading…" : "Not downloaded")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Spacer()
            switch entry.state {
            case .downloaded:
                Image(systemName: "checkmark").foregroundStyle(.green).accessibilityLabel("Downloaded")
            case .downloading:
                ProgressView()
            case .available:
                Button {
                    failure = nil
                    list.mark(entry.code, .downloading)
                    request = entry.code
                } label: {
                    Text("Download").font(.subheadline.weight(.semibold))
                        .padding(.horizontal, 12).padding(.vertical, 6)
                        .background(Color.accentColor.opacity(0.14), in: Capsule())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentColor)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension View {
    /// Starts the system's download of a language pack (`code` ⇄ English) when `request` is set, then calls `done`
    /// with the code and an error message, if any.
    @ViewBuilder
    func languageDownloadHost(
        request: Binding<String?>, done: @escaping (String, String?) -> Void
    ) -> some View {
        #if canImport(Translation)
            if #available(iOS 18.0, *) {
                modifier(LanguageDownloadHost(request: request, done: done))
            } else {
                self
            }
        #else
            self
        #endif
    }
}

#if canImport(Translation)
    @available(iOS 18.0, *)
    private struct LanguageDownloadHost: ViewModifier {
        @Binding var request: String?
        let done: (String, String?) -> Void
        @State private var configuration: TranslationSession.Configuration?
        @State private var code: String?

        private nonisolated static func download(_ box: SessionBox) async -> String? {
            do {
                try await box.session.prepareTranslation()
                return nil
            } catch {
                return error.localizedDescription
            }
        }

        func body(content: Content) -> some View {
            content
                .translationTask(configuration) { session in
                    let failure = await Self.download(SessionBox(session: session))
                    if let finished = code {
                        done(finished, failure)
                    }
                    request = nil
                }
                .onChange(of: request) { _, new in
                    guard let new else { return }
                    code = new
                    let config = TranslationSession.Configuration(
                        source: Locale.Language(identifier: TranslationLanguages.baseCode(new)),
                        target: Locale.Language(identifier: "en")
                    )
                    if configuration == config {
                        configuration?.invalidate()
                    } else {
                        configuration = config
                    }
                }
        }
    }
#endif
