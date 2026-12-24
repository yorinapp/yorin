import Foundation

/// Whitespace, trimming and lengths as the translation contract defines them
/// (`contracts/fixtures/translation/README.md`, "Common rules").
public enum TranslationText {
    /// The contract's whitespace set (not `CharacterSet.whitespacesAndNewlines`).
    public static func isWS(_ c: Unicode.Scalar) -> Bool {
        switch c.value {
        case 0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x3000, 0xFEFF: true
        default: false
        }
    }

    public static func trim(_ s: String) -> String {
        let u = Array(s.unicodeScalars)
        var a = 0
        var b = u.count
        while a < b, isWS(u[a]) {
            a += 1
        }
        while b > a, isWS(u[b - 1]) {
            b -= 1
        }
        return string(u[a ..< b])
    }

    public static func normalizeNewlines(_ s: String) -> String {
        s.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
    }

    /// Length in Unicode code points.
    public static func length(_ s: String) -> Int {
        s.unicodeScalars.count
    }

    static func string(_ scalars: some Sequence<Unicode.Scalar>) -> String {
        var v = String.UnicodeScalarView()
        v.append(contentsOf: scalars)
        return String(v)
    }

    /// `\n` lines split without the platform's newline handling (`\r\n` is not one separator here).
    static func lines(_ s: String) -> [String] {
        s.unicodeScalars.split(separator: "\n", omittingEmptySubsequences: false).map { string($0) }
    }
}

/// What a raw text is: a subtitle cue (`srt`, `vtt`, `ass`), a novel block (`html`) or balloon text (`plain`).
public enum TranslationFormat: String, Sendable, CaseIterable {
    case srt, vtt, ass, html, plain

    public init?(name: String) {
        if name == "ssa" {
            self = .ass
        } else if let f = TranslationFormat(rawValue: name) {
            self = f
        } else {
            return nil
        }
    }

    /// How a `\n` of segment text is written back.
    public var lineBreak: String {
        switch self {
        case .ass: "\\N"
        case .html: "<br>"
        default: "\n"
        }
    }
}

/// The text a translator sees (tags as `⟦n⟧` placeholders) with what goes around it.
public struct TranslationSegment: Equatable, Sendable {
    public var text: String
    public var prefix: String
    public var suffix: String
    public var tags: [String]

    public init(text: String = "", prefix: String = "", suffix: String = "", tags: [String] = []) {
        self.text = text
        self.prefix = prefix
        self.suffix = suffix
        self.tags = tags
    }
}

/// Cue and block text to segments and back (README, "Segments").
public enum TranslationSegments {
    public static let placeholderOpen: Unicode.Scalar = "\u{27E6}"
    public static let placeholderClose: Unicode.Scalar = "\u{27E7}"

    private enum Kind { case text, tag, lineBreak }

    private struct Unit {
        let kind: Kind
        let raw: String
        let ch: Unicode.Scalar
    }

    private static let entities: [(String, Unicode.Scalar)] = [
        ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"),
        ("&nbsp;", "\u{00A0}"),
    ]

    private static func lower(_ c: Unicode.Scalar) -> Unicode.Scalar {
        (c.value >= 65 && c.value <= 90) ? Unicode.Scalar(c.value + 32)! : c
    }

    private static func isAsciiLetter(_ c: Unicode.Scalar) -> Bool {
        (c.value >= 65 && c.value <= 90) || (c.value >= 97 && c.value <= 122)
    }

    private static func isAsciiDigit(_ c: Unicode.Scalar) -> Bool {
        c.value >= 48 && c.value <= 57
    }

    private static func starts(_ s: [Unicode.Scalar], _ i: Int, _ pat: String, ci: Bool = false) -> Bool {
        var k = i
        for p in pat.unicodeScalars {
            guard k < s.count, (ci ? lower(s[k]) : s[k]) == p else { return false }
            k += 1
        }
        return true
    }

    private static func nameEnds(_ s: [Unicode.Scalar], _ k: Int) -> Bool {
        k < s.count && [">", " ", "\t", "\n", "/"].contains(s[k])
    }

    private static func removeElement(_ s: [Unicode.Scalar], _ name: String) -> [Unicode.Scalar] {
        let open = "<" + name
        let close = "</" + name + ">"
        let openLen = open.unicodeScalars.count
        let closeLen = close.unicodeScalars.count
        var out: [Unicode.Scalar] = []
        var i = 0
        while i < s.count {
            if starts(s, i, open, ci: true), nameEnds(s, i + openLen) {
                var j = i + openLen
                var end: Int?
                while j < s.count {
                    if starts(s, j, close, ci: true) {
                        end = j + closeLen
                        break
                    }
                    j += 1
                }
                if let end {
                    i = end
                    continue
                }
                out.append(contentsOf: s[i...])
                return out
            }
            out.append(s[i])
            i += 1
        }
        return out
    }

    private static func removeTag(_ s: [Unicode.Scalar], _ name: String) -> [Unicode.Scalar] {
        var out: [Unicode.Scalar] = []
        var i = 0
        outer: while i < s.count {
            if s[i] == "<" {
                for pre in ["<" + name, "</" + name] {
                    let k = i + pre.unicodeScalars.count
                    if starts(s, i, pre, ci: true), nameEnds(s, k),
                       let e = (k ..< s.count).first(where: { s[$0] == ">" }) {
                        i = e + 1
                        continue outer
                    }
                }
            }
            out.append(s[i])
            i += 1
        }
        return out
    }

    // One scanner per format: a branch per tag kind.
    // swiftlint:disable:next cyclomatic_complexity function_body_length
    private static func tokenize(_ raw: String, _ format: TranslationFormat) -> [Unit] {
        var s = Array(raw.unicodeScalars)
        if format == .html {
            s = removeElement(s, "rt")
            s = removeElement(s, "rp")
            s = removeTag(s, "ruby")
        }
        let n = s.count
        var units: [Unit] = []
        var i = 0
        func slice(_ a: Int, _ b: Int) -> String {
            TranslationText.string(s[a ..< b])
        }
        while i < n {
            let c = s[i]
            switch format {
            case .srt, .vtt:
                if c == "\n" {
                    units.append(Unit(kind: .lineBreak, raw: "\n", ch: "\n"))
                    i += 1
                    continue
                }
                if c == "<", i + 1 < n, isAsciiLetter(s[i + 1]) || s[i + 1] == "/" || isAsciiDigit(s[i + 1]) {
                    var e = i + 1
                    while e < n, s[e] != "<", s[e] != ">", s[e] != "\n" {
                        e += 1
                    }
                    if e < n, s[e] == ">" {
                        units.append(Unit(kind: .tag, raw: slice(i, e + 1), ch: "\0"))
                        i = e + 1
                        continue
                    }
                }
                if c == "{", i + 1 < n, s[i + 1] == "\\" {
                    var e = i + 1
                    while e < n, s[e] != "{", s[e] != "}", s[e] != "\n" {
                        e += 1
                    }
                    if e < n, s[e] == "}" {
                        units.append(Unit(kind: .tag, raw: slice(i, e + 1), ch: "\0"))
                        i = e + 1
                        continue
                    }
                }
            case .ass:
                if c == "{" {
                    var e = i + 1
                    while e < n, s[e] != "{", s[e] != "}" {
                        e += 1
                    }
                    if e < n, s[e] == "}" {
                        units.append(Unit(kind: .tag, raw: slice(i, e + 1), ch: "\0"))
                        i = e + 1
                        continue
                    }
                }
                if c == "\\", i + 1 < n {
                    let d = s[i + 1]
                    if d == "N" {
                        units.append(Unit(kind: .lineBreak, raw: "\\N", ch: "\n"))
                        i += 2
                        continue
                    }
                    if d == "n" || d == "h" {
                        units.append(Unit(kind: .tag, raw: slice(i, i + 2), ch: "\0"))
                        i += 2
                        continue
                    }
                }
                if c == "\n" {
                    units.append(Unit(kind: .lineBreak, raw: "\n", ch: "\n"))
                    i += 1
                    continue
                }
            case .html:
                if c == "<", let e = (i + 1 ..< n).first(where: { s[$0] == ">" }), e > i + 1 {
                    let lt = (i + 1 ..< n).first(where: { s[$0] == "<" })
                    if lt == nil || lt! > e {
                        let tag = slice(i, e + 1)
                        let inner = TranslationText.trim(
                            TranslationText.string(s[(i + 1) ..< e].filter { $0 != " " }.map(lower))
                        )
                        if inner == "br" || inner == "br/" {
                            units.append(Unit(kind: .lineBreak, raw: tag, ch: "\n"))
                        } else {
                            units.append(Unit(kind: .tag, raw: tag, ch: "\0"))
                        }
                        i = e + 1
                        continue
                    }
                }
                if c == "&", let hit = entities.first(where: { starts(s, i, $0.0) }) {
                    units.append(Unit(kind: .text, raw: hit.0, ch: hit.1))
                    i += hit.0.unicodeScalars.count
                    continue
                }
                if c == "\n" {
                    units.append(Unit(kind: .text, raw: "\n", ch: " "))
                    i += 1
                    continue
                }
            case .plain:
                if c == "\n" {
                    units.append(Unit(kind: .lineBreak, raw: "\n", ch: "\n"))
                    i += 1
                    continue
                }
            }
            units.append(Unit(kind: .text, raw: String(Character(c)), ch: c))
            i += 1
        }
        return units
    }

    private static func isDrawing(_ units: [Unit]) -> Bool {
        units.contains { u in
            guard u.kind == .tag, u.raw.hasPrefix("{") else { return false }
            let c = Array(u.raw.unicodeScalars)
            guard c.count >= 3 else { return false }
            for k in 0 ..< c.count - 2
                where c[k] == "\\" && c[k + 1] == "p" && c[k + 2].value >= 49 && c[k + 2].value <= 57 {
                return true
            }
            return false
        }
    }

    /// One cue or block to a segment.
    public static func protect(_ raw: String, format: TranslationFormat) -> TranslationSegment {
        let units = tokenize(raw, format)
        if format == .ass, isDrawing(units) {
            return TranslationSegment(prefix: raw)
        }
        func edge(_ u: Unit) -> Bool {
            u.kind != .text || TranslationText.isWS(u.ch)
        }
        var a = 0
        var b = units.count
        while a < b, edge(units[a]) {
            a += 1
        }
        while b > a, edge(units[b - 1]) {
            b -= 1
        }
        let prefix = units[..<a].map(\.raw).joined()
        let suffix = units[b...].map(\.raw).joined()
        var text = String.UnicodeScalarView()
        var tags: [String] = []
        var i = a
        while i < b {
            if units[i].kind == .tag {
                var run = ""
                while i < b, units[i].kind == .tag {
                    run += units[i].raw
                    i += 1
                }
                tags.append(run)
                text.append(placeholderOpen)
                text.append(contentsOf: String(tags.count).unicodeScalars)
                text.append(placeholderClose)
                continue
            }
            text.append(units[i].ch)
            i += 1
        }
        if text.isEmpty {
            return TranslationSegment(prefix: prefix + suffix)
        }
        return TranslationSegment(text: String(text), prefix: prefix, suffix: suffix, tags: tags)
    }

    private static func placeholders(_ t: [Unicode.Scalar]) -> [(Int, Int, Int)] {
        var out: [(Int, Int, Int)] = []
        var i = 0
        while let j = (i ..< t.count).first(where: { t[$0] == placeholderOpen }) {
            var k = j + 1
            while k < t.count, TranslationText.isWS(t[k]) {
                k += 1
            }
            let d = k
            while k < t.count, isAsciiDigit(t[k]) {
                k += 1
            }
            let digits = TranslationText.string(t[d ..< k])
            while k < t.count, TranslationText.isWS(t[k]) {
                k += 1
            }
            if !digits.isEmpty, k < t.count, t[k] == placeholderClose {
                out.append((j, k + 1, Int(digits) ?? Int.max))
                i = k + 1
            } else {
                i = j + 1
            }
        }
        return out
    }

    private static func htmlEscape(_ s: String) -> String {
        s.replacingOccurrences(of: "&", with: "&amp;").replacingOccurrences(of: "<", with: "&lt;")
            .replacingOccurrences(of: ">", with: "&gt;").replacingOccurrences(of: "\u{00A0}", with: "&nbsp;")
    }

    /// A translation back into the cue or block's raw form.
    public static func restore(_ segment: TranslationSegment, translated: String, format: TranslationFormat) -> String {
        if segment.text.isEmpty {
            return segment.prefix + segment.suffix
        }
        var t = TranslationText.lines(TranslationText.trim(TranslationText.normalizeNewlines(translated)))
            .filter { !TranslationText.trim($0).isEmpty }
            .joined(separator: "\n")
        if t.isEmpty {
            t = segment.text
        }
        let chars = Array(t.unicodeScalars)
        let found = placeholders(chars)
        let count = segment.tags.count
        let complete = count == 0 || (1 ... count).allSatisfy { id in found.contains { $0.2 == id } }
        func emit(_ a: Int, _ b: Int) -> String {
            var s = TranslationText.string(chars[a ..< b])
            if format == .html {
                s = htmlEscape(s)
            }
            return s.replacingOccurrences(of: "\n", with: format.lineBreak)
        }
        var out = ""
        var used = Set<Int>()
        var pos = 0
        for (s, e, id) in found {
            out += emit(pos, s)
            if complete, id >= 1, id <= count, !used.contains(id) {
                out += segment.tags[id - 1]
                used.insert(id)
            }
            pos = e
        }
        out += emit(pos, chars.count)
        return segment.prefix + out + segment.suffix
    }
}
