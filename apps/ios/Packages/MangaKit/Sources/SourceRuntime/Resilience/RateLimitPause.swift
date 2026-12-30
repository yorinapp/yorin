import Foundation

/// The per-host rate-limit pause (README section 4). Pure: time is passed in.
public struct RateLimitPause: Sendable {
    public enum Kind: String, Sendable { case browse, download }

    public enum Answer: Equatable, Sendable {
        case send
        case waitUntil(Double)
        case fail(pausedUntil: Double, seconds: Int)
        case done
        case retryAt(Double)
    }

    private var pausedUntil: [String: Double] = [:]

    public init() {}

    public mutating func request(host: String, kind: Kind, at time: Double) -> Answer {
        guard let until = pausedUntil[host], time < until else { return .send }
        return kind == .download ? .waitUntil(until) : failure(until, at: time)
    }

    /// A response arrived. `attempt` counts from 1.
    public mutating func response(
        host: String,
        kind: Kind,
        attempt: Int,
        status: Int,
        headers: [String: String],
        at time: Double
    ) -> Answer {
        let outcome = SourceResilience.classify(status: status, headers: headers, body: Data())
        guard case let .rateLimited(seconds) = outcome else { return .done }
        let until = max(pausedUntil[host] ?? -.infinity, time + Double(seconds))
        pausedUntil[host] = until
        if kind == .download, attempt <= ResilienceTimings.downloadRetriesAfterPause {
            return .retryAt(until)
        }
        return failure(until, at: time)
    }

    /// Seconds left in `host`'s pause, if paused.
    public func secondsLeft(host: String, at time: Double) -> Int? {
        guard let until = pausedUntil[host], time < until else { return nil }
        return Int((until - time).rounded(.up))
    }

    public func until(host: String) -> Double? {
        pausedUntil[host]
    }

    private func failure(_ until: Double, at time: Double) -> Answer {
        .fail(pausedUntil: until, seconds: Int((until - time).rounded(.up)))
    }
}
