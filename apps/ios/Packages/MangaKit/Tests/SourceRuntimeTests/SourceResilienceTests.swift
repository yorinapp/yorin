import Foundation
import Testing
@testable import SourceRuntime

/// `contracts/fixtures/sources/resilience`: every case file, through the pure rules.
struct SourceResilienceTests {
    private func load(_ name: String) throws -> [String: Any] {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        url.appendPathComponent("contracts/fixtures/sources/resilience/\(name)")
        let data = try Data(contentsOf: url)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    private func cases(_ file: [String: Any]) throws -> [[String: Any]] {
        try #require(file["cases"] as? [[String: Any]])
    }

    private func number(_ any: Any?) -> Double {
        (any as? NSNumber)?.doubleValue ?? 0
    }

    private func iso(_ string: String) -> Date {
        ISO8601DateFormatter().date(from: string) ?? Date()
    }

    @Test func timingsMatchTheFixture() throws {
        let file = try load("timings.json")
        #expect(number(file["hiddenAttemptSeconds"]) == ResilienceTimings.hiddenAttemptSeconds)
        #expect(number(file["dismissCooldownSeconds"]) == ResilienceTimings.dismissCooldownSeconds)
        #expect(Int(number(file["defaultRetryAfterSeconds"])) == ResilienceTimings.defaultRetryAfterSeconds)
        #expect(Int(number(file["minRetryAfterSeconds"])) == ResilienceTimings.minRetryAfterSeconds)
        #expect(Int(number(file["maxRetryAfterSeconds"])) == ResilienceTimings.maxRetryAfterSeconds)
        #expect(Int(number(file["downloadRetriesAfterPause"])) == ResilienceTimings.downloadRetriesAfterPause)
        #expect(Int(number(file["bodySniffBytes"])) == ResilienceTimings.bodySniffBytes)
    }

    @Test func classify() throws {
        let file = try load("classify-cases.json")
        let now = try iso(#require(file["now"] as? String))
        for entry in try cases(file) {
            let headers = entry["headers"] as? [String: String] ?? [:]
            let body = Data((entry["body"] as? String ?? "").utf8)
            let got = SourceResilience.classify(
                status: Int(number(entry["status"])), headers: headers, body: body, now: now
            )
            let expected = try #require(entry["expected"] as? [String: Any])
            let want: ResponseOutcome = switch expected["kind"] as? String {
            case "ok": .ok
            case "challenge": .challenge
            case "blocked": .blocked
            case "rateLimited": .rateLimited(retryAfterSeconds: Int(number(expected["retryAfterSeconds"])))
            default: .httpError(status: Int(number(expected["status"])))
            }
            #expect(got == want, Comment(rawValue: entry["name"] as? String ?? ""))
        }
    }

    @Test func challengeSolved() throws {
        let file = try load("solved-cases.json")
        let now = number(file["now"])
        for entry in try cases(file) {
            let cookies = (entry["cookies"] as? [[String: Any]] ?? []).map {
                SourceResilience.Cookie(
                    name: $0["name"] as? String ?? "", value: $0["value"] as? String ?? "",
                    domain: $0["domain"] as? String ?? "", expires: ($0["expires"] as? NSNumber)?.doubleValue
                )
            }
            let url = try #require(URL(string: entry["url"] as? String ?? ""))
            let got = SourceResilience.challengeSolved(
                cookies: cookies, url: url, before: entry["before"] as? String, now: now
            )
            #expect(got == (entry["expected"] as? Bool), Comment(rawValue: entry["name"] as? String ?? ""))
        }
    }

    @Test func gate() throws {
        for entry in try cases(load("gate-cases.json")) {
            var gate = ChallengeGate()
            for event in entry["events"] as? [[String: Any]] ?? [] {
                let host = event["host"] as? String ?? ""
                let id = event["id"] as? String ?? ""
                let time = number(event["t"])
                let got: ChallengeGate.Answer = switch event["op"] as? String {
                case "request": gate.request(host: host, id: id, at: time)
                case "challenge": gate.challenge(
                        host: host,
                        id: id,
                        retried: event["retried"] as? Bool ?? false,
                        at: time
                    )
                case "tick": gate.tick(host: host, at: time)
                case "cleared": gate.cleared(host: host, at: time)
                default: gate.dismissed(host: host, at: time)
                }
                let expected = try #require(event["expected"] as? [String: Any])
                let ids = expected["ids"] as? [String] ?? []
                let want: ChallengeGate.Answer = switch expected["action"] as? String {
                case "send": .send
                case "wait": .wait
                case "fail": .fail
                case "startHidden": .startHidden
                case "showSheet": .showSheet
                case "retry": .retry(ids: ids)
                case "failQueued": .failQueued(ids: ids, cooldownUntil: number(expected["cooldownUntil"]))
                default: .none
                }
                #expect(got == want, Comment(rawValue: "\(entry["name"] ?? "") @\(time)"))
            }
        }
    }

    @Test func rateLimitPause() throws {
        for entry in try cases(load("rate-limit-cases.json")) {
            var pause = RateLimitPause()
            for event in entry["events"] as? [[String: Any]] ?? [] {
                let host = event["host"] as? String ?? ""
                let kind = RateLimitPause.Kind(rawValue: event["kind"] as? String ?? "") ?? .browse
                let time = number(event["t"])
                let got: RateLimitPause.Answer = if event["op"] as? String == "request" {
                    pause.request(host: host, kind: kind, at: time)
                } else {
                    pause.response(
                        host: host, kind: kind, attempt: Int(number(event["attempt"])),
                        status: Int(number(event["status"])),
                        headers: event["headers"] as? [String: String] ?? [:], at: time
                    )
                }
                let expected = try #require(event["expected"] as? [String: Any])
                let want: RateLimitPause.Answer = switch expected["action"] as? String {
                case "send": .send
                case "done": .done
                case "waitUntil": .waitUntil(number(expected["until"]))
                case "retryAt": .retryAt(number(expected["at"]))
                default: .fail(
                        pausedUntil: number(expected["pausedUntil"]),
                        seconds: Int(number((expected["message"] as? [String: Any])?["seconds"]))
                    )
                }
                #expect(got == want, Comment(rawValue: "\(entry["name"] ?? "") @\(time)"))
            }
        }
    }

    @Test func listState() throws {
        for entry in try cases(load("empty-cases.json")) {
            let got = SourceResilience.listState(
                page: Int(number(entry["page"])), itemCount: Int(number(entry["itemCount"])),
                hasSite: entry["hasSite"] as? Bool ?? false
            )
            let expected = try #require(entry["expected"] as? [String: Any])
            #expect(expected["state"] as? String == "\(got)")
            #expect(got.actions.map(\.rawValue) == expected["actions"] as? [String])
        }
    }
}

/// The on-device host's calls through the gate: a 403 whose noted failure is a check is passed and called again; a
/// block page is not offered a check.
struct LocalHostGateTests {
    private final class FakeHost: LocalExtensionHost, @unchecked Sendable {
        var calls = 0
        var failure: LocalHostFailure?
        var failFirst = 1
        func call(_: String, json _: Data) async throws -> Data {
            calls += 1
            if calls <= failFirst {
                throw LocalExtensionError(code: "http", message: "HTTP \(failure?.status ?? 403)")
            }
            return Data("{}".utf8)
        }

        func lastFailure(host _: String) -> LocalHostFailure? {
            failure
        }
    }

    private struct Passes: SourceChallengeResolver {
        func attemptHidden(url _: URL, userAgent _: String, before _: String?, timeout _: Double) async -> Bool {
            true
        }

        func showSheet(url _: URL, userAgent _: String, before _: String?) async -> Bool {
            true
        }
    }

    @Test func aCheckIsPassedAndTheCallRepeated() async throws {
        let coordinator = SourceResilienceCoordinator()
        await coordinator.setResolver(Passes())
        let host = FakeHost()
        host.failure = LocalHostFailure(
            status: 403, headers: ["cf-mitigated": "challenge"], body: "Just a moment..."
        )
        let site = try #require(URL(string: "https://reader.example.org"))
        _ = try await LocalHostGate.call(
            host: host,
            site: site,
            method: "popular",
            json: Data(),
            resilience: coordinator
        )
        #expect(host.calls == 2)
    }

    @Test func aBlockPageIsNotOfferedACheck() async throws {
        let coordinator = SourceResilienceCoordinator()
        await coordinator.setResolver(Passes())
        let host = FakeHost()
        host.failure = LocalHostFailure(status: 403, headers: [:], body: "Sorry, you have been blocked")
        let site = try #require(URL(string: "https://reader.example.org"))
        await #expect(throws: HTTPError.blocked(url: site)) {
            try await LocalHostGate.call(
                host: host,
                site: site,
                method: "popular",
                json: Data(),
                resilience: coordinator
            )
        }
        #expect(host.calls == 1)
    }
}
