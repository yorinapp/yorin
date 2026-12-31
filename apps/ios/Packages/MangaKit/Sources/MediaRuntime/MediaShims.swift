import Foundation
import NovelRuntime
import SourceShims

/// The Sora and Hayase shims (`contracts/source-shims`): plain JS loaded next to the media prelude, the same bytes on
/// every platform. A copy that does not match `shims.sha256` is refused, like the prelude.
public enum MediaShims {
    public enum Shim: String, CaseIterable, Sendable {
        case sora
        case hayase

        var resource: String {
            "\(rawValue)-shim"
        }

        /// The path the pin file names it by.
        var pinPath: String {
            "\(rawValue)/\(rawValue)-shim.js"
        }
    }

    /// The pins, by path (`sora/sora-shim.js`).
    public static let pins: [String: String] = {
        guard let url = Bundle.module.url(forResource: "shims", withExtension: "sha256"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [:] }
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if parts.count == 2 {
                result[parts[1]] = parts[0]
            }
        }
        return result
    }()

    /// The shim's text; throws when it is missing or does not match its pin.
    public static func source(_ shim: Shim) throws -> String {
        guard let url = Bundle.module.url(forResource: shim.resource, withExtension: "js"),
              let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8)
        else { throw MediaRuntimeError.load("The \(shim.rawValue) shim is missing from the app") }
        let digest = MediaPrelude.sha256Hex(data)
        guard let pin = pins[shim.pinPath], pin == digest
        else { throw MediaRuntimeError.integrity(expected: pins[shim.pinPath] ?? "", actual: digest) }
        return text
    }

    /// SHA-256 of the bundled shim, for tests.
    public static func sha256(_ shim: Shim) -> String {
        guard let url = Bundle.module.url(forResource: shim.resource, withExtension: "js"),
              let data = try? Data(contentsOf: url)
        else { return "" }
        return MediaPrelude.sha256Hex(data)
    }

    /// What a Seanime media context loads before `__seanimeShim.load`: the novel runtime's vendor (`LoadDoc`), the shared
    /// base and the shim, one script. Pin-checked like the others.
    /// `typescript` adds `ts-strip.js` (the bundled TypeScript transform) for a Seanime TypeScript extension.
    public static func seanimeScript(typescript: Bool = false) throws -> String {
        try NovelScripts.source("vendor.js") + "\n" + SourceShims.source("common/shim-base.js") + "\n"
            + SourceShims.source("seanime/seanime-shim.js")
            + (typescript ? "\n" + SourceShims.source("seanime/ts-strip.js") : "")
    }

    /// The shim script of a Seanime online-streaming provider: `seanimeScript()` and the `load` of the two globals the
    /// stored script sets (`MediaSeanime.swift`). Pass the stored script so a TypeScript extension gets `ts-strip.js`.
    public static func seanimeStreamShim(for script: String? = nil) throws -> String {
        try seanimeScript(typescript: script.map(seanimeStreamIsTypeScript) ?? false)
            + "\n__seanimeShim.load(globalThis.__seanimeEntry, globalThis.__seanimeCode);"
    }

    /// Whether a stored Seanime stream script (`globalThis.__seanimeEntry = {…};` first) is a TypeScript extension.
    static func seanimeStreamIsTypeScript(_ script: String) -> Bool {
        let prefix = "globalThis.__seanimeEntry = "
        guard let line = script.split(separator: "\n", maxSplits: 1).first, line.hasPrefix(prefix) else { return false }
        var json = line.dropFirst(prefix.count)
        if json.hasSuffix(";") { json = json.dropLast() }
        return SourceShims.seanimeIsTypeScript(entryJSON: String(json))
    }
}
