// swiftlint:disable function_body_length line_length
import Foundation
import MediaCore
import SourceShims
import Testing
@testable import MediaRuntime

/// `contracts/fixtures/sources/seanime/cases.json`, the media and manifest cases: online-streaming providers through
/// `MediaSourceHost` (the bundled prelude and the Seanime shim, as the installed source loads), anime torrent providers
/// through `HayaseHost` (origin `seanime`), and manifest reading. The manga cases run in ExtensionRuntimeTests.
struct SeanimeShimFixtureTests {
    static let cases: [ShimCase] = {
        let list = (try? ShimFixtures.json("seanime/cases.json")["cases"]?.array) ?? []
        return list.filter { ["media", "manifest"].contains($0["context"]?.string ?? "") }
            .compactMap { $0["name"]?.string }.map { ShimCase(shim: "seanime", name: $0) }
    }()

    @Test func countsAreNotEmpty() {
        #expect(Self.cases.count == 22)
    }

    @Test(arguments: cases)
    func seanimeCase(_ run: ShimCase) async throws {
        let spec = try ShimFixtures.json("seanime/cases.json")
        let item = try #require(spec["cases"]?.array?.first { $0["name"]?.string == run.name })
        let expect = try #require(item["expect"])
        let call = item["call"]?.string ?? ""
        let transport = RouteTransport(spec: spec, directory: "seanime")
        if item["context"]?.string == "manifest" {
            let text = try ShimFixtures.text("seanime/" + (item["manifest"]?.string ?? ""))
            let url = try #require(URL(string: item["manifestUrl"]?.string ?? ""))
            let parsed = try #require(try SeanimeManifest.parse(text, url: url))
            #expect(try JSONValue.parse(parsed.raw) == expect["equals"])
            return
        }
        let source = try #require(spec["sources"]?[item["source"]?.string ?? ""])
        let manifestText = try ShimFixtures.text("seanime/" + (source["manifest"]?.string ?? ""))
        let manifestURL = try #require(URL(string: source["manifestUrl"]?.string ?? ""))
        let code = try (source["code"]?.string).map { try ShimFixtures.text("seanime/" + $0) } ?? ""
        let sourceID = source["sourceId"]?.string ?? "seanime.example"
        let settings = item["settings"]?.object ?? [:]
        let result: Result<JSONValue, Error>
        if item["runtime"]?.string == "torrent" {
            let parsed = try #require(try SeanimeManifest.parse(manifestText, url: manifestURL))
            let entry = try #require(HayaseEntry.seanime(parsed))
            let loadEntry = try JSONValue.object(["manifest": JSONValue.parse(manifestText), "manifestUrl": .string(manifestURL.absoluteString)]).jsonString
            let host = try await HayaseHost(
                entry: entry, code: code, scriptID: sourceID, settings: settings, transport: transport, loadEntryJSON: loadEntry
            )
            if call == "describe" {
                #expect(try await host.describe() == expect["equals"])
                return
            }
            for before in item["before"]?.array ?? [] {
                // A `settings` step replaces the stored values, as the app does when the user changes one.
                if let values = before["settings"]?.object {
                    await host.updateSettings(values)
                    continue
                }
                _ = try await host.invoke(before["call"]?.string ?? "", before["args"]?.array ?? [])
            }
            result = await Self.capture { try await host.invoke(call, item["args"]?.array ?? []) }
        } else {
            let stream = try SeanimeStream(manifest: manifestText, address: manifestURL)
            let script = String(decoding: stream.bundle(code: code), as: UTF8.self)
            let host = try MediaSourceHost(
                script: script, scriptID: sourceID, settings: settings,
                transport: transport, shim: MediaShims.seanimeStreamShim(for: script)
            )
            if call == "describe" {
                let wanted = try #require(expect["equals"])
                let info = host.description.info
                #expect(host.description.mediaApi == wanted["mediaApi"]?.int)
                #expect(info.name == wanted["info"]?["name"]?.string)
                #expect(info.lang == wanted["info"]?["lang"]?.string)
                #expect(info.baseUrl == wanted["info"]?["baseUrl"]?.string)
                #expect(host.description.methods == wanted["methods"]?.strings)
                #expect(host.description.settings.map(\.key) == wanted["settings"]?.array?.compactMap { $0["key"]?.string })
                return
            }
            for before in item["before"]?.array ?? [] {
                // A `settings` step replaces the stored values, as the app does when the user changes one.
                if let values = before["settings"]?.object {
                    await host.updateSettings(values)
                    continue
                }
                _ = try await host.invoke(before["call"]?.string ?? "", before["args"]?.array ?? [])
            }
            result = await Self.capture { try await host.invoke(call, item["args"]?.array ?? []) }
        }
        if let needle = expect["error"]?["contains"]?.string {
            switch result {
            case .success: Issue.record("expected an error containing \(needle)")
            case let .failure(error):
                let tail = needle.components(separatedBy: " failed: ").last ?? needle
                let text = "\(error) \(error.localizedDescription)"
                #expect(text.contains(needle) || text.contains(tail), "\(error)")
            }
        } else {
            let value = try result.get()
            if let equals = expect["equals"] {
                #expect(value == equals)
            }
        }
        if let expected = expect["requests"]?.strings {
            #expect(transport.requests == expected)
        }
    }

    private static func capture(_ body: () async throws -> JSONValue) async -> Result<JSONValue, Error> {
        do { return try await .success(body()) } catch { return .failure(error) }
    }
}
