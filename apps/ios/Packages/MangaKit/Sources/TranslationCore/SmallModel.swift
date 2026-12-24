import Foundation

/// Small local models (about 2B parameters and under): one plain request per line, and the rule for "this line
/// failed". Mirrors `yorin-translate/src/small.rs` on desktop; measured in `docs/translation-small-models.md`. The JSON
/// batch prompt of `TranslationLLM` is for hosted models.
public enum SmallModel {
    public struct Turn: Equatable, Sendable {
        public enum Role: String, Sendable { case system, user, assistant }
        public let role: Role
        public let text: String
        public init(_ role: Role, _ text: String) {
            self.role = role
            self.text = text
        }
    }

    /// Why a line was rejected.
    public enum Reject: String, Error, Sendable {
        case empty
        /// Same as the original (a name, a sound or "..." is allowed to stay).
        case identical
        /// Mostly English words in a non-English answer.
        case sourceLanguage = "source-language"
        /// Letters of another script than the target's (Cyrillic for Latin and so on).
        case wrongScript = "wrong-script"
        case tooLong = "too-long"
        /// A placeholder like ⟦1⟧ is missing, duplicated or invented.
        case placeholders
    }

    /// Sampling: no randomness, and a 1.1 penalty on tokens among the last 64 generated (Gemma 3 1B loops on one
    /// word without it).
    public static let repeatPenalty: Float = 1.1
    public static let penaltyWindow = 64

    // MARK: Prompts

    /// The system prompt for one line: nothing but the translation comes back.
    public static func lineSystem(source: String, target: String) -> String {
        "You translate comic dialogue from \(TranslationLanguages.promptName(source)) to "
            + "\(TranslationLanguages.promptName(target)). Reply with the translation only."
    }

    /// The second try: the same prompt, plus a line on the alphabet when the target is written in Latin letters.
    public static func retrySystem(source: String, target: String) -> String {
        var s = lineSystem(source: source, target: target)
        if targetScript(target) == .latin {
            s += " Write in the Latin alphabet only, never in Cyrillic."
        }
        return s
    }

    /// Solved example lines (English original, translation) for the retry; none for languages without a set.
    public static func examples(target: String) -> [(String, String)] {
        switch target {
        case "sr-Latn":
            [
                ("Where are you going?", "Kuda ideš?"),
                ("I won't lose to you!", "Neću izgubiti od tebe!"),
                ("...Understood, Captain.", "...Razumem, kapetane."),
            ]
        case "hr", "bs":
            [
                ("Where are you going?", "Kamo ideš?"),
                ("I won't lose to you!", "Neću izgubiti od tebe!"),
                ("...Understood, Captain.", "...Razumijem, kapetane."),
            ]
        default: []
        }
    }

    /// Upper limit for the answer's tokens: the original's length in characters plus 32.
    public static func maxTokens(for input: String) -> Int {
        input.count + 32
    }

    /// Whether the line has anything to translate (a line of only "...", "?!" or digits is kept without asking).
    public static func needsModel(_ input: String) -> Bool {
        letters(input) > 0
    }

    /// The chat turns of attempt 1 (plain) or 2 (retry: alphabet line and examples) for `input`.
    public static func turns(attempt: Int, source: String, target: String, input: String) -> [Turn] {
        var t: [Turn] = []
        if attempt <= 1 {
            t.append(Turn(.system, lineSystem(source: source, target: target)))
        } else {
            t.append(Turn(.system, retrySystem(source: source, target: target)))
            for (user, answer) in examples(target: target) {
                t.append(Turn(.user, user))
                t.append(Turn(.assistant, answer))
            }
        }
        t.append(Turn(.user, input))
        return t
    }

    // MARK: Scripts

    enum Script { case latin, cyrillic, greek, arabic, hebrew, devanagari, thai, cjk, hangul }

    static func script(of c: Character) -> Script? {
        guard let u = c.unicodeScalars.first?.value else { return nil }
        switch u {
        case 0x41 ... 0x5A, 0x61 ... 0x7A, 0xC0 ... 0x24F, 0x1E00 ... 0x1EFF: return .latin
        case 0x370 ... 0x3FF: return .greek
        case 0x400 ... 0x52F: return .cyrillic
        case 0x590 ... 0x5FF: return .hebrew
        case 0x600 ... 0x6FF, 0x750 ... 0x77F: return .arabic
        case 0x900 ... 0x97F: return .devanagari
        case 0xE00 ... 0xE7F: return .thai
        case 0x3040 ... 0x30FF, 0x3400 ... 0x9FFF: return .cjk
        case 0xAC00 ... 0xD7AF: return .hangul
        default: return nil
        }
    }

    static func targetScript(_ target: String) -> Script {
        let base = target.split(separator: "-").first.map(String.init) ?? target
        switch base {
        case "ru", "uk", "bg", "be", "mk", "kk", "mn": return .cyrillic
        case "sr": return target.contains("Latn") ? .latin : .cyrillic
        case "el": return .greek
        case "ar", "fa", "ur": return .arabic
        case "he": return .hebrew
        case "hi", "mr", "ne": return .devanagari
        case "th": return .thai
        case "zh", "ja": return .cjk
        case "ko": return .hangul
        default: return .latin
        }
    }

    // MARK: Checking a line

    /// Common English words that are not also common words of the Slavic, Romance or Germanic targets.
    private static let english: Set<String> = [
        "the", "you", "and", "is", "are", "was", "were", "it", "this", "that", "what", "why", "how", "who", "where",
        "when", "i'm", "i'll", "i've", "i'd", "don't", "can't", "won't", "didn't", "isn't", "not", "with", "for",
        "have",
        "has", "will", "we", "they", "he", "she", "my", "your", "his", "her", "of", "at", "be", "been", "but", "if",
        "just", "from", "out", "up", "there", "here", "now", "get", "go", "let", "let's", "stop", "wait", "run", "help",
        "please", "sorry", "thank", "thanks", "yes", "all", "one", "did", "does", "come", "want", "know", "see", "look",
        "take", "can", "would", "could", "should", "about", "never", "really", "going", "gonna", "back", "an", "or",
        "me", "us", "them", "our", "their", "its", "than", "then", "too", "very", "more", "some", "any", "no",
    ]
    /// Words that are English and also a word of some target language: they do not count.
    private static let ambiguous: Set<String> = [
        "me", "no", "on", "a", "i", "to", "do", "so", "in", "an", "or", "us", "all", "one", "can",
    ]

    static func words(_ s: String) -> [String] {
        var out: [String] = []
        var cur = ""
        func flush() {
            let w = cur.trimmingCharacters(in: CharacterSet(charactersIn: "'"))
                .replacingOccurrences(of: "\u{2019}", with: "'").lowercased()
            if !w.isEmpty {
                out.append(w)
            }
            cur = ""
        }
        for c in s {
            if c.isLetter || c.isNumber || c == "'" || c == "\u{2019}" {
                cur.append(c)
            } else {
                flush()
            }
        }
        flush()
        return out
    }

    private static func englishShare(_ text: String) -> Double {
        let w = words(text)
        if w.isEmpty {
            return 0
        }
        let n = w.count { english.contains($0) && !ambiguous.contains($0) }
        return Double(n) / Double(w.count)
    }

    static func letters(_ s: String) -> Int {
        s.count { $0.isLetter }
    }

    private static func normalized(_ s: String) -> String {
        String(s.filter { $0.isLetter || $0.isNumber }).lowercased()
    }

    private static func placeholders(_ s: String) -> [String] {
        var out: [String] = []
        var rest = Substring(s)
        while let a = rest.firstIndex(of: "\u{27E6}") {
            guard let b = rest[a...].firstIndex(of: "\u{27E7}") else { break }
            out.append(String(rest[a ... b]))
            rest = rest[rest.index(after: b)...]
        }
        return out.sorted()
    }

    /// What a model adds around the translation: quotes, a "Translation:" label, a trailing note, code fences.
    public static func cleanLine(_ reply: String) -> String {
        var s = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if s.hasPrefix("```") {
            s = s.trimmingCharacters(in: CharacterSet(charactersIn: "`"))
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        for label in ["Translation:", "Prijevod:", "Prevod:", "Translated:"] where s.hasPrefix(label) {
            s = String(s.dropFirst(label.count)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        // A note on a new line ("(Note: …)", "Explanation: …") is not part of the line.
        if let r = s.range(of: "\n\n") {
            s = String(s[s.startIndex ..< r.lowerBound])
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        let chars = Array(s)
        if chars.count > 2 {
            let first = chars[0], last = chars[chars.count - 1]
            let pairs: [(Character, Character)] = [
                ("\"", "\""), ("\u{201C}", "\u{201D}"), ("\u{201E}", "\u{201C}"), ("\u{201E}", "\u{201D}"),
            ]
            if pairs.contains(where: { $0.0 == first && $0.1 == last }), !chars[1 ..< chars.count - 1].contains(first) {
                s = String(chars[1 ..< chars.count - 1])
            }
        }
        return s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Checks one translated line and returns it cleaned (and in the target's script for `sr-Latn`), or why it
    /// failed. `input` is the original text of the line.
    public static func validate(
        input: String,
        output: String,
        source: String,
        target: String
    ) -> Result<String, Reject> {
        let raw = cleanLine(output)
        let out = TranslationLanguages.scriptOutput(raw, target: target)
        if out.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return .failure(.empty)
        }
        if placeholders(input) != placeholders(out) {
            return .failure(.placeholders)
        }
        let want = targetScript(target)
        var right = 0, wrong = 0
        for c in raw {
            guard let s = script(of: c) else { continue }
            if s == want {
                right += 1
            } else {
                wrong += 1
            }
        }
        // Latin targets take no other letters at all; the others tolerate a name or two in Latin letters.
        if wrong > 0, want == .latin || wrong > right || right == 0 {
            return .failure(.wrongScript)
        }
        if out.count > input.count * 3 + 24 {
            return .failure(.tooLong)
        }
        let inputWords = words(input)
        if normalized(input) == normalized(out) {
            // A name, a sound or "..." may stay as it is; a sentence or a plain English word may not.
            let plainWord = source == "en" && inputWords.count == 1 && english.contains(inputWords[0])
            if letters(input) > 0, !plainWord, inputWords.count >= 2 || targetScript(target) != .latin {
                return .failure(.identical)
            }
            if plainWord, source == "en", !target.hasPrefix("en") {
                return .failure(.identical)
            }
            return .success(out)
        }
        if letters(out) >= 6, englishShare(out) >= 0.5, source == "en", !target.hasPrefix("en") {
            return .failure(.sourceLanguage)
        }
        return .success(out)
    }
}
