import Foundation

/// What a source row of "Watch E5 from" says about the episode: nothing yet, a lookup running, the best quality and
/// how many servers answered, or that the source doesn't have it.
public enum PlaySourceStatus: Equatable, Sendable {
    case unknown
    case checking
    case available(bestQuality: String?, servers: Int)
    case missing

    /// From the source's streams for the episode (nil: the lookup failed or found no entry/episode).
    public static func from(_ streams: [MediaStream]?) -> PlaySourceStatus {
        guard let streams, !streams.isEmpty else { return .missing }
        let best = streams.compactMap { qualityHeight($0.quality) }.max()
        let labels = Set(streams.compactMap { $0.label?.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty })
        return .available(bestQuality: best.map { "\($0)p" }, servers: max(1, labels.count))
    }

    /// "1080p · 3 servers", "Checking…" or "Doesn't have E5"; nil when nothing is known yet.
    public func caption(episode: String) -> String? {
        switch self {
        case .unknown: nil
        case .checking: "Checking…"
        case .missing: "Doesn't have \(episode)"
        case let .available(quality, servers):
            [quality, "\(servers) \(servers == 1 ? "server" : "servers")"].compactMap(\.self).joined(separator: " · ")
        }
    }

    /// The row is dimmed: the source can't play this episode.
    public var isDimmed: Bool {
        self == .missing
    }

    /// 1080 for "1080p", "1080", "FHD 1080p"; nil for "Auto" or no number.
    static func qualityHeight(_ quality: String?) -> Int? {
        guard let quality else { return nil }
        let digits = quality.split { !$0.isNumber }.compactMap { Int($0) }.filter { (120 ... 4320).contains($0) }
        return digits.max()
    }
}
