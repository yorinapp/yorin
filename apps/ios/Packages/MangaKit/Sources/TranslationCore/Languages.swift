import Foundation

/// The language table (`languages.json`) and the app-language default (README, "Languages").
public struct TranslationLanguage: Equatable, Sendable {
    public let code: String
    public let name: String
    public let google: String
    public let deeplSource: String?
    public let deeplTarget: String?
    public let rtl: Bool
    /// The name in the LLM prompt when it differs from `name` (`Serbian (Latin script)`).
    public var promptName: String?
    /// The script Yorin writes the output in (`Latn` for `sr-Latn`, via `TranslationLanguages.serbianLatin`).
    public var script: String?
}

public enum TranslationLanguages {
    /// "Detect".
    public static let auto = "auto"
    public static let autoSourceName = "the source language"

    private static func l(_ c: String, _ n: String, _ g: String, _ s: String?, _ t: String?, _ r: Bool = false)
        -> TranslationLanguage {
        TranslationLanguage(code: c, name: n, google: g, deeplSource: s, deeplTarget: t, rtl: r)
    }

    public static let all: [TranslationLanguage] = [
        l("ar", "Arabic", "ar", "AR", "AR", true),
        l("bg", "Bulgarian", "bg", "BG", "BG"),
        l("bn", "Bengali", "bn", nil, nil),
        l("ca", "Catalan", "ca", nil, nil),
        l("cs", "Czech", "cs", "CS", "CS"),
        l("da", "Danish", "da", "DA", "DA"),
        l("de", "German", "de", "DE", "DE"),
        l("el", "Greek", "el", "EL", "EL"),
        l("en", "English", "en", "EN", "EN-US"),
        l("es", "Spanish", "es", "ES", "ES"),
        l("et", "Estonian", "et", "ET", "ET"),
        l("fa", "Persian", "fa", nil, nil, true),
        l("fi", "Finnish", "fi", "FI", "FI"),
        l("fil", "Filipino", "tl", nil, nil),
        l("fr", "French", "fr", "FR", "FR"),
        l("he", "Hebrew", "iw", nil, nil, true),
        l("hi", "Hindi", "hi", nil, nil),
        l("hr", "Croatian", "hr", nil, nil),
        l("hu", "Hungarian", "hu", "HU", "HU"),
        l("id", "Indonesian", "id", "ID", "ID"),
        l("it", "Italian", "it", "IT", "IT"),
        l("ja", "Japanese", "ja", "JA", "JA"),
        l("ko", "Korean", "ko", "KO", "KO"),
        l("lt", "Lithuanian", "lt", "LT", "LT"),
        l("lv", "Latvian", "lv", "LV", "LV"),
        l("ms", "Malay", "ms", nil, nil),
        l("nb", "Norwegian Bokmål", "no", "NB", "NB"),
        l("nl", "Dutch", "nl", "NL", "NL"),
        l("pl", "Polish", "pl", "PL", "PL"),
        l("pt", "Portuguese", "pt", "PT", "PT-BR"),
        l("pt-PT", "Portuguese (Portugal)", "pt-PT", "PT", "PT-PT"),
        l("ro", "Romanian", "ro", "RO", "RO"),
        l("ru", "Russian", "ru", "RU", "RU"),
        l("sk", "Slovak", "sk", "SK", "SK"),
        l("sl", "Slovenian", "sl", "SL", "SL"),
        l("sr", "Serbian", "sr", nil, nil),
        TranslationLanguage(
            code: "sr-Latn", name: "Serbian (Latin)", google: "sr", deeplSource: nil, deeplTarget: nil, rtl: false,
            promptName: "Serbian (Latin script)", script: "Latn"
        ),
        l("sv", "Swedish", "sv", "SV", "SV"),
        l("th", "Thai", "th", nil, nil),
        l("tr", "Turkish", "tr", "TR", "TR"),
        l("uk", "Ukrainian", "uk", "UK", "UK"),
        l("ur", "Urdu", "ur", nil, nil, true),
        l("vi", "Vietnamese", "vi", nil, nil),
        l("zh-Hans", "Chinese (Simplified)", "zh-CN", "ZH", "ZH-HANS"),
        l("zh-Hant", "Chinese (Traditional)", "zh-TW", "ZH", "ZH-HANT"),
    ]

    public static func language(_ code: String) -> TranslationLanguage? {
        all.first { $0.code == code }
    }

    /// The prompt's name: the English name, or "the source language" for `auto`.
    public static func promptName(_ code: String) -> String {
        if code == auto {
            return autoSourceName
        }
        guard let l = language(code) else { return code }
        return l.promptName ?? l.name
    }

    /// The code without its script (`sr-Latn` → `sr`), for engines that only know the language (on-device ones).
    public static func baseCode(_ code: String) -> String {
        guard language(code)?.script != nil, let dash = code.firstIndex(of: "-") else { return code }
        return String(code[..<dash])
    }

    /// Every engine's output for `target`: `serbianLatin` when the target is written in Latin (`sr-Latn`).
    public static func scriptOutput(_ text: String, target: String) -> String {
        language(target)?.script == "Latn" ? serbianLatin(text) : text
    }

    private static let serbianUpper = Array("АБВГДЂЕЖЗИЈКЛЉМНЊОПРСТЋУФХЦЧЏШ".unicodeScalars)
    private static let serbianLatinLetters = [
        "A", "B", "V", "G", "D", "Đ", "E", "Ž", "Z", "I", "J", "K", "L", "Lj", "M", "N", "Nj", "O", "P", "R", "S",
        "T", "Ć", "U", "F", "H", "C", "Č", "Dž", "Š",
    ]
    private static let serbianMap: [Unicode.Scalar: String] = {
        var m: [Unicode.Scalar: String] = [:]
        for (c, l) in zip(serbianUpper, serbianLatinLetters) {
            m[c] = l
            m[String(c).lowercased().unicodeScalars.first!] = l.lowercased()
        }
        return m
    }()

    /// Serbian Cyrillic to Gaj's Latin (README, "Serbian (Latin)"); everything else is left as it is.
    public static func serbianLatin(_ text: String) -> String {
        let s = Array(text.unicodeScalars)
        guard s.contains(where: { serbianMap[$0] != nil }) else { return text }
        func upper(_ i: Int) -> Bool {
            guard s.indices.contains(i) else { return false }
            let c = String(s[i])
            return c.lowercased() != c
        }
        func cased(_ i: Int) -> Bool {
            guard s.indices.contains(i) else { return false }
            let c = String(s[i])
            return c.lowercased() != c || c.uppercased() != c
        }
        var out = String.UnicodeScalarView()
        for (i, c) in s.enumerated() {
            guard var r = serbianMap[c] else {
                out.append(c)
                continue
            }
            if r.unicodeScalars.count == 2, "ЉЊЏ".unicodeScalars.contains(c),
               upper(i + 1) || (!cased(i + 1) && upper(i - 1)) {
                r = r.uppercased()
            }
            out.append(contentsOf: r.unicodeScalars)
        }
        return String(out)
    }

    /// Google's code; `auto` stays `auto`.
    public static func googleCode(_ code: String) -> String {
        code == auto ? auto : (language(code)?.google ?? code)
    }

    /// The default target for an app locale such as `pt-BR` or `zh_Hant_TW`.
    public static func appTarget(_ locale: String) -> String {
        let loc = TranslationText.trim(locale).replacingOccurrences(of: "_", with: "-")
        if loc.isEmpty {
            return "en"
        }
        let low = loc.lowercased()
        if let hit = all.first(where: { $0.code.lowercased() == low }) {
            return hit.code
        }
        let parts = low.split(separator: "-", omittingEmptySubsequences: false).map(String.init)
        if parts[0] == "zh" {
            return parts.contains(where: { ["hant", "tw", "hk", "mo"].contains($0) }) ? "zh-Hant" : "zh-Hans"
        }
        if parts[0] == "sr" {
            return parts.contains("latn") ? "sr-Latn" : "sr"
        }
        let aliases = ["iw": "he", "tl": "fil", "no": "nb", "nn": "nb", "in": "id"]
        let base = aliases[parts[0]] ?? parts[0]
        return all.first(where: { $0.code.lowercased() == base })?.code ?? "en"
    }
}
