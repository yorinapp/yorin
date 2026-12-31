// swiftlint:disable function_body_length line_length
import Foundation
import Testing
@testable import NovelRuntime

/// The Mana book-source cases of `contracts/fixtures/sources/mana/cases.json` (`context` novel and install) through the
/// real novel runtime and the bundled Mana shim, as `contracts/source-shims/test/run.mjs` runs them.
struct ManaNovelShimTests {
    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        var testDescription: String {
            name
        }
    }

    static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // ManaNovelShimTests.swift, NovelRuntimeTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("contracts/fixtures/sources/mana", isDirectory: true)
    }()

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    static func spec() throws -> [String: Any] {
        try (JSONSerialization.jsonObject(with: Data(text("cases.json").utf8)) as? [String: Any]) ?? [:]
    }

    static let cases: [Case] = ((try? spec())?["cases"] as? [[String: Any]] ?? [])
        .filter { ["novel", "install"].contains($0["context"] as? String ?? "manga") }
        .compactMap { ($0["name"] as? String).map(Case.init) }

    /// Answers a case's `routes` and logs `METHOD url [header=value]`.
    final class Routes: NovelHTTPTransport, @unchecked Sendable {
        private let lock = NSLock()
        private var log: [String] = []
        private let spec: [String: Any]

        init(spec: [String: Any]) {
            self.spec = spec
        }

        var requests: [String] {
            lock.withLock { log }
        }

        func send(_ request: NovelHTTPRequest) async throws -> NovelHTTPResponse {
            var line = "\(request.method) \(request.url)"
            for name in spec["logHeaders"] as? [String] ?? [] {
                if let value = request.headers[name.lowercased()] { line += " \(name)=\(value)" }
            }
            lock.withLock { log.append(line) }
            let routes = spec["routes"] as? [[String: Any]] ?? []
            let route = routes.first { route in
                let target = route["url"] as? String ?? ""
                let matches = route["match"] as? String == "prefix" ? request.url.hasPrefix(target) : request.url == target
                return matches && (route["method"] as? String).map { $0 == request.method } ?? true
            }
            guard let route else { return NovelHTTPResponse(status: 404, url: request.url, body: Data("not found".utf8)) }
            var body = Data()
            if let file = route["file"] as? String {
                body = try Data(contentsOf: ManaNovelShimTests.root.appendingPathComponent(file))
            } else if let text = route["body"] as? String {
                body = Data(text.utf8)
            } else if let value = route["body"] {
                body = try JSONSerialization.data(withJSONObject: value, options: .fragmentsAllowed)
            }
            return NovelHTTPResponse(
                status: route["status"] as? Int ?? 200, url: request.url,
                headers: route["headers"] as? [String: String] ?? [:], body: body
            )
        }
    }

    @Test func countsAreNotEmpty() {
        #expect(Self.cases.count == 13)
    }

    @Test(arguments: cases)
    func manaNovelCase(_ run: Case) async throws {
        let spec = try Self.spec()
        let item = try #require((spec["cases"] as? [[String: Any]])?.first { $0["name"] as? String == run.name })
        let expect = item["expect"] as? [String: Any] ?? [:]
        let transport = Routes(spec: spec)
        func same(_ left: Any?, _ right: Any?) -> Bool {
            let encode = { (value: Any?) in
                (value.flatMap { try? JSONSerialization.data(withJSONObject: $0, options: [.fragmentsAllowed, .sortedKeys]) })
                    .map { String(decoding: $0, as: UTF8.self) }
            }
            guard let one = (left as? NSObject), let two = (right as? NSObject) else { return encode(left) == encode(right) }
            return one.isEqual(two)
        }
        let sources = spec["sources"] as? [String: [String: Any]] ?? [:]
        let source = try #require(sources[item["source"] as? String ?? ""])
        let code = try Self.text(source["code"] as? String ?? "")
        if item["context"] as? String == "install" {
            #expect(ManaBundle.isDocumentSource(code) == expect["equals"] as? Bool)
            return
        }
        let list = try (JSONSerialization.jsonObject(with: Data(Self.text(source["list"] as? String ?? "").utf8)) as? [String: Any]) ?? [:]
        let entry = try #require((list["sources"] as? [[String: Any]])?.first { $0["id"] as? String == source["id"] as? String })
        let entryJSON = try String(
            decoding: JSONSerialization.data(withJSONObject: ["source": entry, "repoUrl": source["repoUrl"] ?? ""]), as: UTF8.self
        )
        let bundle = ManaBundle(entryJSON: entryJSON, code: code)
        #expect(ManaBundle(script: bundle.script) == bundle)
        let call = item["call"] as? String ?? ""
        do {
            let plugin = try NovelPlugin(
                source: bundle.script, pluginID: "mana.\(source["id"] as? String ?? "")", transport: transport, storage: InMemoryNovelPluginStorage()
            )
            if call == "load" {
                #expect((expect["equals"] as? [String: Any])?["ok"] as? Bool == true)
                return
            }
            if call == "describe" {
                let wanted = expect["equals"] as? [String: Any] ?? [:]
                #expect(plugin.description.id == wanted["id"] as? String)
                #expect(plugin.description.name == wanted["name"] as? String)
                #expect(plugin.description.version == wanted["version"] as? String)
                #expect(plugin.description.site == wanted["site"] as? String)
                return
            }
            let args = try String(decoding: JSONSerialization.data(withJSONObject: item["args"] as? [Any] ?? []), as: UTF8.self)
            let raw = try await plugin.invokeRaw(call, argumentsJSON: args)
            let value = try JSONSerialization.jsonObject(with: Data(raw.utf8), options: .fragmentsAllowed)
            if let needle = (expect["error"] as? [String: Any])?["contains"] as? String {
                #expect(raw.contains(needle), "\(raw)")
            } else if let equals = expect["equals"] {
                #expect(same(value, equals), "\(raw)")
            }
        } catch {
            if let needle = (expect["error"] as? [String: Any])?["contains"] as? String {
                #expect("\(error) \(error.localizedDescription)".contains(needle), "\(error)")
            } else {
                Issue.record("\(error)")
            }
        }
        if let requests = expect["requests"] as? [String] {
            #expect(transport.requests == requests)
        }
    }
}
