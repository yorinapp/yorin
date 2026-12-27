import Foundation

/// What is being translated; it names the content in the prompt.
public enum TranslationContentKind: String, Sendable, CaseIterable {
    case subtitles, book, manga

    public var promptDescription: String {
        switch self {
        case .subtitles: "subtitle lines from a video"
        case .book: "paragraphs from a book"
        case .manga: "speech balloons from a comic page (in reading order)"
        }
    }
}

public enum TranslationReplyError: String, Error, Sendable {
    case invalidJson, duplicateId, unknownId, missingId
}

/// The fixed LLM prompt, the user message and the reply parser (README, "LLM prompt and reply").
public enum TranslationLLM {
    public static let systemTemplate = """
    You translate {kind} from {source} into {target}.
    Reply with JSON only, in exactly this form: {"t":[{"id":1,"text":"..."}]}, with one entry for every id you were \
    given, in the same order, and nothing else.
    Rules:
    - Translate the meaning naturally and keep the tone, as a professional translator would.
    - Write natural, grammatical {target} as a native writer would: reorder or restructure sentences where \
    {target} grammar needs it instead of translating word for word.
    - Keep line breaks (\\n) where they are.
    - Keep every placeholder like \u{27E6}1\u{27E7} exactly as written, at the matching place in the sentence.
    - Keep the names of people and places; write them as they are usually written in {target}.
    - The text may come from OCR or automatic captions and contain misread letters or words (like VAMPZRE for \
    VAMPIRE): translate the word that was meant, and leave nothing in the source language except names.
    - Do not add notes, explanations or romanisation, and do not merge or split entries.
    - "context" holds the text just before these entries, for reference only: do not translate it or return it.
    """

    /// The system prompt for language codes (`auto` for Detect).
    public static func systemPrompt(kind: TranslationContentKind, source: String, target: String) -> String {
        systemTemplate
            .replacingOccurrences(of: "{kind}", with: kind.promptDescription)
            .replacingOccurrences(of: "{source}", with: TranslationLanguages.promptName(source))
            .replacingOccurrences(of: "{target}", with: TranslationLanguages.promptName(target))
    }

    /// A JSON string literal with the contract's escaping (never `JSONSerialization`, which escapes `/`).
    public static func jsonString(_ s: String) -> String {
        var out = "\""
        for c in s.unicodeScalars {
            switch c {
            case "\"": out += "\\\""
            case "\\": out += "\\\\"
            case "\n": out += "\\n"
            case "\r": out += "\\r"
            case "\t": out += "\\t"
            default:
                if c.value < 0x20 {
                    out += String(format: "\\u%04x", c.value)
                } else {
                    out.unicodeScalars.append(c)
                }
            }
        }
        return out + "\""
    }

    /// `{"context":[…],"t":[{"id":1,"text":…},…]}`, context left out when empty.
    public static func userMessage(texts: [String], context: [String]) -> String {
        var parts: [String] = []
        if !context.isEmpty {
            parts.append("\"context\":[" + context.map(jsonString).joined(separator: ",") + "]")
        }
        let t = texts.enumerated().map { "{\"id\":\($0.offset + 1),\"text\":\(jsonString($0.element))}" }
        parts.append("\"t\":[" + t.joined(separator: ",") + "]")
        return "{" + parts.joined(separator: ",") + "}"
    }

    private static func matchingBrace(_ s: [Unicode.Scalar], _ start: Int) -> Int? {
        var depth = 0
        var inString = false
        var escaped = false
        for i in start ..< s.count {
            let c = s[i]
            if inString {
                if escaped {
                    escaped = false
                } else if c == "\\" {
                    escaped = true
                } else if c == "\"" {
                    inString = false
                }
                continue
            }
            if c == "\"" {
                inString = true
            } else if c == "{" {
                depth += 1
            } else if c == "}" {
                depth -= 1
                if depth == 0 {
                    return i
                }
            }
        }
        return nil
    }

    static func isBool(_ v: Any) -> Bool {
        guard let n = v as? NSNumber else { return false }
        return CFGetTypeID(n) == CFBooleanGetTypeID()
    }

    private static func entryId(_ v: Any?) -> Int? {
        guard let v else { return nil }
        if isBool(v) {
            return nil
        }
        if let n = v as? NSNumber {
            let d = n.doubleValue
            guard d.isFinite, d.rounded() == d, abs(d) < 9e15 else { return nil }
            return Int(d)
        }
        if let s = v as? String, !s.isEmpty, s.unicodeScalars.allSatisfy({ $0.value >= 48 && $0.value <= 57 }) {
            return Int(s) ?? Int.max
        }
        return nil
    }

    /// The reply's texts in id order, or why the batch failed.
    public static func parseReply(_ reply: String, count: Int) -> Result<[String], TranslationReplyError> {
        let chars = Array(reply.unicodeScalars)
        var list: [Any]?
        for j in chars.indices where chars[j] == "{" {
            guard let e = matchingBrace(chars, j) else { continue }
            let slice = TranslationText.string(chars[j ... e])
            if let obj = try? JSONSerialization.jsonObject(with: Data(slice.utf8)) as? [String: Any],
               let t = obj["t"] as? [Any] {
                list = t
                break
            }
        }
        guard let list else { return .failure(.invalidJson) }
        var entries: [(Int, String)] = []
        for e in list {
            guard let o = e as? [String: Any], let text = o["text"] as? String, let id = entryId(o["id"]) else {
                return .failure(.invalidJson)
            }
            entries.append((id, text))
        }
        var seen = Set<Int>()
        for (id, _) in entries where !seen.insert(id).inserted {
            return .failure(.duplicateId)
        }
        if entries.contains(where: { $0.0 < 1 || $0.0 > count }) {
            return .failure(.unknownId)
        }
        if entries.count != count {
            return .failure(.missingId)
        }
        return .success(entries.sorted { $0.0 < $1.0 }.map(\.1))
    }
}

public enum TranslationGoogleError: String, Error, Sendable {
    case invalidResponse, separatorMismatch
}

public struct TranslationGoogleRequest: Equatable, Sendable {
    public let method: String
    public let url: String
    public let contentType: String
    public let body: String
}

/// Google's free web endpoint (README, "Google free").
public enum TranslationGoogle {
    public static let urlTemplate = "https://translate.googleapis.com/translate_a/single?client=gtx&sl={sl}&tl={tl}&dt=t"
    public static let separator = "\n|||\n"
    public static let contentType = "application/x-www-form-urlencoded;charset=UTF-8"

    public static func percentEncode(_ s: String) -> String {
        var out = ""
        for b in s.utf8 {
            switch b {
            case 0x41 ... 0x5A, 0x61 ... 0x7A, 0x30 ... 0x39, 0x2D, 0x2E, 0x5F, 0x7E:
                out.unicodeScalars.append(Unicode.Scalar(b))
            default:
                out += String(format: "%%%02X", b)
            }
        }
        return out
    }

    /// `sl`/`tl` are Google codes (`TranslationLanguages.googleCode`).
    public static func request(texts: [String], sl: String, tl: String) -> TranslationGoogleRequest {
        TranslationGoogleRequest(
            method: "POST",
            url: urlTemplate.replacingOccurrences(of: "{sl}", with: percentEncode(sl))
                .replacingOccurrences(of: "{tl}", with: percentEncode(tl)),
            contentType: contentType,
            body: "q=" + percentEncode(texts.joined(separator: separator))
        )
    }

    /// Splits at `|||` (WS allowed between the bars) and trims each part.
    public static func splitSeparated(_ text: String) -> [String] {
        let s = Array(text.unicodeScalars)
        var parts: [String] = []
        var cur = String.UnicodeScalarView()
        var i = 0
        while i < s.count {
            if s[i] == "|" {
                var pipes = 0
                var j = i
                var k = i
                while j < s.count, pipes < 3 {
                    if s[j] == "|" {
                        pipes += 1
                        j += 1
                        k = j
                    } else if TranslationText.isWS(s[j]) {
                        j += 1
                    } else {
                        break
                    }
                }
                if pipes == 3 {
                    parts.append(String(cur))
                    cur = String.UnicodeScalarView()
                    i = k
                    continue
                }
            }
            cur.append(s[i])
            i += 1
        }
        parts.append(String(cur))
        return parts.map(TranslationText.trim)
    }

    public static func parse(
        body: String,
        count: Int
    ) -> Result<(texts: [String], detected: String?), TranslationGoogleError> {
        guard let data = try? JSONSerialization.jsonObject(with: Data(body.utf8), options: .fragmentsAllowed) as? [Any],
              let chunks = data.first as? [Any]
        else { return .failure(.invalidResponse) }
        var t = ""
        for c in chunks {
            if let a = c as? [Any], let s = a.first as? String {
                t += s
            }
        }
        let detected = data.count > 2 ? data[2] as? String : nil
        let parts = splitSeparated(TranslationText.normalizeNewlines(t))
        guard parts.count == count else { return .failure(.separatorMismatch) }
        return .success((parts, detected))
    }
}
