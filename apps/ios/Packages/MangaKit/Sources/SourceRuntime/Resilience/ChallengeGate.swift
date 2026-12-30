import Foundation

/// The per-host challenge gate (README section 3): one check at a time, the others queued, a cooldown after a dismiss.
/// Pure: time is passed in, so the same case files drive it.
public struct ChallengeGate: Sendable {
    public enum Answer: Equatable, Sendable {
        case send
        case wait
        case fail
        case startHidden
        case showSheet
        case none
        case retry(ids: [String])
        case failQueued(ids: [String], cooldownUntil: Double)
    }

    private enum Phase { case idle, hidden, visible, cooldown }

    private struct HostState {
        var phase = Phase.idle
        var queue: [String] = []
        var startedAt: Double = 0
        var until: Double = 0
    }

    private var hosts: [String: HostState] = [:]

    public init() {}

    /// A request is about to go out.
    public mutating func request(host: String, id: String, at time: Double) -> Answer {
        var state = current(host, at: time)
        defer { hosts[host] = state }
        switch state.phase {
        case .idle: return .send
        case .cooldown: return .fail
        case .hidden, .visible:
            state.queue.append(id)
            return .wait
        }
    }

    /// An answer was classified as a challenge. `retried`: it was retried after a clearance and met the check again.
    public mutating func challenge(host: String, id: String, retried: Bool = false, at time: Double) -> Answer {
        var state = current(host, at: time)
        defer { hosts[host] = state }
        if state.phase == .cooldown {
            return .fail
        }
        state.queue.append(id)
        if retried {
            return cool(&state, at: time)
        }
        if state.phase == .idle {
            state.phase = .hidden
            state.startedAt = time
            return .startHidden
        }
        return .wait
    }

    public mutating func tick(host: String, at time: Double) -> Answer {
        var state = current(host, at: time)
        defer { hosts[host] = state }
        if state.phase == .hidden, time - state.startedAt >= ResilienceTimings.hiddenAttemptSeconds {
            state.phase = .visible
            return .showSheet
        }
        return .none
    }

    /// `challengeSolved` became true.
    public mutating func cleared(host: String, at time: Double) -> Answer {
        var state = current(host, at: time)
        defer { hosts[host] = state }
        let ids = state.queue
        state = HostState()
        return .retry(ids: ids)
    }

    /// The user closed the sheet, or the sheet ended still on a check.
    public mutating func dismissed(host: String, at time: Double) -> Answer {
        var state = current(host, at: time)
        defer { hosts[host] = state }
        return state.phase == .visible ? cool(&state, at: time) : .none
    }

    /// Whether `host` is cooling down after a dismiss.
    public func isCoolingDown(host: String, at time: Double) -> Bool {
        guard let state = hosts[host], state.phase == .cooldown else { return false }
        return time < state.until
    }

    private func current(_ host: String, at time: Double) -> HostState {
        var state = hosts[host] ?? HostState()
        if state.phase == .cooldown, time >= state.until {
            state = HostState()
        }
        return state
    }

    private func cool(_ state: inout HostState, at time: Double) -> Answer {
        let ids = state.queue
        let until = time + ResilienceTimings.dismissCooldownSeconds
        state = HostState(phase: .cooldown, queue: [], startedAt: 0, until: until)
        return .failQueued(ids: ids, cooldownUntil: until)
    }
}
