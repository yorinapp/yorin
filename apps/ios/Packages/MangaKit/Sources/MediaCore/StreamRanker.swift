import Foundation

/// Which file size comes first among streams of the same quality and cache state.
public enum SizePreference: String, Sendable, Hashable {
    case larger, smaller
}

public struct StreamPreferences: Sendable, Hashable {
    public var kind: StreamKind?
    public var audioLang: String?
    /// The stream label the user last picked for this title.
    public var rememberedLabel: String?
    /// Preferred height in pixels (720, 1080 …).
    public var quality: Int?
    /// Whether the playback engine can open MKV (iOS without the MPV engine cannot).
    public var supportsMKV: Bool
    public var sizePreference: SizePreference

    public init(
        kind: StreamKind? = nil,
        audioLang: String? = nil,
        rememberedLabel: String? = nil,
        quality: Int? = nil,
        supportsMKV: Bool,
        sizePreference: SizePreference = .larger
    ) {
        self.kind = kind
        self.audioLang = audioLang
        self.rememberedLabel = rememberedLabel
        self.quality = quality
        self.supportsMKV = supportsMKV
        self.sizePreference = sizePreference
    }
}

public struct RankedStream: Sendable, Hashable {
    public var stream: MediaStream
    public var supported: Bool

    public init(stream: MediaStream, supported: Bool) {
        self.stream = stream
        self.supported = supported
    }

    /// Autoplay and failover may pick it: supported and not an uncached debrid stream.
    public var autoplay: Bool {
        supported && !stream.isUncachedDebrid
    }
}

/// Orders streams for autoplay and failover. Keys, most important first: uncached debrid last, engine support,
/// preferred kind (the title's Sub / Dub choice beats a remembered server of the other kind), remembered label,
/// preferred audio language, quality, cached debrid first, size (`sizePreference`, unknown last), container (HLS,
/// MP4, MKV, unknown), then source order (`docs/streaming-reliability.md`, "Ranking").
public enum StreamRanker {
    public static func isSupported(_ container: StreamContainer, supportsMKV: Bool) -> Bool {
        container != .mkv || supportsMKV
    }

    /// Height from a quality label ("1080p", "720", "4K", "2160p HDR"); nil for "auto" and unreadable labels.
    public static func qualityHeight(_ quality: String?) -> Int? {
        guard let lower = quality?.lowercased() else { return nil }
        if lower.contains("4k") {
            return 2160
        }
        var digits = ""
        for char in lower {
            if char.isASCII, char.isNumber {
                digits.append(char)
            } else if (3 ... 4).contains(digits.count) {
                break
            } else {
                digits = ""
            }
        }
        return (3 ... 4).contains(digits.count) ? Int(digits) : nil
    }

    /// Adaptive streams ("auto", "adaptive", "multi").
    public static func isAuto(_ quality: String?) -> Bool {
        guard let lower = quality?.lowercased() else { return false }
        return lower.contains("auto") || lower.contains("adaptive") || lower.contains("multi")
    }

    public static func rank(_ streams: [MediaStream], preferences prefs: StreamPreferences) -> [RankedStream] {
        let keyed = streams.enumerated().map { index, stream in
            (key: sortKey(stream, prefs: prefs) + [index], stream: stream)
        }
        return keyed
            .sorted { $0.key.lexicographicallyPrecedes($1.key) }
            .map { RankedStream(
                stream: $0.stream,
                supported: isSupported($0.stream.container, supportsMKV: prefs.supportsMKV)
            ) }
    }

    static func sortKey(_ stream: MediaStream, prefs: StreamPreferences) -> [Int] {
        let supported = isSupported(stream.container, supportsMKV: prefs.supportsMKV)
        let remembered = prefs.rememberedLabel != nil && stream.label == prefs.rememberedLabel
        let kind = SubDubChoice.matchRank(stream, wanted: prefs.kind == .raw ? nil : prefs.kind)
        let raw = prefs.kind == .raw && stream.kind != .raw ? 1 : 0
        let lang = prefs.audioLang != nil && MediaLanguage.matches(stream.audioLang, prefs.audioLang)
        let containerRank = switch stream.container {
        case .hls: 0
        case .mp4: 1
        case .mkv: 2
        case .unknown: 3
        }
        let sizeKey: [Int] = switch (stream.sizeBytes, prefs.sizePreference) {
        case let (size?, .larger): [0, -Int(size)]
        case let (size?, .smaller): [0, Int(size)]
        case (nil, _): [1, 0]
        }
        return [stream.isUncachedDebrid ? 1 : 0, supported ? 0 : 1, kind, raw, remembered ? 0 : 1, lang ? 0 : 1]
            + qualityKey(stream.quality, preferred: prefs.quality) + [stream.cached == true ? 0 : 1] + sizeKey
            + [containerRank]
    }

    /// Without a preference: auto first, then higher first, unknown last. With one: closest first (higher wins a
    /// tie), auto right after an exact match, unknown last.
    static func qualityKey(_ quality: String?, preferred: Int?) -> [Int] {
        let auto = isAuto(quality)
        let height = qualityHeight(quality)
        guard let preferred else {
            if auto {
                return [0, 0, 0]
            }
            if let height {
                return [0, 1, -height]
            }
            return [0, 2, 0]
        }
        if let height, !auto {
            return [abs(height - preferred), 0, -height]
        }
        if auto {
            return [0, 1, 0]
        }
        return [Int.max, 2, 0]
    }
}
