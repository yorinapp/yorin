import CryptoKit
import Foundation

/// Request batching (README, "Batches").
public struct TranslationBatchOptions: Equatable, Sendable {
    public var maxChars: Int
    public var maxSegments: Int
    public var contextLines: Int
    public var separatorCost: Int

    public init(maxChars: Int, maxSegments: Int, contextLines: Int, separatorCost: Int) {
        self.maxChars = maxChars
        self.maxSegments = maxSegments
        self.contextLines = contextLines
        self.separatorCost = separatorCost
    }

    /// Google free: about 4,500 characters a request, joined with `\n|||\n`.
    public static let online = Self(maxChars: 4500, maxSegments: 100, contextLines: 0, separatorCost: 5)
    /// LLM providers: 40 segments or 6,000 characters, with the 3 lines before as context.
    public static let llm = Self(maxChars: 6000, maxSegments: 40, contextLines: 3, separatorCost: 0)
    public static let deepl = Self(maxChars: 4500, maxSegments: 50, contextLines: 0, separatorCost: 0)

    public static func preset(_ name: String) -> Self? {
        switch name {
        case "online": online
        case "llm": llm
        case "deepl": deepl
        default: nil
        }
    }
}

public struct TranslationSegmentText: Equatable, Sendable {
    public var id: Int
    public var text: String

    public init(id: Int, text: String) {
        self.id = id
        self.text = text
    }
}

public struct TranslationBatch: Equatable, Sendable {
    public var ids: [Int]
    public var chars: Int
    public var contextIds: [Int]

    public init(ids: [Int], chars: Int, contextIds: [Int]) {
        self.ids = ids
        self.chars = chars
        self.contextIds = contextIds
    }
}

public enum TranslationBatching {
    public static func batch(
        _ segments: [TranslationSegmentText],
        options o: TranslationBatchOptions
    ) -> [TranslationBatch] {
        let items = segments.filter { !TranslationText.trim($0.text).isEmpty }
        var groups: [([Int], Int)] = []
        var cur: [Int] = []
        var chars = 0
        for s in items {
            let n = TranslationText.length(s.text)
            var add = n + (cur.isEmpty ? 0 : o.separatorCost)
            if !cur.isEmpty, chars + add > o.maxChars || cur.count + 1 > o.maxSegments {
                groups.append((cur, chars))
                cur = []
                chars = 0
                add = n
            }
            cur.append(s.id)
            chars += add
        }
        if !cur.isEmpty {
            groups.append((cur, chars))
        }
        var out: [TranslationBatch] = []
        var pos = 0
        for (ids, chars) in groups {
            let context = o.contextLines > 0 ? items[max(0, pos - o.contextLines) ..< pos].map(\.id) : []
            pos += ids.count
            out.append(TranslationBatch(ids: ids, chars: chars, contextIds: context))
        }
        return out
    }

    /// One text per segment: its translation, or its own text.
    public static func assemble(_ segments: [TranslationSegmentText], translated: [Int: String]) -> [String] {
        segments.map { translated[$0.id] ?? $0.text }
    }
}

public enum TranslationCache {
    /// Hex SHA-256 of the trimmed text, languages, engine and model joined with U+001F (README, "Cache key").
    public static func key(text: String, source: String, target: String, engine: String, model: String) -> String {
        let joined = [TranslationText.trim(TranslationText.normalizeNewlines(text)), source, target, engine, model]
            .joined(separator: "\u{1F}")
        return SHA256.hash(data: Data(joined.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
