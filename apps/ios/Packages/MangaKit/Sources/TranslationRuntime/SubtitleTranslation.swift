import Foundation
import TranslationCore

/// One subtitle file being translated cue by cue. Build it from the file's text, translate (in any order of cues),
/// and `output()` writes the file in its own format with what is done so far; cues not reached keep their text.
public struct SubtitleTranslationJob: Sendable {
    public let file: TranslationSubtitleFile
    public let format: TranslationFormat
    public let rawCues: [String]
    public let segments: [TranslationSegment]
    public private(set) var done: [Int: String] = [:]

    public init(text: String, format: TranslationFormat) {
        self.format = format
        file = TranslationSubtitleFile(text: text, format: format)
        rawCues = file.cues
        segments = rawCues.map { TranslationSegments.protect($0, format: format) }
    }

    public var cueCount: Int {
        rawCues.count
    }

    /// Cue indices in the order to translate: from `start`, then the ones before it.
    public func order(from start: Int) -> [Int] {
        let s = min(max(0, start), max(0, cueCount - 1))
        return Array(s ..< cueCount) + Array(0 ..< s)
    }

    public mutating func record(_ translated: [Int: String]) {
        for (i, t) in translated {
            done[i] = t
        }
    }

    /// The file with the translated cues put back (through `restore`).
    public func output() -> String {
        var texts = rawCues
        for (i, t) in done where segments.indices.contains(i) {
            texts[i] = TranslationSegments.restore(segments[i], translated: t, format: format)
        }
        return file.write(texts)
    }

    /// Cues that are translated starting at cue 0 without a gap, for "Translated up to".
    public var contiguousFrom0: Int {
        var n = 0
        while done[n] != nil || TranslationText.trim(segments[safe: n]?.text ?? "").isEmpty, n < cueCount {
            n += 1
        }
        return n
    }
}

private extension Array {
    subscript(safe i: Int) -> Element? {
        indices.contains(i) ? self[i] : nil
    }
}
