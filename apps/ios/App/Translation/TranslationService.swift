import Foundation
import Observation
import TranslationCore
import TranslationRuntime

/// The one place that turns the stored choice (Online, On device, My AI key) into a `Translator`, and owns the disk
/// cache. Subtitles, books and manga pages all come through here.
@MainActor
final class TranslationService {
    static let shared = TranslationService()

    let cache: TranslationDiskCache

    init() {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
        cache = TranslationDiskCache(directory: caches.appendingPathComponent("Translation", isDirectory: true))
    }

    /// A backend for the stored settings, or the reason there is none.
    func backend(_ prefs: TranslationPreferences = .shared) -> Result<any TranslationBackend, TranslationError> {
        switch prefs.mode {
        case .online:
            return .success(TranslationBackends.online())
        case .device:
            if let local = DeviceModelCenter.shared.backend(forModelID: prefs.deviceModel) {
                return .success(local)
            }
            if DeviceModels.model(prefs.deviceModel) != nil {
                return .failure(.unsupported("The AI model isn't downloaded. Settings › Translation › On device."))
            }
            return .success(OnDeviceEngine.backend(deviceModel: prefs.deviceModel))
        case .key:
            guard let preset = prefs.providerPreset
            else { return .failure(.unsupported("Pick a provider in Settings.")) }
            let key = TranslationKeys.key(for: preset.id)
            if preset.key == .required, key.isEmpty {
                return .failure(.needsKey)
            }
            guard let b = TranslationBackends.provider(
                id: preset.id,
                baseURL: prefs.baseURL,
                model: prefs.model,
                key: key
            ) else {
                return .failure(.unsupported("This provider can't translate."))
            }
            #if DEBUG
                if ProcessInfo.processInfo.arguments.contains("-uitest-translate-batch2") {
                    return .success(SmallBatchBackend(base: b))
                }
            #endif
            return .success(b)
        }
    }

    func translator(_ prefs: TranslationPreferences = .shared) -> Result<Translator, TranslationError> {
        backend(prefs).map { Translator(backend: $0, cache: cache) }
    }

    /// One line for the sheet's engine row: what is used and where the text goes.
    func engineSummary(_ prefs: TranslationPreferences = .shared) -> (title: String, detail: String) {
        switch prefs.mode {
        case .online:
            return ("Google (free)", "The text goes to Google; nothing else.")
        case .device:
            if let model = DeviceModels.model(prefs.deviceModel) {
                return (model.name, "Runs on this iPhone. Nothing leaves it.")
            }
            if prefs.deviceModel == TranslationPreferences.appleIntelligenceModel {
                return ("Apple Intelligence", "Runs on this iPhone. Nothing leaves it.")
            }
            return ("Apple Translation", "Runs on this iPhone. Languages download once.")
        case .key:
            let name = prefs.providerPreset?.name ?? "Provider"
            let masked = TranslationKeys.masked(prefs.provider).map { "Key \($0) · " } ?? ""
            return (name, masked + "Billed by your provider.")
        }
    }

    static func sentence(_ error: TranslationError) -> String {
        switch error {
        case .needsKey: "Add your key in Settings › Translation."
        default: error.message
        }
    }
}

/// A language name for lists: the app-language name when the system knows one, else the table's English name.
enum TranslationLanguageNames {
    static func name(_ code: String) -> String {
        if code == TranslationLanguages.auto {
            return "Detect"
        }
        guard let l = TranslationLanguages.language(code) else { return code }
        return Locale.current.localizedString(forIdentifier: code)
            .map { $0.prefix(1).uppercased() + $0.dropFirst() } ?? l.name
    }
}

#if DEBUG
    /// Simulator check: two lines per request, so a failing request leaves a partial result.
    struct SmallBatchBackend: TranslationBackend {
        let base: any TranslationBackend
        var engineID: String {
            base.engineID
        }

        var model: String {
            base.model
        }

        var batchOptions: TranslationBatchOptions {
            TranslationBatchOptions(maxChars: 6000, maxSegments: 2, contextLines: 0, separatorCost: 0)
        }

        var parallelism: Int {
            1
        }

        func translate(_ job: TranslationJob) async throws -> [String] {
            try await base.translate(job)
        }
    }
#endif
