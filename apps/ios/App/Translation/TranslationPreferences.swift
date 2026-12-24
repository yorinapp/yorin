import Foundation
import MangaData
import Observation
import TranslationCore

/// The translation settings, stored in `UserDefaults` under the contract's `translation.*` backup keys
/// (`contracts/fixtures/translation/backup-keys.json`). API keys are not here: they live in `TranslationKeys`.
@MainActor
@Observable
final class TranslationPreferences {
    static let shared = TranslationPreferences()

    enum Mode: String, CaseIterable, Identifiable {
        case online, device, key
        var id: String {
            rawValue
        }

        var title: String {
            switch self {
            case .online: "Online"
            case .device: "On device"
            case .key: "My AI key"
            }
        }
    }

    /// Where the "Apple Intelligence" on-device model is chosen in `deviceModel`.
    nonisolated static let appleIntelligenceModel = "apple-intelligence"

    private let defaults: UserDefaults

    var mode: Mode {
        didSet { save(mode.rawValue, "translation.mode") }
    }

    var source: String {
        didSet { save(source, "translation.source") }
    }

    /// `""` follows the app language.
    var targetSetting: String {
        didSet { save(targetSetting, "translation.target") }
    }

    var provider: String {
        didSet { save(provider, "translation.provider") }
    }

    var model: String {
        didSet { save(model, "translation.model") }
    }

    var baseURL: String {
        didSet { save(baseURL, "translation.baseUrl") }
    }

    var deviceModel: String {
        didSet { save(deviceModel, "translation.deviceModel") }
    }

    var subtitlesSelectWhenReady: Bool {
        didSet { save(subtitlesSelectWhenReady, "translation.subtitles.selectWhenReady") }
    }

    var subtitlesSaveWithDownloads: Bool {
        didSet { save(
            subtitlesSaveWithDownloads,
            "translation.subtitles.saveWithDownloads"
        ) }
    }

    var booksShow: String {
        didSet { save(booksShow, "translation.books.show") }
    }

    var booksAhead: Int {
        didSet { save(Int64(booksAhead), "translation.books.ahead") }
    }

    var mangaOCR: String {
        didSet { save(mangaOCR, "translation.manga.ocr") }
    }

    var mangaMinConfidence: Double {
        didSet { save(mangaMinConfidence, "translation.manga.minConfidence") }
    }

    var mangaFont: String {
        didSet { save(mangaFont, "translation.manga.font") }
    }

    var mangaTextCase: String {
        didSet { save(mangaTextCase, "translation.manga.textCase") }
    }

    var mangaAhead: Int {
        didSet { save(Int64(mangaAhead), "translation.manga.ahead") }
    }

    var mangaShowOriginal: Bool {
        didSet { save(mangaShowOriginal, "translation.manga.showOriginal") }
    }

    /// Not backed up: the blur over a page until it is translated.
    var mangaBlur: Bool {
        didSet { defaults.set(mangaBlur, forKey: "translation.manga.blur") }
    }

    /// Not backed up: the lettering size choice (`fit`, or a fixed size in points).
    var mangaSize: Int {
        didSet { defaults.set(mangaSize, forKey: "translation.manga.size") }
    }

    /// Not backed up: `page` letters in the original's colours and outline, `plain` in black or white.
    var mangaColors: String {
        didSet { defaults.set(mangaColors, forKey: "translation.manga.colors") }
    }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        func string(_ key: String) -> String {
            normalized(key, defaults.object(forKey: key).flatMap(Self.value)) ?? Self.defaultString(key)
        }
        func normalized(_ key: String, _ v: TranslationSettingValue?) -> String? {
            guard let v, case let .string(s)? = TranslationSettings.normalize(
                key: key,
                value: v,
                current: .string(Self.defaultString(key))
            ) else { return nil }
            return s
        }
        mode = Mode(rawValue: string("translation.mode")) ?? .online
        source = string("translation.source")
        targetSetting = string("translation.target")
        provider = string("translation.provider")
        model = string("translation.model")
        baseURL = string("translation.baseUrl")
        deviceModel = DeviceModels.resolvedID(string("translation.deviceModel"), extra: [Self.appleIntelligenceModel])
        subtitlesSelectWhenReady = defaults.object(forKey: "translation.subtitles.selectWhenReady") as? Bool ?? true
        subtitlesSaveWithDownloads = defaults.object(forKey: "translation.subtitles.saveWithDownloads") as? Bool ?? true
        booksShow = string("translation.books.show")
        booksAhead = min(max((defaults.object(forKey: "translation.books.ahead") as? Int) ?? 3, 1), 10)
        mangaOCR = string("translation.manga.ocr")
        mangaMinConfidence = min(
            max((defaults.object(forKey: "translation.manga.minConfidence") as? Double) ?? 0.5, 0),
            1
        )
        mangaFont = string("translation.manga.font")
        mangaTextCase = string("translation.manga.textCase")
        mangaAhead = min(max((defaults.object(forKey: "translation.manga.ahead") as? Int) ?? 2, 0), 5)
        mangaShowOriginal = defaults.object(forKey: "translation.manga.showOriginal") as? Bool ?? false
        mangaBlur = defaults.object(forKey: "translation.manga.blur") as? Bool ?? true
        mangaSize = defaults.object(forKey: "translation.manga.size") as? Int ?? 0
        mangaColors = defaults.string(forKey: "translation.manga.colors") == "plain" ? "plain" : "page"
    }

    private func save(_ v: String, _ key: String) {
        defaults.set(v, forKey: key)
    }

    private func save(_ v: Bool, _ key: String) {
        defaults.set(v, forKey: key)
    }

    private func save(_ v: Int64, _ key: String) {
        defaults.set(Int(v), forKey: key)
    }

    private func save(_ v: Double, _ key: String) {
        defaults.set(v, forKey: key)
    }

    private static func value(_ any: Any) -> TranslationSettingValue? {
        if let s = any as? String {
            return .string(s)
        }
        return nil
    }

    private static func defaultString(_ key: String) -> String {
        for (k, kind) in TranslationSettings.keys where k == key {
            switch kind {
            case let .text(d), let .choice(_, d): return d
            default: return ""
            }
        }
        return ""
    }

    // MARK: Derived

    /// The language to translate into: the setting, or the app language.
    var target: String {
        targetSetting.isEmpty ? Self.appTarget : targetSetting
    }

    static var appTarget: String {
        TranslationLanguages
            .appTarget(Bundle.main.preferredLocalizations.first ?? Locale.preferredLanguages.first ?? "en")
    }

    var providerPreset: TranslationProvider? {
        TranslationProviders.provider(provider)
    }

    // MARK: Backup

    /// The `translation.*` keys a backup carries (never a key).
    func backupSettings() -> [BackupSetting] {
        [
            .init(key: "translation.mode", value: .string(mode.rawValue)),
            .init(key: "translation.source", value: .string(source)),
            .init(key: "translation.target", value: .string(targetSetting)),
            .init(key: "translation.provider", value: .string(provider)),
            .init(key: "translation.model", value: .string(model)),
            .init(key: "translation.baseUrl", value: .string(baseURL)),
            .init(key: "translation.deviceModel", value: .string(deviceModel)),
            .init(key: "translation.subtitles.selectWhenReady", value: .bool(subtitlesSelectWhenReady)),
            .init(key: "translation.subtitles.saveWithDownloads", value: .bool(subtitlesSaveWithDownloads)),
            .init(key: "translation.books.show", value: .string(booksShow)),
            .init(key: "translation.books.ahead", value: .int(Int64(booksAhead))),
            .init(key: "translation.manga.ocr", value: .string(mangaOCR)),
            .init(key: "translation.manga.minConfidence", value: .double(mangaMinConfidence)),
            .init(key: "translation.manga.font", value: .string(mangaFont)),
            .init(key: "translation.manga.textCase", value: .string(mangaTextCase)),
            .init(key: "translation.manga.ahead", value: .int(Int64(mangaAhead))),
            .init(key: "translation.manga.showOriginal", value: .bool(mangaShowOriginal)),
        ]
    }

    /// A restore: every `translation.*` key goes through the contract's `normalizeSetting`.
    func applyBackup(_ settings: [BackupSetting]) {
        for s in settings where s.key.hasPrefix("translation.") {
            let value: TranslationSettingValue
            switch s.value {
            case let .bool(b): value = .bool(b)
            case let .int(i): value = .int(i)
            case let .double(d): value = .double(d)
            case let .string(t): value = .string(t)
            case .strings: continue
            }
            guard let applied = TranslationSettings.normalize(key: s.key, value: value, current: current(s.key))
            else { continue }
            set(s.key, applied)
        }
    }

    private func current(_ key: String) -> TranslationSettingValue {
        backupSettings().first { $0.key == key }.map { s in
            switch s.value {
            case let .bool(b): .bool(b)
            case let .int(i): .int(i)
            case let .double(d): .double(d)
            case let .string(t): .string(t)
            case .strings: .string("")
            }
        } ?? .string("")
    }

    private func set(_ key: String, _ v: TranslationSettingValue) {
        switch (key, v) {
        case let ("translation.mode", .string(s)): mode = Mode(rawValue: s) ?? mode
        case let ("translation.source", .string(s)): source = s
        case let ("translation.target", .string(s)): targetSetting = s
        case let ("translation.provider", .string(s)): provider = s
        case let ("translation.model", .string(s)): model = s
        case let ("translation.baseUrl", .string(s)): baseURL = s
        case let ("translation.deviceModel", .string(s)): deviceModel = DeviceModels.resolvedID(
                s,
                extra: [Self.appleIntelligenceModel]
            )
        case let ("translation.subtitles.selectWhenReady", .bool(b)): subtitlesSelectWhenReady = b
        case let ("translation.subtitles.saveWithDownloads", .bool(b)): subtitlesSaveWithDownloads = b
        case let ("translation.books.show", .string(s)): booksShow = s
        case let ("translation.books.ahead", .int(i)): booksAhead = Int(i)
        case let ("translation.manga.ocr", .string(s)): mangaOCR = s
        case let ("translation.manga.minConfidence", .double(d)): mangaMinConfidence = d
        case let ("translation.manga.font", .string(s)): mangaFont = s
        case let ("translation.manga.textCase", .string(s)): mangaTextCase = s
        case let ("translation.manga.ahead", .int(i)): mangaAhead = Int(i)
        case let ("translation.manga.showOriginal", .bool(b)): mangaShowOriginal = b
        default: break
        }
    }
}
