import Foundation

/// What an engine says went wrong, in the terms `PlaybackPolicy` decides on.
public struct EngineFailureClass: Sendable, Hashable {
    public var kind: PlaybackPolicy.FailureKind
    public var status: Int?

    public init(kind: PlaybackPolicy.FailureKind, status: Int? = nil) {
        self.kind = kind
        self.status = status
    }
}

/// Reads an engine's failure into `EngineFailureClass` (`docs/streaming-reliability.md`, "Playback errors").
public enum PlaybackFailureClassifier {
    /// From the error's text: an HTTP status ("HTTP error 403 Forbidden", "404"), timeouts, resets, connection
    /// trouble, decoder and format errors. Text that says nothing is **unsupported**: a stream the engine can't read
    /// won't read better a second time.
    public static func classify(message: String) -> EngineFailureClass {
        let text = message.lowercased()
        if let status = httpStatus(in: text) {
            return EngineFailureClass(kind: .http, status: status)
        }
        if text.contains("timed out") || text.contains("timeout") {
            return EngineFailureClass(kind: .timeout)
        }
        if text.contains("reset") || text.contains("connection lost") || text.contains("connection was lost")
            || text.contains("broken pipe") || text.contains("ended early") {
            return EngineFailureClass(kind: .reset)
        }
        if ["network", "connection", "offline", "internet", "host", "dns", "unreachable", "tls", "ssl", "stalled"]
            .contains(where: text.contains) {
            return EngineFailureClass(kind: .network)
        }
        if text.contains("decoder") || text.contains("decode") || text.contains("codec") {
            return EngineFailureClass(kind: .decoder)
        }
        return EngineFailureClass(kind: .unsupported)
    }

    /// The first three-digit 4xx or 5xx word in the text.
    static func httpStatus(in text: String) -> Int? {
        for word in text.split(whereSeparator: { !$0.isNumber }) where word.count == 3 {
            if let code = Int(word), (400 ..< 600).contains(code) {
                return code
            }
        }
        return nil
    }

    /// From an `NSError` chain's first (domain, code) that says something: URL loading errors are network, timeout
    /// or reset; CoreMedia's HTTP status codes carry their status; any other media error is the format's.
    public static func classify(domain: String, code: Int) -> EngineFailureClass? {
        switch domain {
        case NSURLErrorDomain:
            switch code {
            case NSURLErrorTimedOut: return EngineFailureClass(kind: .timeout)
            case NSURLErrorNetworkConnectionLost: return EngineFailureClass(kind: .reset)
            case NSURLErrorBadServerResponse: return EngineFailureClass(kind: .http)
            case NSURLErrorUserAuthenticationRequired: return EngineFailureClass(kind: .http, status: 401)
            case NSURLErrorFileDoesNotExist: return EngineFailureClass(kind: .http, status: 404)
            default: return EngineFailureClass(kind: .network)
            }
        case "CoreMediaErrorDomain":
            switch code {
            case -12660: return EngineFailureClass(kind: .http, status: 403)
            case -12661, -12937: return EngineFailureClass(kind: .http, status: 401)
            case -12938: return EngineFailureClass(kind: .http, status: 404)
            case -12939: return EngineFailureClass(kind: .http, status: 410)
            case -12889, -12888: return EngineFailureClass(kind: .network)
            default: return EngineFailureClass(kind: .unsupported)
            }
        default:
            return nil
        }
    }
}

/// Recovery state for one stream while it is retried, refreshed or moved to the other engine (`PlaybackPolicy`
/// takes the counts; this keeps them). A new stream starts a new one.
public struct PlaybackRecovery: Sendable, Hashable {
    public private(set) var retriesUsed = 0
    public private(set) var engineSwitched = false
    public private(set) var linkRefreshed = false
    public private(set) var stallsHandled = 0

    public init() {}

    /// What to do with `failure` of the stream at `url`; counts what the answer uses up.
    public mutating func decide(
        _ failure: EngineFailureClass,
        phase: PlaybackPolicy.Phase,
        engineSwitchPossible: Bool,
        url: String
    ) -> PlaybackPolicy.Decision {
        let decision = PlaybackPolicy.decide(PlaybackPolicy.Failure(
            kind: failure.kind,
            status: failure.status,
            phase: phase,
            retriesUsed: retriesUsed,
            engineSwitchAvailable: engineSwitchPossible && !engineSwitched,
            urlHasExpiringCredentials: PlaybackPolicy.hasExpiringCredentials(url),
            linkRefreshed: linkRefreshed
        ))
        switch decision.action {
        case .retry, .rebuild: retriesUsed += 1
        case .switchEngine: engineSwitched = true
        case .refreshLink: linkRefreshed = true
        case .failover: break
        }
        return decision
    }

    /// A stall during playback; counts it.
    public mutating func stall(positionMs: Int64, bufferedEndMs: Int64) -> (
        action: PlaybackPolicy.StallAction, seekToMs: Int64?
    ) {
        defer { stallsHandled += 1 }
        return PlaybackPolicy.stall(stallsHandled: stallsHandled, positionMs: positionMs, bufferedEndMs: bufferedEndMs)
    }
}

/// Finds a stream again in a fresh answer from its add-on (an expired link refreshed).
public enum StreamRefresh {
    /// Same provider (label) and the same torrent file; else the same provider, quality and kind. Nil when the
    /// add-on no longer lists it.
    public static func match(_ old: MediaStream, in fresh: [MediaStream]) -> MediaStream? {
        let sameProvider = fresh.filter { $0.label == old.label }
        if let hash = old.infoHash?.lowercased(), !hash.isEmpty,
           let found = sameProvider.first(where: { $0.infoHash?.lowercased() == hash && $0.fileIdx == old.fileIdx }) {
            return found
        }
        return sameProvider.first {
            $0.quality == old.quality && $0.kind == old.kind && $0.container == old.container
                && $0.infoHash == nil && old.infoHash == nil
        }
    }
}
