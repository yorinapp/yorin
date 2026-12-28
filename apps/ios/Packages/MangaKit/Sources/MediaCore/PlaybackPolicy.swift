import Foundation

/// What the player does when a stream fails, starts slowly or stalls (`docs/streaming-reliability.md`, "Playback
/// errors"; fixture `playback/error-policy.json`). Pure: the player feeds it facts and acts on the answer.
public enum PlaybackPolicy {
    public enum FailureKind: String, Sendable, Hashable {
        case network, timeout, reset, http, decoder, unsupported
    }

    public enum Phase: String, Sendable, Hashable {
        case starting, playing
    }

    public enum Action: String, Sendable, Hashable {
        /// Reopen the same stream at the same position.
        case retry
        /// Rebuild the engine, then reopen the same stream at the same position.
        case rebuild
        /// Open the same stream in the other engine.
        case switchEngine
        /// Ask the stream's add-on again for a fresh link, then reopen at the same position.
        case refreshLink
        /// Move on to the next stream.
        case failover
    }

    public struct Failure: Sendable, Hashable {
        public var kind: FailureKind
        public var status: Int?
        public var phase: Phase
        /// Transient retries already made for this stream.
        public var retriesUsed: Int
        public var engineSwitchAvailable: Bool
        public var urlHasExpiringCredentials: Bool
        /// The link was refreshed from the add-on once already.
        public var linkRefreshed: Bool

        public init(
            kind: FailureKind,
            status: Int? = nil,
            phase: Phase,
            retriesUsed: Int = 0,
            engineSwitchAvailable: Bool = false,
            urlHasExpiringCredentials: Bool = false,
            linkRefreshed: Bool = false
        ) {
            self.kind = kind
            self.status = status
            self.phase = phase
            self.retriesUsed = retriesUsed
            self.engineSwitchAvailable = engineSwitchAvailable
            self.urlHasExpiringCredentials = urlHasExpiringCredentials
            self.linkRefreshed = linkRefreshed
        }
    }

    public struct Decision: Sendable, Hashable {
        public var action: Action
        public var delayMs: Int
        /// Only a failover counts against the stream's host in `MirrorHealth`.
        public var recordMirrorFailure: Bool

        public init(action: Action, delayMs: Int, recordMirrorFailure: Bool) {
            self.action = action
            self.delayMs = delayMs
            self.recordMirrorFailure = recordMirrorFailure
        }
    }

    public static let maxRetries = 2
    public static let retryDelayMs = 1500
    public static let noGrowthLimitMs = 20000
    public static let startCapMs = 60000
    public static let longStartCapMs = 90000
    public static let largeFileBytes: Int64 = 15 * 1_073_741_824
    public static let stallSeekAheadMs: Int64 = 500

    /// Permanent: decoder and unsupported-format errors, HTTP 4xx but 408 and 429. Transient: network, timeout,
    /// reset, 5xx, 408, 429 and an HTTP error without a status.
    public static func isPermanent(_ kind: FailureKind, status: Int?) -> Bool {
        switch kind {
        case .decoder, .unsupported:
            true
        case .http:
            status.map { (400 ..< 500).contains($0) && $0 != 408 && $0 != 429 } ?? false
        case .network, .timeout, .reset:
            false
        }
    }

    /// A signed, expiring link: a query parameter named token, sig, signature, expires, exp or X-Amz-* (any case).
    public static func hasExpiringCredentials(_ url: String) -> Bool {
        let beforeFragment = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        guard let mark = beforeFragment.firstIndex(of: "?") else { return false }
        return beforeFragment[beforeFragment.index(after: mark)...].split(separator: "&").contains { part in
            let name = (part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
                .lowercased()
            return ["token", "sig", "signature", "expires", "exp"].contains(name) || name.hasPrefix("x-amz-")
        }
    }

    public static func decide(_ failure: Failure) -> Decision {
        guard isPermanent(failure.kind, status: failure.status) else {
            if failure.retriesUsed < maxRetries {
                return Decision(
                    action: failure.retriesUsed == 0 ? .retry : .rebuild,
                    delayMs: retryDelayMs,
                    recordMirrorFailure: false
                )
            }
            return Decision(action: .failover, delayMs: 0, recordMirrorFailure: true)
        }
        let status = failure.kind == .http ? failure.status : nil
        if status == 403 || status == 410, failure.urlHasExpiringCredentials, !failure.linkRefreshed {
            return Decision(action: .refreshLink, delayMs: 0, recordMirrorFailure: false)
        }
        // A 404 or 410 means the file is gone: another engine can't help.
        if failure.phase == .starting, failure.engineSwitchAvailable, status != 404, status != 410 {
            return Decision(action: .switchEngine, delayMs: 0, recordMirrorFailure: false)
        }
        return Decision(action: .failover, delayMs: 0, recordMirrorFailure: true)
    }

    /// MPEG-TS: the container says so or the URL path ends in `.ts`.
    public static func isMPEGTS(url: String, container: String?) -> Bool {
        if container == "mpegts" {
            return true
        }
        let path = url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first?
            .split(separator: "?", maxSplits: 1, omittingEmptySubsequences: false).first ?? ""
        return path.lowercased().hasSuffix(".ts")
    }

    /// How long a start may take: 90 s for MPEG-TS, files of 15 GiB or more and 4K remuxes, else 60 s.
    public static func startCapMs(
        url: String,
        container: String?,
        sizeBytes: Int64?,
        height: Int?,
        remux: Bool
    ) -> Int {
        let long = isMPEGTS(url: url, container: container) || (sizeBytes ?? 0) >= largeFileBytes
            || ((height ?? 0) >= 2160 && remux)
        return long ? longStartCapMs : startCapMs
    }

    /// The start watchdog: fail after 20 s without buffer growth or at the cap.
    public static func startTimedOut(elapsedMs: Int, sinceBufferGrowthMs: Int, capMs: Int) -> Bool {
        sinceBufferGrowthMs >= noGrowthLimitMs || elapsedMs >= capMs
    }

    public enum StallAction: String, Sendable, Hashable {
        case seekPastBuffer, rebuild, failover
    }

    /// A stall during playback: first seek just past the buffered edge, then rebuild once at the same position,
    /// then fail over. `seekToMs` is nil for failover.
    public static func stall(
        stallsHandled: Int,
        positionMs: Int64,
        bufferedEndMs: Int64
    ) -> (action: StallAction, seekToMs: Int64?) {
        switch stallsHandled {
        case 0: (.seekPastBuffer, max(positionMs, bufferedEndMs) + stallSeekAheadMs)
        case 1: (.rebuild, positionMs)
        default: (.failover, nil)
        }
    }
}

/// The streams automatic failover tries next (`docs/streaming-reliability.md`, "Failover"; fixture
/// `playback/failover.json`): the failed stream's provider first, then the others, each in rank order; streams
/// already tried, uncached debrid streams and another copy of a torrent file already tried from the same provider are
/// left out.
public enum FailoverCandidates {
    public struct Candidate: Sendable, Hashable {
        public var id: String
        public var provider: String
        public var infoHash: String?
        public var fileIdx: Int?
        public var uncachedDebrid: Bool
        public var kind: Kind

        /// Where a stream comes from: extension sources (CloudStream, Aniyomi, mediaApi extensions) are tried first
        /// after the failed provider, then add-on streams (web, debrid), torrents (P2P) last.
        public enum Kind: Int, Sendable, Hashable {
            case extensionSource = 0, addon = 1, torrent = 2

            static let allCases: [Kind] = [.extensionSource, .addon, .torrent]

            public init(name: String?) {
                switch name {
                case "extension": self = .extensionSource
                case "torrent": self = .torrent
                default: self = .addon
                }
            }
        }

        public init(id: String, provider: String, infoHash: String? = nil, fileIdx: Int? = nil,
                    uncachedDebrid: Bool = false, kind: Kind = .addon) {
            self.kind = kind
            self.id = id
            self.provider = provider
            self.infoHash = infoHash
            self.fileIdx = fileIdx
            self.uncachedDebrid = uncachedDebrid
        }

        fileprivate var torrentKey: String? {
            guard let infoHash, !infoHash.isEmpty else { return nil }
            return "\(provider)\u{0}\(infoHash.lowercased())\u{0}\(fileIdx.map(String.init) ?? "-")"
        }
    }

    /// `candidates` in rank order; `failed` counts as tried.
    public static func next(failed: Candidate, candidates: [Candidate], tried: [Candidate]) -> [Candidate] {
        let all = tried + [failed]
        let ids = Set(all.map(\.id))
        let keys = Set(all.compactMap(\.torrentKey))
        let usable = candidates.filter { candidate in
            !ids.contains(candidate.id) && !candidate.uncachedDebrid
                && !(candidate.torrentKey.map(keys.contains) ?? false)
        }
        let others = usable.filter { $0.provider != failed.provider }
        return usable.filter { $0.provider == failed.provider }
            + Candidate.Kind.allCases.flatMap { kind in others.filter { $0.kind == kind } }
    }
}
