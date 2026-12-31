import Foundation
import NovelRuntime
import SourceShims

/// The manga formats that run through a shim (`contracts/source-shims`): Paperback (0.9 and 0.8), Mana, Suwatte and
/// Seanime manga providers.
public enum ShimFormat: String, CaseIterable, Sendable, Codable {
    case paperback, mana, suwatte, seanime

    /// The shim's global (`__paperbackShim`).
    var loader: String {
        "__\(rawValue)Shim"
    }

    var shimPath: String {
        "\(rawValue)/\(rawValue)-shim.js"
    }

    /// The prefix an installed shim extension's package name starts with.
    public var packagePrefix: String {
        "\(rawValue)."
    }

    public var displayName: String {
        switch self {
        case .paperback: "Paperback"
        case .mana: "Mana"
        case .suwatte: "Suwatte"
        case .seanime: "Seanime"
        }
    }
}

/// A shim source as it is stored: the repository entry and the source's code. The stored script is a marker line
/// (`//yorin-shim:paperback`) and one JSON object, so the extension manager keeps it like any other extension script
/// (hash, folder, reload). The shim itself is never stored: the bundled, pin-checked copy loads with it every time.
public struct ShimBundle: Sendable, Equatable {
    public static let marker = "//yorin-shim:"

    public let format: ShimFormat
    /// What the format's `load(entryJSON, code)` takes as its first argument.
    public let entryJSON: String
    public let code: String

    public init(format: ShimFormat, entryJSON: String, code: String) {
        self.format = format
        self.entryJSON = entryJSON
        self.code = code
    }

    /// The stored script, or nil for a script that is not a shim bundle.
    public init?(script: String) {
        guard script.hasPrefix(Self.marker), let newline = script.firstIndex(of: "\n"),
              let format = ShimFormat(rawValue: String(script[script.index(script.startIndex, offsetBy: Self.marker.count) ..< newline])),
              let object = try? JSONSerialization.jsonObject(with: Data(script[script.index(after: newline)...].utf8)) as? [String: String],
              let entry = object["entry"], let code = object["code"]
        else { return nil }
        self.init(format: format, entryJSON: entry, code: code)
    }

    public var script: String {
        let body = (try? JSONSerialization.data(withJSONObject: ["entry": entryJSON, "code": code])) ?? Data()
        return "\(Self.marker)\(format.rawValue)\n" + String(decoding: body, as: UTF8.self)
    }

    /// The scripts that run before the bundle's `load`: the novel runtime's prelude and vendor (an HTML parser), the
    /// shared bases and the format's shim, in the README's order; a Seanime TypeScript extension also gets
    /// `ts-strip.js`, which the shim converts its payload with.
    func preamble() throws -> [(file: String, text: String)] {
        var files = [
            ("prelude.js", NovelScripts.source("prelude.js")),
            ("vendor.js", NovelScripts.source("vendor.js")),
            ("shim-base.js", try SourceShims.source("common/shim-base.js")),
            ("manga-base.js", try SourceShims.source("common/manga-base.js")),
            ("\(format.rawValue)-shim.js", try SourceShims.source(format.shimPath)),
        ]
        if format == .seanime, SourceShims.seanimeIsTypeScript(entryJSON: entryJSON) {
            files.append(("ts-strip.js", try SourceShims.source("seanime/ts-strip.js")))
        }
        return files
    }
}
