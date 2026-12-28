import Foundation

/// What a stream's text says about it: the debrid service and whether the file is cached there, size, resolution,
/// HDR, codec, bit depth, audio formats and languages. Rules: `contracts/fixtures/stremio/README.md`
/// ("Stream facts, exactly"), fixture `stremio/stream-facts.json`.
public struct StreamFacts: Sendable, Hashable {
    public enum HDR: String, Sendable, Hashable {
        case none, hdr10, hdr10plus, dv
    }

    public enum Codec: String, Sendable, Hashable {
        case h264, h265, av1, other
    }

    /// `rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed`, `unknown` (debrid markers without a service) or `none`.
    public var debrid: String
    /// nil = unknown (always for `debrid == "none"`).
    public var cached: Bool?
    public var sizeBytes: Int64?
    /// "2160p", "1080p" …; nil when the text names none.
    public var resolution: String?
    public var hdr: HDR
    public var codec: Codec
    public var tenBit: Bool
    /// In the order aac, ac3, eac3, dts, truehd, atmos.
    public var audio: [String]
    /// ISO 639-1 codes in the table's order, `mul` for multi / dual audio.
    public var languages: [String]

    public var isDebrid: Bool {
        debrid != "none"
    }

    /// A debrid stream the service doesn't hold yet: listed, but never autoplayed or failed over to.
    public var isUncachedDebrid: Bool {
        isDebrid && cached == false
    }

    private static let shortCodes: Set<String> = ["rd", "ad", "pm", "tb", "dl", "oc", "ed"]
    private static let longNames: [String: String] = [
        "realdebrid": "rd", "alldebrid": "ad", "premiumize": "pm", "torbox": "tb", "debridlink": "dl",
        "offcloud": "oc", "easydebrid": "ed",
    ]
    private static let resolutions: [String: String] = [
        "4320p": "4320p", "2160p": "2160p", "4k": "2160p", "uhd": "2160p", "1440p": "1440p", "1080p": "1080p",
        "720p": "720p", "576p": "576p", "480p": "480p", "360p": "360p", "240p": "240p",
    ]
    private static let units: [String: Double] = [
        "kb": 1024, "kib": 1024, "mb": 1_048_576, "mib": 1_048_576, "gb": 1_073_741_824, "gib": 1_073_741_824,
        "tb": 1_099_511_627_776, "tib": 1_099_511_627_776,
    ]
    private static let languageTable: [(code: String, words: Set<String>, flags: [String])] = [
        ("en", ["english", "eng"], ["🇬🇧", "🇺🇸"]),
        ("ja", ["japanese", "jpn", "jap"], ["🇯🇵"]),
        ("fr", ["french", "fre", "fra", "vff", "vf"], ["🇫🇷"]),
        ("de", ["german", "ger", "deu"], ["🇩🇪"]),
        ("es", ["spanish", "spa", "esp", "latino", "castellano"], ["🇪🇸", "🇲🇽"]),
        ("it", ["italian", "ita"], ["🇮🇹"]),
        ("pt", ["portuguese", "por"], ["🇵🇹", "🇧🇷"]),
        ("ru", ["russian", "rus"], ["🇷🇺"]),
        ("ko", ["korean", "kor"], ["🇰🇷"]),
        ("zh", ["chinese", "chs", "cht", "mandarin"], ["🇨🇳", "🇹🇼"]),
        ("hi", ["hindi", "hin"], ["🇮🇳"]),
        ("ar", ["arabic", "ara"], ["🇸🇦"]),
        ("mul", ["multi", "dual"], []),
    ]

    public static func parse(
        name: String?,
        title: String?,
        description: String?,
        filename: String?,
        videoSize: Int64?
    ) -> StreamFacts {
        let text = [name, title, description, filename].compactMap { $0?.isEmpty == false ? $0 : nil }
            .joined(separator: "\n")
        let lower = text.lowercased()
        let norm = lower.replacingOccurrences(of: "dd+", with: "ddp").replacingOccurrences(of: "hdr10+", with: "hdr10plus")
        let tokens = Self.tokens(norm)
        let has = { (token: String) in tokens.contains(token) }
        let pair = { (first: String, second: String) in
            tokens.indices.dropLast().contains { tokens[$0] == first && tokens[$0 + 1] == second }
        }
        let contains = { (needle: String) in text.range(of: needle, options: .literal) != nil }

        // Service tags in the name: "[RD+]", "TB⚡", "[RD download]".
        let nameLower = (name ?? "").lowercased()
        var service: String?
        var cachedTag = false
        var bareTag = false
        for piece in pieces(nameLower) {
            var scalars = Array(piece.unicodeScalars)
            var marked = false
            while let last = scalars.last, ["+", "\u{26A1}", "\u{FE0F}"].contains(last) {
                marked = marked || last != "\u{FE0F}"
                scalars.removeLast()
            }
            while let first = scalars.first, ["+", "\u{26A1}", "\u{FE0F}"].contains(first) {
                marked = marked || first != "\u{FE0F}"
                scalars.removeFirst()
            }
            let base = String(String.UnicodeScalarView(scalars))
            guard shortCodes.contains(base) else { continue }
            service = service ?? base
            if marked {
                cachedTag = true
            } else {
                bareTag = true
            }
        }
        if service == nil {
            for (index, token) in tokens.enumerated() {
                if let code = longNames[token] {
                    service = code
                    break
                }
                if index + 1 < tokens.count, let code = longNames[token + tokens[index + 1]] {
                    service = code
                    break
                }
            }
        }
        let uncachedMark = contains("\u{23F3}") || contains("\u{2B07}") || has("uncached") || pair("not", "cached")
        let cachedMark = contains("\u{26A1}") || cachedTag || has("cached") || has("instant")
        let debrid = service ?? (uncachedMark || cachedMark ? "unknown" : "none")
        let cached: Bool? = if debrid == "none" {
            nil
        } else if uncachedMark {
            false
        } else if cachedMark {
            true
        } else if Self.tokens(nameLower).contains("download") || bareTag {
            false
        } else {
            nil
        }

        let size = (videoSize ?? 0) > 0 ? videoSize : Self.size(lower)
        let resolution = tokens.lazy.compactMap { resolutions[$0] }.first
        let hdr: HDR = if has("dv") || has("dovi") || has("dolbyvision") || pair("dolby", "vision") {
            .dv
        } else if has("hdr10plus") {
            .hdr10plus
        } else if has("hdr") || has("hdr10") {
            .hdr10
        } else {
            .none
        }
        let codec: Codec = if has("av1") {
            .av1
        } else if has("x265") || has("h265") || has("hevc") || pair("h", "265") {
            .h265
        } else if has("x264") || has("h264") || has("avc") || pair("h", "264") {
            .h264
        } else {
            .other
        }
        let tenBit = has("10bit") || has("10bits") || has("hi10p") || has("hi10") || pair("10", "bit")
            || pair("10", "bits")
        var audio: [String] = []
        if tokens.contains(where: { $0.hasPrefix("aac") }) {
            audio.append("aac")
        }
        if has("ac3") || tokens.contains(where: { $0.hasPrefix("dd") && $0.dropFirst(2).allSatisfy(\.isASCIIDigit) }) {
            audio.append("ac3")
        }
        if has("eac3") || tokens.contains(where: { $0.hasPrefix("ddp") }) {
            audio.append("eac3")
        }
        if tokens.contains(where: { $0.hasPrefix("dts") }) {
            audio.append("dts")
        }
        if has("truehd") || pair("true", "hd") {
            audio.append("truehd")
        }
        if has("atmos") {
            audio.append("atmos")
        }
        let tokenSet = Set(tokens)
        let languages = languageTable.filter { entry in
            !entry.words.isDisjoint(with: tokenSet) || entry.flags.contains(where: contains)
        }.map(\.code)
        return StreamFacts(
            debrid: debrid,
            cached: cached,
            sizeBytes: size,
            resolution: resolution,
            hdr: hdr,
            codec: codec,
            tenBit: tenBit,
            audio: audio,
            languages: languages
        )
    }

    public static func parse(_ stream: StremioStream) -> StreamFacts {
        parse(
            name: stream.name,
            title: stream.title,
            description: stream.description,
            filename: stream.filename,
            videoSize: stream.videoSize
        )
    }

    /// Maximal runs of ASCII letters and digits.
    static func tokens(_ text: String) -> [String] {
        var out: [String] = []
        var current = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            if ("a" ... "z").contains(scalar) || ("0" ... "9").contains(scalar) {
                current.append(scalar)
            } else if !current.isEmpty {
                out.append(String(current))
                current = String.UnicodeScalarView()
            }
        }
        if !current.isEmpty {
            out.append(String(current))
        }
        return out
    }

    /// The name split on whitespace and `[](){}|/,:`.
    private static func pieces(_ name: String) -> [String] {
        let separators = Set(" \t\n\r[](){}|/,:".unicodeScalars)
        var out: [String] = []
        var current = String.UnicodeScalarView()
        for scalar in name.unicodeScalars {
            if separators.contains(scalar) {
                if !current.isEmpty {
                    out.append(String(current))
                    current = String.UnicodeScalarView()
                }
            } else {
                current.append(scalar)
            }
        }
        if !current.isEmpty {
            out.append(String(current))
        }
        return out
    }

    /// The first "1.2 GB" / "734,5 MiB" in the lowercased text, in bytes (powers of 1024).
    static func size(_ lower: String) -> Int64? {
        let chars = Array(lower.unicodeScalars)
        func isDigit(_ index: Int) -> Bool {
            index < chars.count && ("0" ... "9").contains(chars[index])
        }
        var index = 0
        while index < chars.count {
            let previous = index > 0 ? chars[index - 1] : " "
            guard isDigit(index), !("0" ... "9").contains(previous), previous != ".", previous != "," else {
                index += 1
                continue
            }
            var end = index
            while isDigit(end) {
                end += 1
            }
            var number = String(String.UnicodeScalarView(chars[index ..< end]))
            if end < chars.count, chars[end] == "." || chars[end] == ",", isDigit(end + 1) {
                var fraction = end + 1
                while isDigit(fraction) {
                    fraction += 1
                }
                number += "." + String(String.UnicodeScalarView(chars[(end + 1) ..< fraction]))
                end = fraction
            }
            var unitStart = end
            while unitStart < chars.count, chars[unitStart] == " " {
                unitStart += 1
            }
            var unitEnd = unitStart
            while unitEnd < chars.count, ("a" ... "z").contains(chars[unitEnd]) {
                unitEnd += 1
            }
            let unit = String(String.UnicodeScalarView(chars[unitStart ..< unitEnd]))
            if let multiplier = units[unit], let value = Double(number) {
                return Int64(value * multiplier)
            }
            index = end
        }
        return nil
    }
}
