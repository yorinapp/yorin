import Foundation
import MediaCore
import Testing
@testable import MediaRuntime

/// `contracts/fixtures/sources/{sora,hayase}/cases.json` through JavaScriptCore with the bundled prelude and shims, the
/// same cases `contracts/source-shims/test/run.mjs` runs (routes, `before`, `equals`, `error.contains`, `requests`).
enum ShimFixtures {
    static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // SourceShimFixtureTests.swift, MediaRuntimeTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("contracts/fixtures/sources", isDirectory: true)
    }()

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    static func json(_ path: String) throws -> JSONValue {
        try JSONValue.parse(text(path))
    }
}

/// Answers only from a case file's `routes`; anything else is a 404. Records `METHOD url`.
final class RouteTransport: MediaHTTPTransport, @unchecked Sendable {
    private let routes: [JSONValue]
    private let directory: String
    private let lock = NSLock()
    private var log: [String] = []

    init(spec: JSONValue, directory: String) {
        routes = spec["routes"]?.array ?? []
        self.directory = directory
    }

    var requests: [String] {
        lock.withLock { log }
    }

    func send(_ request: MediaHTTPRequest) async throws -> MediaHTTPExchange {
        let url = String(request.url.split(separator: "#", maxSplits: 1, omittingEmptySubsequences: false).first ?? "")
        lock.withLock { log.append("\(request.method) \(url)") }
        let route = routes.first { route in
            let target = route["url"]?.string ?? ""
            let matches = route["match"]?.string == "prefix" ? url.hasPrefix(target) : url == target
            return matches && (route["method"]?.string.map { $0 == request.method } ?? true)
        }
        guard let route else {
            return MediaHTTPExchange(status: 404, url: url, body: Data("not found".utf8))
        }
        var body = Data()
        if let file = route["file"]?.string {
            body = try Data(contentsOf: ShimFixtures.root.appendingPathComponent("\(directory)/\(file)"))
        } else if let text = route["body"]?.string {
            body = Data(text.utf8)
        } else if let value = route["body"] {
            body = Data(value.jsonString.utf8)
        }
        return MediaHTTPExchange(
            status: route["status"]?.int ?? 200, url: url,
            headers: (route["headers"]?.object ?? [:]).compactMapValues(\.string), body: body
        )
    }
}

struct ShimCase: CustomTestStringConvertible, Sendable {
    let shim: String
    let name: String
    var testDescription: String {
        "\(shim): \(name)"
    }
}

struct SourceShimFixtureTests {
    static let soraCases = names("sora")
    static let hayaseCases = names("hayase")

    private static func names(_ shim: String) -> [ShimCase] {
        let cases = (try? ShimFixtures.json("\(shim)/cases.json")["cases"]?.array) ?? []
        return cases.compactMap { $0["name"]?.string }.map { ShimCase(shim: shim, name: $0) }
    }

    @Test func theShimsMatchTheirPins() throws {
        for shim in MediaShims.Shim.allCases {
            #expect(MediaShims.pins[shim.pinPath] == MediaShims.sha256(shim), "\(shim.rawValue)")
            _ = try MediaShims.source(shim)
        }
        // The bundled copies are the contract's files.
        let contract = try ShimFixtures.text("../../source-shims/shims.sha256")
        #expect(contract.contains(MediaShims.sha256(.sora)))
        #expect(contract.contains(MediaShims.sha256(.hayase)))
    }

    @Test func fixtureCountsAreNotEmpty() {
        #expect(Self.soraCases.count == 13)
        #expect(Self.hayaseCases.count == 18)
    }

    // MARK: Sora

    @Test(arguments: soraCases)
    func soraCase(_ run: ShimCase) async throws {
        let spec = try ShimFixtures.json("sora/cases.json")
        let item = try #require(spec["cases"]?.array?.first { $0["name"]?.string == run.name })
        let module = try #require(spec["modules"]?[item["module"]?.string ?? ""])
        let transport = RouteTransport(spec: spec, directory: "sora")
        let manifest = try ShimFixtures.text("sora/" + (module["manifest"]?.string ?? ""))
        let address = try #require(URL(string: "https://sora.example.test/module.json"))
        let parsed = try SoraModule(json: Data(manifest.utf8), address: address)
        let script = try ShimFixtures.text("sora/" + (module["script"]?.string ?? ""))
        let bundled = try String(decoding: parsed.bundle(script: Data(script.utf8)), as: UTF8.self)
        let host = try MediaSourceHost(
            script: bundled,
            scriptID: module["sourceId"]?.string ?? "sora.example",
            settings: item["settings"]?.object ?? [:],
            transport: transport,
            shim: MediaShims.source(.sora)
        )
        let expect = try #require(item["expect"])
        if item["call"]?.string == "describe" {
            let described = try #require(expect["equals"])
            let info = host.description.info
            #expect(host.description.mediaApi == described["mediaApi"]?.int)
            #expect(info.name == described["info"]?["name"]?.string)
            #expect(info.lang == described["info"]?["lang"]?.string)
            #expect(info.baseUrl == described["info"]?["baseUrl"]?.string)
            #expect(host.description.methods == described["methods"]?.strings)
            #expect(host.description.settings.isEmpty)
            return
        }
        for before in item["before"]?.array ?? [] {
            _ = try await host.invoke(before["call"]?.string ?? "", before["args"]?.array ?? [])
        }
        let result = await Self.capture {
            try await host.invoke(item["call"]?.string ?? "", item["args"]?.array ?? [])
        }
        try Self.check(result, expect: expect, requests: transport.requests)
    }

    // MARK: Hayase

    @Test(arguments: hayaseCases)
    func hayaseCase(_ run: ShimCase) async throws {
        let spec = try ShimFixtures.json("hayase/cases.json")
        let item = try #require(spec["cases"]?.array?.first { $0["name"]?.string == run.name })
        let transport = RouteTransport(spec: spec, directory: "hayase")
        let expect = try #require(item["expect"])
        let call = item["call"]?.string ?? ""
        let sourceID = item["sourceId"]?.string ?? "hayase.example"
        if call == "parseManifest" {
            let url = try #require(URL(string: item["manifestUrl"]?.string ?? ""))
            let text = try ShimFixtures.text("hayase/" + (item["manifest"]?.string ?? ""))
            let manifest = try await HayaseManifestReader.parse(text, url: url, transport: transport)
            let expected = try #require(expect["equals"])
            #expect(manifest.version == expected["manifestVersion"]?.int)
            #expect(manifest.name == expected["name"]?.string)
            let entries = expected["extensions"]?.array ?? []
            #expect(manifest.entries.count == entries.count)
            for (entry, want) in zip(manifest.entries, entries) {
                // The entry is the shim's exact answer.
                #expect(entry.json == want, "\(entry.id)")
            }
            return
        }
        let manifestURL = try #require(URL(string: spec["manifest"]?["url"]?.string ?? ""))
        let manifest = try await HayaseManifestReader.parse(
            ShimFixtures.text("hayase/" + (spec["manifest"]?["file"]?.string ?? "")), url: manifestURL, transport: transport
        )
        let extensionID = item["extension"]?.string ?? ""
        let entry = try #require(manifest.entries.first { $0.id == extensionID })
        let code = try (spec["code"]?[extensionID]?.string).map { try ShimFixtures.text("hayase/" + $0) } ?? ""
        let host = try await HayaseHost(
            entry: entry, code: code, scriptID: sourceID, settings: item["settings"]?.object ?? [:], transport: transport
        )
        if call == "describe" {
            let described = try await host.describe()
            #expect(described == expect["equals"])
            return
        }
        let result = await Self.capture { try await host.invoke(call, item["args"]?.array ?? []) }
        try Self.check(result, expect: expect, requests: transport.requests)
    }

    private static func capture(_ body: () async throws -> JSONValue) async -> Result<JSONValue, Error> {
        do { return try await .success(body()) } catch { return .failure(error) }
    }

    private static func check(_ result: Result<JSONValue, Error>, expect: JSONValue, requests: [String]) throws {
        if let needle = expect["error"]?["contains"]?.string {
            switch result {
            case .success: Issue.record("expected an error containing \(needle)")
            case let .failure(error):
                // The host maps "<Source> <method> failed: <message>" to the message, as `MediaErrorMapping` does.
                let tail = needle.components(separatedBy: " failed: ").last ?? needle
                let text = "\(error) \(error.localizedDescription)"
                #expect(text.contains(needle) || text.contains(tail), "\(error)")
            }
            return
        }
        let value = try result.get()
        if let equals = expect["equals"] {
            #expect(value == equals)
        }
        if let expected = expect["requests"]?.strings {
            #expect(requests == expected)
        }
    }
}
