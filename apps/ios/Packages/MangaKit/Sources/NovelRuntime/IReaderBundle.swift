import Foundation
import JavaScriptCore
import SourceShims

/// One entry of an IReader `index.min.json`, read by `__ireaderShim.parseIndex`.
public struct IReaderEntry: Sendable, Hashable, Identifiable {
    public let id: String
    public let name: String
    public let lang: String
    public let version: String
    public let nsfw: Bool
    public let jsURL: URL?
    public let runtimeURL: URL?
    /// False for an APK or JAR only entry; `reason` says why in words.
    public let supported: Bool
    public let reason: String?
    /// The entry as the shim reported it; `__ireaderShim.load` takes it back.
    public let json: String
}

public enum IReaderIndexReader {
    /// Reads an index with the shim (its `parseIndex`), in a bare context.
    public static func parse(_ text: String, url: URL) throws -> [IReaderEntry] {
        guard let context = JSContext() else { throw NovelRuntimeError.load("JavaScriptCore could not create a context") }
        var failure: String?
        context.exceptionHandler = { _, exception in failure = exception?.toString() }
        for path in ["common/shim-base.js", "ireader/ireader-shim.js"] {
            context.evaluateScript(try SourceShims.source(path))
        }
        context.setObject(text, forKeyedSubscript: "a0" as NSString)
        context.setObject(url.absoluteString, forKeyedSubscript: "a1" as NSString)
        let result = context.evaluateScript("JSON.stringify(__ireaderShim.parseIndex(a0, a1))")?.toString()
        guard failure == nil, let result, let list = (try? JSONSerialization.jsonObject(with: Data(result.utf8))) as? [[String: Any]]
        else { throw NovelRuntimeError.repository("This is not an IReader repository index.") }
        return list.map { item in
            IReaderEntry(
                id: item["id"] as? String ?? "", name: item["name"] as? String ?? "",
                lang: NovelLanguages.code(item["lang"] as? String ?? "all"), version: item["version"] as? String ?? "",
                nsfw: item["nsfw"] as? Bool ?? false, jsURL: (item["jsUrl"] as? String).flatMap(URL.init(string:)),
                runtimeURL: (item["runtimeUrl"] as? String).flatMap(URL.init(string:)),
                supported: item["supported"] as? Bool ?? false, reason: item["reason"] as? String,
                json: (try? JSONSerialization.data(withJSONObject: item, options: [.sortedKeys])).map { String(decoding: $0, as: UTF8.self) } ?? "{}"
            )
        }
    }
}

/// An IReader JS source as it is stored in the plugin store: a marker line and one JSON object (the index entry, the
/// source list's shared runtime and the source's code). The shim loads from the bundled, pin-checked copy.
public struct IReaderBundle: Sendable, Equatable {
    public static let marker = "//yorin-shim:ireader"

    public let entryJSON: String
    public let runtime: String
    public let code: String

    public init(entryJSON: String, runtime: String, code: String) {
        self.entryJSON = entryJSON
        self.runtime = runtime
        self.code = code
    }

    public init?(script: String) {
        guard script.hasPrefix(Self.marker), let newline = script.firstIndex(of: "\n"),
              let object = try? JSONSerialization.jsonObject(with: Data(script[script.index(after: newline)...].utf8)) as? [String: String],
              let entry = object["entry"], let runtime = object["runtime"], let code = object["code"]
        else { return nil }
        self.init(entryJSON: entry, runtime: runtime, code: code)
    }

    public var script: String {
        let body = (try? JSONSerialization.data(withJSONObject: ["entry": entryJSON, "runtime": runtime, "code": code])) ?? Data()
        return "\(Self.marker)\n" + String(decoding: body, as: UTF8.self)
    }
}
