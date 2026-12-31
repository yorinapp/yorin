import Foundation

/// A Mana book source as it is stored in the plugin store (contracts/source-shims/README.md, "Mana"): a marker line and
/// one JSON object (the `sources.json` entry as `{source, repoUrl}`, and the source's code). Its chapters are documents
/// (HTML or text), so it runs in the novel runtime through `__manaShim.loadNovel`, not in the manga context. The shim
/// loads from the bundled, pin-checked copy.
public struct ManaBundle: Sendable, Equatable {
    public static let marker = "//yorin-shim:mana"

    public let entryJSON: String
    public let code: String

    public init(entryJSON: String, code: String) {
        self.entryJSON = entryJSON
        self.code = code
    }

    public init?(script: String) {
        guard script.hasPrefix(Self.marker + "\n"), let newline = script.firstIndex(of: "\n"),
              let object = try? JSONSerialization.jsonObject(with: Data(script[script.index(after: newline)...].utf8)) as? [String: String],
              let entry = object["entry"], let code = object["code"]
        else { return nil }
        self.init(entryJSON: entry, code: code)
    }

    public var script: String {
        let body = (try? JSONSerialization.data(withJSONObject: ["entry": entryJSON, "code": code])) ?? Data()
        return "\(Self.marker)\n" + String(decoding: body, as: UTF8.self)
    }

    /// The shim's install rule (`__manaShim.isDocumentSource`): the code has an object key `document` (`{document:`,
    /// `, "document" :`), which only a source that sends chapters as documents has. A Mana repository index does not
    /// say which sources are books, so the code decides where a source is installed.
    public static func isDocumentSource(_ code: String) -> Bool {
        let bytes = Array(code.utf8)
        let word = Array("document".utf8)
        guard bytes.count > word.count else { return false }
        func space(_ byte: UInt8) -> Bool {
            byte == 0x20 || (0x09 ... 0x0D).contains(byte)
        }
        func quote(_ byte: UInt8) -> Bool {
            byte == 0x22 || byte == 0x27
        }
        var at = 0
        while at + word.count <= bytes.count {
            defer { at += 1 }
            guard bytes[at] == word[0], Array(bytes[at ..< at + word.count]) == word else { continue }
            var before = at
            if before > 0, quote(bytes[before - 1]) { before -= 1 }
            while before > 0, space(bytes[before - 1]) {
                before -= 1
            }
            guard before > 0, bytes[before - 1] == 0x7B || bytes[before - 1] == 0x2C else { continue }
            var after = at + word.count
            if after < bytes.count, quote(bytes[after]) { after += 1 }
            while after < bytes.count, space(bytes[after]) {
                after += 1
            }
            if after < bytes.count, bytes[after] == 0x3A { return true }
        }
        return false
    }

    /// The Novels entry of a Mana book source: plugin id `mana.<source id>` (its manga package name), the code's address.
    public static func entry(entryJSON: String, codeURL: URL, iconURL: URL?) -> NovelRepoEntry? {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(entryJSON.utf8))) as? [String: Any],
              let source = object["source"] as? [String: Any], let id = source["id"] as? String, !id.isEmpty,
              let repository = URL(string: object["repoUrl"] as? String ?? "") ?? URL(string: codeURL.absoluteString)
        else { return nil }
        let langs = source["supportedLanguages"] as? [String] ?? []
        let lang = langs.count == 1 ? String(langs[0].split(whereSeparator: { $0 == "_" || $0 == "-" }).first ?? "all").lowercased() : "all"
        return NovelRepoEntry(
            repository: repository, pluginID: "mana.\(id)", name: source["name"] as? String ?? id,
            site: source["website"] as? String ?? "", lang: lang, version: source["version"] as? String ?? "",
            scriptURL: codeURL, iconURL: iconURL, manaEntryJSON: entryJSON
        )
    }
}
