import Foundation

/// A whole SRT, WebVTT or ASS/SSA file: raw cue texts out, translated ones back in, everything else (timings,
/// styles, headers) verbatim. README, "Subtitle files".
public struct TranslationSubtitleFile: Sendable {
    private enum Block: Sendable {
        case cue(head: [String], text: String)
        case other([String])
    }

    private let ass: Bool
    private let blocks: [Block]

    /// `format` is `.srt`, `.vtt` or `.ass`; the others read as SRT. `text` is already decoded.
    public init(text: String, format: TranslationFormat) {
        var t = text
        if t.unicodeScalars.first == "\u{FEFF}" {
            t = String(t.unicodeScalars.dropFirst())
        }
        t = TranslationText.normalizeNewlines(t)
        if format == .ass {
            ass = true
            blocks = Self.parseAss(t)
            return
        }
        var groups: [[String]] = []
        var cur: [String] = []
        for line in TranslationText.lines(t) {
            if TranslationText.trim(line).isEmpty {
                if !cur.isEmpty {
                    groups.append(cur)
                    cur = []
                }
            } else {
                cur.append(line)
            }
        }
        if !cur.isEmpty {
            groups.append(cur)
        }
        ass = false
        blocks = groups.map { lines in
            if let i = lines.firstIndex(where: { $0.contains("-->") }) {
                return .cue(head: Array(lines[...i]), text: lines[(i + 1)...].joined(separator: "\n"))
            }
            return .other(lines)
        }
    }

    /// The raw text of every cue, in file order.
    public var cues: [String] {
        blocks.compactMap {
            if case let .cue(_, text) = $0 {
                text
            } else {
                nil
            }
        }
    }

    /// The file with each cue's text replaced by `texts` (one per cue; missing ones keep theirs).
    public func write(_ texts: [String]) -> String {
        var next = 0
        let parts: [String] = blocks.map { block in
            switch block {
            case let .cue(head, text):
                let t = next < texts.count ? texts[next] : text
                next += 1
                if ass {
                    return head[0] + t
                }
                return (head + (t.isEmpty ? [] : TranslationText.lines(t))).joined(separator: "\n")
            case let .other(lines):
                return lines.joined(separator: "\n")
            }
        }
        return ass ? parts.joined(separator: "\n") : parts.joined(separator: "\n\n") + "\n"
    }

    private static func parseAss(_ text: String) -> [Block] {
        var section = ""
        var fields = 10
        var out: [Block] = []
        for line in TranslationText.lines(text) {
            let st = TranslationText.trim(line)
            if st.hasPrefix("[") {
                section = st.lowercased()
                out.append(.other([line]))
                continue
            }
            if section == "[events]", st.lowercased().hasPrefix("format:") {
                fields = st.unicodeScalars.dropFirst(7).filter { $0 == "," }.count + 1
                out.append(.other([line]))
                continue
            }
            if section == "[events]", line.hasPrefix("Dialogue:") {
                let scalars = Array(line.unicodeScalars)
                var commas = 0
                var cut: Int?
                for (i, c) in scalars.enumerated() where c == "," {
                    commas += 1
                    if commas == fields - 1 {
                        cut = i + 1
                        break
                    }
                }
                if let cut {
                    out.append(.cue(
                        head: [TranslationText.string(scalars[..<cut])],
                        text: TranslationText.string(scalars[cut...])
                    ))
                    continue
                }
            }
            out.append(.other([line]))
        }
        return out
    }
}
