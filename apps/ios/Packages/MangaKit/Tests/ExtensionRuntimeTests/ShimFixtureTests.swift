// swiftlint:disable file_length function_body_length cyclomatic_complexity line_length
import Foundation
import JavaScriptCore
import SourceRuntime
import SourceShims
import Testing
import TestSupport
@testable import ExtensionRuntime

/// A JSON value for comparing results with the fixtures' `equals`.
enum Json: Codable, Equatable {
    case null
    case bool(Bool)
    case number(Double)
    case string(String)
    case array([Json])
    case object([String: Json])

    init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        if container.decodeNil() {
            self = .null
        } else if let value = try? container.decode(Bool.self) {
            self = .bool(value)
        } else if let value = try? container.decode(Double.self) {
            self = .number(value)
        } else if let value = try? container.decode(String.self) {
            self = .string(value)
        } else if let value = try? container.decode([Json].self) {
            self = .array(value)
        } else {
            self = try .object(container.decode([String: Json].self))
        }
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        switch self {
        case .null: try container.encodeNil()
        case let .bool(value): try container.encode(value)
        case let .number(value): try container.encode(value)
        case let .string(value): try container.encode(value)
        case let .array(value): try container.encode(value)
        case let .object(value): try container.encode(value)
        }
    }

    init(any value: Any) {
        switch value {
        case is NSNull: self = .null
        case let number as NSNumber:
            self = CFGetTypeID(number) == CFBooleanGetTypeID() ? .bool(number.boolValue) : .number(number.doubleValue)
        case let string as String: self = .string(string)
        case let array as [Any]: self = .array(array.map(Json.init(any:)))
        case let object as [String: Any]: self = .object(object.mapValues(Json.init(any:)))
        default: self = .null
        }
    }

    init(text: String) throws {
        self = try Json(any: JSONSerialization.jsonObject(with: Data(text.utf8), options: .fragmentsAllowed))
    }

    var text: String {
        (try? String(decoding: JSONEncoder().encode(self), as: UTF8.self)) ?? "null"
    }
}

/// `contracts/fixtures/sources/<format>/cases.json`, read as untyped JSON.
enum SourceFixtures {
    static let root: URL = {
        var url = URL(fileURLWithPath: #filePath)
        // ShimFixtureTests.swift, ExtensionRuntimeTests, Tests, MangaKit, Packages, ios, apps.
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        return url.appendingPathComponent("contracts/fixtures/sources", isDirectory: true)
    }()

    static func text(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    static func object(_ path: String) throws -> [String: Any] {
        try (JSONSerialization.jsonObject(with: Data(text(path).utf8)) as? [String: Any]) ?? [:]
    }
}

/// Answers a case's `routes` over `StubURLProtocol` (one handler per host) and keeps the request log the case expects.
final class RouteLog: @unchecked Sendable {
    private let lock = NSLock()
    private var lines: [String] = []
    private let routes: [[String: Any]]
    private let directory: String
    private let logHeaders: [String]

    init(spec: [String: Any], directory: String) {
        routes = spec["routes"] as? [[String: Any]] ?? []
        logHeaders = spec["logHeaders"] as? [String] ?? []
        self.directory = directory
        for host in Set(routes.compactMap { ($0["url"] as? String).flatMap(URL.init(string:))?.host }) {
            StubURLProtocol.register(host: host) { [self] request in reply(request) }
        }
    }

    var requests: [String] {
        lock.withLock { lines }
    }

    func add(_ line: String) {
        lock.withLock { lines.append(line) }
    }

    private func reply(_ request: URLRequest) -> StubURLProtocol.Reply {
        let url = (request.url?.absoluteString ?? "").components(separatedBy: "#")[0]
        let method = request.httpMethod ?? "GET"
        let body = request.httpBody.map { String(decoding: $0, as: UTF8.self) }
        var line = "\(method) \(url)"
        for name in logHeaders {
            if let value = request.value(forHTTPHeaderField: name) {
                line += " \(name)=\(value)"
            }
        }
        if let body, !body.isEmpty {
            line += " body=\(body)"
        }
        add(line)
        let route = routes.first { route in
            let target = route["url"] as? String ?? ""
            let matches = route["match"] as? String == "prefix" ? url.hasPrefix(target) : url == target
            return matches && (route["method"] as? String).map { $0 == method } ?? true
                && (route["requestBody"] as? String).map { $0 == body } ?? true
        }
        guard let route else { return .init(status: 404, body: Data("not found".utf8)) }
        var data = Data()
        if let file = route["file"] as? String {
            data = (try? Data(contentsOf: SourceFixtures.root.appendingPathComponent("\(directory)/\(file)"))) ?? Data()
        } else if let text = route["body"] as? String {
            data = Data(text.utf8)
        } else if let value = route["body"], let encoded = try? JSONSerialization.data(
            withJSONObject: value,
            options: .fragmentsAllowed
        ) {
            data = encoded
        }
        return .init(
            status: route["status"] as? Int ?? 200,
            headers: route["headers"] as? [String: String] ?? [:], body: data
        )
    }
}

/// The reference runner's fake WebView: the poll script runs in its own context until it answers.
final class FakeWebViewRunner: WebViewRunner, @unchecked Sendable {
    let log: RouteLog

    init(log: RouteLog) {
        self.log = log
    }

    func run(_ request: WebViewRequest) async throws -> WebViewResult {
        log.add("WEBVIEW \(request.url)\(request.html != nil ? " (html)" : "")")
        guard let poll = request.pollScript, let page = JSContext() else {
            return WebViewResult(payloads: [], result: nil, html: request.html ?? "", url: request.url, timedOut: false)
        }
        page.exceptionHandler = { _, _ in }
        page.evaluateScript("var window = this; var self = this;")
        for _ in 0 ... 20 {
            if let result = page.evaluateScript(poll)?.toString(), page.exception == nil, result != "undefined",
               !result.isEmpty {
                return WebViewResult(
                    payloads: [],
                    result: result,
                    html: request.html ?? "",
                    url: request.url,
                    timedOut: false
                )
            }
            page.exception = nil
            try await Task.sleep(for: .milliseconds(1))
        }
        return WebViewResult(payloads: [], result: nil, html: "", url: request.url, timedOut: true)
    }
}

struct ShimCaseID: CustomTestStringConvertible, Sendable {
    let format: String
    let name: String
    var testDescription: String {
        "\(format): \(name)"
    }
}

@Suite(.serialized)
struct ShimFixtureTests {
    static let formats = ["paperback", "mana", "suwatte", "seanime"]

    static let cases: [ShimCaseID] = formats.flatMap { format in
        let list = ((try? SourceFixtures.object("\(format)/cases.json"))?["cases"] as? [[String: Any]]) ?? []
        return list.filter { ($0["context"] as? String ?? "manga") == "manga" }.compactMap { $0["name"] as? String }
            .map { ShimCaseID(format: format, name: $0) }
    }

    @Test func theBundledShimsMatchTheContract() throws {
        let contract = try SourceFixtures.text("../../source-shims/shims.sha256")
        for path in SourceShims.paths {
            #expect(contract.contains("\(SourceShims.sha256(path))  \(path)"), "\(path)")
            _ = try SourceShims.source(path)
        }
    }

    @Test func everyMangaCaseIsListed() {
        #expect(Self.cases.count == 34 + 18 + 19 + 11)
    }

    @Test(arguments: cases)
    func mangaCase(_ run: ShimCaseID) async throws {
        let spec = try SourceFixtures.object("\(run.format)/cases.json")
        let item = try #require((spec["cases"] as? [[String: Any]])?.first { $0["name"] as? String == run.name })
        let sources = spec["sources"] as? [String: [String: Any]] ?? [:]
        let source = try #require(sources[item["source"] as? String ?? ""])
        let log = RouteLog(spec: spec, directory: run.format)
        let environment = try SourceEnvironment(
            session: StubURLProtocol.session(), cookieStorage: StubURLProtocol.cookieStorage(),
            defaults: #require(UserDefaults(suiteName: "tests.\(UUID().uuidString)")), rateLimitsEnabled: false,
            webViewRunner: FakeWebViewRunner(log: log), secrets: InMemoryShimSecrets()
        )
        let expect = item["expect"] as? [String: Any] ?? [:]
        let call = item["call"] as? String ?? ""
        let format = try #require(ShimFormat(rawValue: run.format))
        let bundle = try ShimBundle(
            format: format, entryJSON: Self.entryJSON(format, source: source),
            code: (source["code"] as? String).map { try SourceFixtures.text("\(run.format)/\($0)") } ?? ""
        )
        var outcome: Result<Json, Error>
        do {
            let context = try ExtensionContext(script: bundle.script, name: "shim", environment: environment)
            for (key, value) in item["prefs"] as? [String: Any] ?? [:] {
                let text = try Json(any: value).text
                let source = context.sources[0]
                if ShimSecretKeys.isSecure(key) {
                    environment.secrets.setValue(JSONSerialization.string(of: text), source: source.id, key: key)
                } else {
                    source.preferences.set(text, for: key)
                }
            }
            switch call {
            case "load": outcome = .success(.bool(true))
            case "describe": outcome = try await .success(Json(text: context.rawDescription(source: 0)))
            default:
                for before in item["before"] as? [[String: Any]] ?? [] {
                    do {
                        _ = try await context.invoke(
                            before["call"] as? String ?? "",
                            source: 0,
                            arguments: Self.arguments(before["args"]),
                            as: Json.self
                        )
                    } catch {
                        #expect(before["expectError"] as? Bool == true, "before \(before["call"] ?? ""): \(error)")
                    }
                }
                outcome = try await .success(context.invoke(
                    call,
                    source: 0,
                    arguments: Self.arguments(item["args"]),
                    as: Json.self
                ))
            }
        } catch {
            outcome = .failure(error)
        }
        if let needle = (expect["error"] as? [String: Any])?["contains"] as? String {
            switch outcome {
            case .success: Issue.record("expected an error containing \(needle)")
            case let .failure(error): #expect("\(error) \(error.localizedDescription)".contains(needle), "\(error)")
            }
        } else {
            let value = try outcome.get()
            if let equals = expect["equals"] {
                #expect(value == Json(any: equals), "\(value.text)")
            }
        }
        if let requests = expect["requests"] as? [String] {
            #expect(log.requests == requests)
        }
    }

    /// What the host hands `load`: the entry of the repository file, as the app reads it.
    static func entryJSON(_ format: ShimFormat, source: [String: Any]) throws -> String {
        let id = source["id"] as? String ?? ""
        switch format {
        case .paperback:
            let repo = try SourceFixtures.object("paperback/\(source["versioning"] as? String ?? "")")
            let entry = (repo["sources"] as? [[String: Any]])?.first { $0["id"] as? String == id } ?? [:]
            return try dump([
                "source": entry,
                "builtWith": repo["builtWith"] ?? [:],
                "repoUrl": source["repoUrl"] ?? "",
            ])
        case .mana:
            let list = try SourceFixtures.object("mana/\(source["list"] as? String ?? "")")
            let entry = (list["sources"] as? [[String: Any]])?.first { $0["id"] as? String == id } ?? [:]
            return try dump(["source": entry, "repoUrl": source["repoUrl"] ?? ""])
        case .suwatte:
            let list = try SourceFixtures.object("suwatte/\(source["list"] as? String ?? "")")
            let entry = (list["runners"] as? [[String: Any]])?.first { $0["id"] as? String == id } ?? [:]
            return try dump(["runner": entry, "listUrl": source["repoUrl"] ?? ""])
        case .seanime:
            var entry: [String: Any] = try [
                "manifest": SourceFixtures.object("seanime/\(source["manifest"] as? String ?? "")"),
                "manifestUrl": source["manifestUrl"] ?? "",
            ]
            if source["transpiled"] as? Bool == true {
                entry["transpiled"] = true
            }
            return try dump(entry)
        }
    }

    static func dump(_ object: [String: Any]) throws -> String {
        try String(decoding: JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]), as: UTF8.self)
    }

    static func arguments(_ value: Any?) -> [any Encodable] {
        (value as? [Any] ?? []).map { Json(any: $0) }
    }
}

private extension JSONSerialization {
    /// `text` as a JSON string literal (what the shim's `JSON.stringify(JSON.stringify(value))` writes for a secure
    /// key).
    static func string(of text: String) -> String {
        (try? String(decoding: data(withJSONObject: [text], options: []), as: UTF8.self))
            .map { String($0.dropFirst().dropLast()) } ?? "\"\""
    }
}
