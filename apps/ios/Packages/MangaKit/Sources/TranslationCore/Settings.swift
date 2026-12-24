import Foundation

/// A backed-up setting value, as `ShioriExtras.Setting` carries it.
public enum TranslationSettingValue: Equatable, Sendable {
    case bool(Bool)
    case int(Int64)
    case double(Double)
    case string(String)
}

/// Translation settings in backups: `translation.*` keys in `ShioriExtras` field 5 (README, "Backup").
public enum TranslationSettings {
    public enum Kind: Equatable, Sendable {
        case bool(default: Bool)
        case int(min: Int64, max: Int64, default: Int64)
        case double(min: Double, max: Double, step: Double, default: Double)
        case choice(values: [String], default: String)
        case text(default: String)
    }

    public static let keys: [(key: String, kind: Kind)] = [
        ("translation.mode", .choice(values: ["online", "device", "key"], default: "online")),
        ("translation.source", .text(default: "auto")),
        ("translation.target", .text(default: "")),
        ("translation.provider", .text(default: "openai")),
        ("translation.model", .text(default: "")),
        ("translation.baseUrl", .text(default: "")),
        ("translation.deviceModel", .text(default: "")),
        ("translation.subtitles.selectWhenReady", .bool(default: true)),
        ("translation.subtitles.saveWithDownloads", .bool(default: true)),
        ("translation.books.show", .choice(values: ["translated", "original", "both"], default: "translated")),
        ("translation.books.ahead", .int(min: 1, max: 10, default: 3)),
        ("translation.manga.ocr", .choice(values: ["fast", "accurate"], default: "accurate")),
        ("translation.manga.minConfidence", .double(min: 0, max: 1, step: 0.05, default: 0.5)),
        ("translation.manga.font", .text(default: "")),
        ("translation.manga.textCase", .choice(values: ["auto", "upper", "normal"], default: "auto")),
        ("translation.manga.ahead", .int(min: 0, max: 5, default: 2)),
        ("translation.manga.showOriginal", .bool(default: false)),
    ]

    private static func textOK(_ key: String, _ v: String) -> Bool {
        let n = TranslationText.length(v)
        switch key {
        case "translation.source": return v == TranslationLanguages.auto || TranslationLanguages.language(v) != nil
        case "translation.target": return v.isEmpty || TranslationLanguages.language(v) != nil
        case "translation.provider": return TranslationProviders.all.contains { $0.mode == "key" && $0.id == v }
        case "translation.baseUrl":
            let l = v.lowercased()
            return v.isEmpty || ((l.hasPrefix("http://") || l.hasPrefix("https://")) && n <= 500)
        case "translation.manga.font": return n <= 100
        default: return n <= 200
        }
    }

    /// The value to apply after a restore; `nil` when the key isn't a translation setting (skip it).
    public static func normalize(key: String, value: TranslationSettingValue, current: TranslationSettingValue)
        -> TranslationSettingValue? {
        guard let kind = keys.first(where: { $0.key == key })?.kind else { return nil }
        switch (kind, value) {
        case let (.bool, .bool(b)):
            return .bool(b)
        case let (.int(lo, hi, _), .int(i)):
            return .int(min(max(i, lo), hi))
        case let (.double(lo, hi, step, _), value):
            let d: Double
            switch value {
            case let .double(x): d = x
            case let .int(i): d = Double(i)
            default: return current
            }
            let v = min(max(d, lo), hi)
            return .double(lo + ((v - lo) / step + 0.5).rounded(.down) * step)
        case let (.choice(values, _), .string(s)):
            let v = TranslationText.trim(s)
            return values.contains(v) ? .string(v) : current
        case let (.text, .string(s)):
            let v = TranslationText.trim(s)
            return textOK(key, v) ? .string(v) : current
        default:
            return current
        }
    }
}
