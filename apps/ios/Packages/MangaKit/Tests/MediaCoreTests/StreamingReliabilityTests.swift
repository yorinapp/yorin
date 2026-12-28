import Foundation
import Testing
@testable import MediaCore

/// `docs/streaming-reliability.md`: routes, manifest answers, stream facts and fields, the TorBox file pick, the
/// playback error policy and failover candidates, from the shared fixtures.
struct StreamingReliabilityTests {
    private func cases(_ path: String, _ key: String = "cases") throws -> [[String: Any]] {
        JSONValue.array(try Fixtures.json(path)[key]).compactMap(JSONValue.object)
    }

    @Test func routesKeepTheManifestQuery() throws {
        for item in try cases("stremio/routes.json") {
            let manifest = try #require(JSONValue.string(item["manifestUrl"]))
            let extras = JSONValue.array(item["extras"]).compactMap { pair -> StremioExtraValue? in
                guard let pair = pair as? [String] else { return nil }
                return (pair[0], pair[1])
            }
            let name = JSONValue.string(item["_case"]) ?? ""
            #expect(StremioRoutes.transportBase(manifestURL: manifest) == JSONValue.string(item["base"]), "\(name)")
            #expect(
                StremioRoutes.url(
                    base: manifest,
                    resource: JSONValue.string(item["resource"]) ?? "",
                    type: JSONValue.string(item["type"]) ?? "",
                    id: JSONValue.string(item["id"]) ?? "",
                    extras: extras
                ) == JSONValue.string(item["url"]),
                "\(name)"
            )
        }
    }

    @Test func manifestAnswersOverEveryEntry() throws {
        for item in try cases("stremio/manifest-answers.json") {
            let data = try JSONSerialization.data(withJSONObject: try #require(item["manifest"]))
            let manifest = try #require(StremioManifest.parse(data))
            for case let query as [String: Any] in JSONValue.array(item["queries"]) {
                let answers = manifest.answers(
                    resource: JSONValue.string(query["resource"]) ?? "",
                    type: JSONValue.string(query["type"]) ?? "",
                    id: JSONValue.string(query["id"])
                )
                #expect(answers == JSONValue.bool(query["answers"]), "\(item["_case"] ?? "") \(query)")
            }
        }
    }

    @Test func streamFacts() throws {
        for row in try cases("stremio/stream-facts.json", "rows") {
            let stream = try #require(JSONValue.object(row["stream"]))
            let hints = JSONValue.object(stream["behaviorHints"]) ?? [:]
            let facts = StreamFacts.parse(
                name: JSONValue.string(stream["name"]),
                title: JSONValue.string(stream["title"]),
                description: JSONValue.string(stream["description"]),
                filename: JSONValue.string(hints["filename"]),
                videoSize: JSONValue.int64(hints["videoSize"])
            )
            let want = try #require(JSONValue.object(row["facts"]))
            let name = JSONValue.string(row["_case"]) ?? ""
            #expect(facts.debrid == JSONValue.string(want["debrid"]), "\(name)")
            #expect(facts.cached == want["cached"] as? Bool, "\(name)")
            #expect(facts.sizeBytes == JSONValue.int64(want["sizeBytes"]), "\(name)")
            #expect(facts.resolution == JSONValue.string(want["resolution"]), "\(name)")
            #expect(facts.hdr.rawValue == JSONValue.string(want["hdr"]), "\(name)")
            #expect(facts.codec.rawValue == JSONValue.string(want["codec"]), "\(name)")
            #expect(facts.tenBit == JSONValue.bool(want["tenBit"]), "\(name)")
            #expect(facts.audio == JSONValue.array(want["audio"]).compactMap(JSONValue.string), "\(name)")
            #expect(facts.languages == JSONValue.array(want["languages"]).compactMap(JSONValue.string), "\(name)")
        }
    }

    @Test func streamFields() throws {
        let fixture = try Fixtures.json("stremio/stream-fields.json")
        let data = try JSONSerialization.data(withJSONObject: try #require(fixture["response"]))
        let streams = StremioParser.streams(data)
        let expected = JSONValue.array(fixture["expected"]).compactMap(JSONValue.object)
        #expect(streams.count == expected.count)
        for (stream, want) in zip(streams, expected) {
            #expect(stream.headers == want["requestHeaders"] as? [String: String])
            #expect(stream.responseHeaders == want["responseHeaders"] as? [String: String])
            let subtitles = JSONValue.array(want["subtitles"]).compactMap(JSONValue.object)
            #expect(stream.subtitles.map(\.url) == subtitles.compactMap { JSONValue.string($0["url"]) })
            #expect(stream.subtitles.map(\.lang) == subtitles.map { JSONValue.string($0["lang"]) })
            #expect(stream.subtitles.map(\.label) == subtitles.map { JSONValue.string($0["label"]) })
        }
    }

    @Test func torBoxPick() throws {
        let fixture = try Fixtures.json("torbox/pick.json")
        let torrents = try #require(JSONValue.object(fixture["torrents"]))
        for item in JSONValue.array(fixture["cases"]).compactMap(JSONValue.object) {
            let files = JSONValue.array(torrents[JSONValue.string(item["torrent"]) ?? ""]).compactMap(JSONValue.object)
                .map {
                    TorBoxFile(
                        id: JSONValue.int64($0["id"]) ?? -1,
                        name: JSONValue.string($0["name"]) ?? "",
                        size: JSONValue.int64($0["size"]) ?? 0
                    )
                }
            let episode = (item["episode"] as? [NSNumber]).map { (season: $0[0].intValue, number: $0[1].intValue) }
            let picked = TorBoxFilePicker.pick(
                files,
                fileIdx: JSONValue.int(item["fileIdx"]),
                filename: JSONValue.string(item["filename"]),
                episode: episode
            )
            #expect(picked == JSONValue.int64(item["fileId"]), "\(item["_case"] ?? "")")
        }
    }

    @Test func playbackErrorPolicy() throws {
        let fixture = try Fixtures.json("playback/error-policy.json")
        func kind(_ value: Any?) throws -> PlaybackPolicy.FailureKind {
            try #require(PlaybackPolicy.FailureKind(rawValue: JSONValue.string(value) ?? ""))
        }
        for item in JSONValue.array(fixture["classify"]).compactMap(JSONValue.object) {
            #expect(
                try PlaybackPolicy.isPermanent(kind(item["kind"]), status: JSONValue.int(item["status"]))
                    == JSONValue.bool(item["permanent"]),
                "\(item)"
            )
        }
        for item in JSONValue.array(fixture["expiringCredentials"]).compactMap(JSONValue.object) {
            let url = JSONValue.string(item["url"]) ?? ""
            #expect(PlaybackPolicy.hasExpiringCredentials(url) == JSONValue.bool(item["expiring"]), "\(url)")
        }
        for item in JSONValue.array(fixture["decide"]).compactMap(JSONValue.object) {
            let input = try #require(JSONValue.object(item["input"]))
            let want = try #require(JSONValue.object(item["expect"]))
            let decision = try PlaybackPolicy.decide(PlaybackPolicy.Failure(
                kind: kind(input["kind"]),
                status: JSONValue.int(input["status"]),
                phase: #require(PlaybackPolicy.Phase(rawValue: JSONValue.string(input["phase"]) ?? "")),
                retriesUsed: JSONValue.int(input["retriesUsed"]) ?? 0,
                engineSwitchAvailable: JSONValue.bool(input["engineSwitchAvailable"]),
                urlHasExpiringCredentials: JSONValue.bool(input["urlHasExpiringCredentials"]),
                linkRefreshed: JSONValue.bool(input["linkRefreshed"])
            ))
            let name = JSONValue.string(item["_case"]) ?? ""
            #expect(decision.action.rawValue == JSONValue.string(want["action"]), "\(name)")
            #expect(decision.delayMs == JSONValue.int(want["delayMs"]), "\(name)")
            #expect(decision.recordMirrorFailure == JSONValue.bool(want["recordMirrorFailure"]), "\(name)")
        }
        for item in JSONValue.array(fixture["watchdog"]).compactMap(JSONValue.object) {
            let cap = PlaybackPolicy.startCapMs(
                url: JSONValue.string(item["url"]) ?? "",
                container: JSONValue.string(item["container"]),
                sizeBytes: JSONValue.int64(item["sizeBytes"]),
                height: JSONValue.int(item["height"]),
                remux: JSONValue.bool(item["remux"])
            )
            let name = JSONValue.string(item["_case"]) ?? ""
            #expect(cap == JSONValue.int(item["capMs"]), "\(name)")
            let failed = PlaybackPolicy.startTimedOut(
                elapsedMs: JSONValue.int(item["elapsedMs"]) ?? 0,
                sinceBufferGrowthMs: JSONValue.int(item["sinceBufferGrowthMs"]) ?? 0,
                capMs: cap
            )
            #expect((failed ? "fail" : "wait") == JSONValue.string(item["result"]), "\(name)")
        }
        for item in JSONValue.array(fixture["stall"]).compactMap(JSONValue.object) {
            let input = try #require(JSONValue.object(item["input"]))
            let want = try #require(JSONValue.object(item["expect"]))
            let result = PlaybackPolicy.stall(
                stallsHandled: JSONValue.int(input["stallsHandled"]) ?? 0,
                positionMs: JSONValue.int64(input["positionMs"]) ?? 0,
                bufferedEndMs: JSONValue.int64(input["bufferedEndMs"]) ?? 0
            )
            #expect(result.action.rawValue == JSONValue.string(want["action"]), "\(item["_case"] ?? "")")
            #expect(result.seekToMs == JSONValue.int64(want["seekToMs"]), "\(item["_case"] ?? "")")
        }
    }

    @Test func failoverCandidates() throws {
        let fixture = try Fixtures.json("playback/failover.json")
        func candidate(_ obj: [String: Any]) -> FailoverCandidates.Candidate {
            FailoverCandidates.Candidate(
                id: JSONValue.string(obj["id"]) ?? "",
                provider: JSONValue.string(obj["provider"]) ?? "",
                infoHash: JSONValue.string(obj["infoHash"]),
                fileIdx: JSONValue.int(obj["fileIdx"]),
                uncachedDebrid: JSONValue.bool(obj["uncachedDebrid"]),
                kind: .init(name: JSONValue.string(obj["kind"]))
            )
        }
        var sections = [fixture]
        if let byKind = JSONValue.object(fixture["byKind"]) {
            sections.append(byKind)
        }
        for section in sections {
            let candidates = JSONValue.array(section["candidates"]).compactMap(JSONValue.object).map(candidate)
            for item in JSONValue.array(section["cases"]).compactMap(JSONValue.object) {
                let next = try FailoverCandidates.next(
                    failed: candidate(#require(JSONValue.object(item["failed"]))),
                    candidates: candidates,
                    tried: JSONValue.array(item["tried"]).compactMap { entry -> FailoverCandidates.Candidate? in
                        // An object, or the id of one of the section's candidates.
                        if let obj = JSONValue.object(entry) {
                            return candidate(obj)
                        }
                        return candidates.first { $0.id == JSONValue.string(entry) }
                    }
                )
                #expect(
                    next.map(\.id) == JSONValue.array(item["order"]).compactMap(JSONValue.string),
                    "\(item["_case"] ?? "")"
                )
            }
        }
    }
}
