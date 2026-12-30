import Foundation

/// A Sora module's JSON (`sourceName`, `scriptUrl`, `language`, `type` ...) read for install. The module is stored as one
/// script: `globalThis.__soraModule = <the JSON>;` followed by the module's own script, and `sora-shim.js` runs after
/// both (contracts/source-shims/README.md, "Sora").
public struct SoraModule: Sendable, Hashable {
    public let name: String
    public let scriptURL: URL
    public let entry: MediaRepoEntry
    let json: JSONValue

    /// - Parameters:
    ///   - json: the module JSON file.
    ///   - address: where it was fetched; relative `scriptUrl` and `iconUrl` resolve against it, and the source id is
    ///     keyed by it (the media sources' id rule).
    public init(json data: Data, address: URL) throws {
        guard let value = try? JSONDecoder().decode(JSONValue.self, from: data), value.object != nil
        else { throw MediaRuntimeError.repository("This is not a Sora module: the file is not a JSON object.") }
        guard let name = value["sourceName"]?.nonEmptyString
        else { throw MediaRuntimeError.repository("This is not a Sora module: it has no sourceName.") }
        guard let script = value["scriptUrl"]?.nonEmptyString,
              let scriptURL = URL(string: script, relativeTo: address)?.absoluteURL
        else { throw MediaRuntimeError.repository("The Sora module \(name) has no scriptUrl.") }
        json = value
        self.name = name
        self.scriptURL = scriptURL
        let language = value["language"]?.string ?? ""
        entry = MediaRepoEntry(
            repository: address,
            format: .sora,
            scriptID: "sora." + Self.slug(name),
            name: name,
            lang: Self.langCode(language),
            types: Self.types(value["type"]?.string),
            pkg: nil,
            version: value["version"]?.string ?? "1.0.0",
            versionCode: nil,
            scriptURL: scriptURL,
            sha256: nil,
            iconURL: value["iconUrl"]?.nonEmptyString.flatMap { URL(string: $0, relativeTo: address)?.absoluteURL },
            nsfw: false,
            mediaApi: 1,
            baseUrl: value["baseUrl"]?.nonEmptyString,
            hasSettings: false
        )
    }

    /// What is stored as the source's script.
    public func bundle(script: Data) throws -> Data {
        guard let text = String(data: script, encoding: .utf8)
        else { throw MediaRuntimeError.load("The module's script is not UTF-8") }
        return Data(("globalThis.__soraModule = \(json.jsonString);\n" + text).utf8)
    }

    static func slug(_ name: String) -> String {
        let folded = name.lowercased().map { $0.isLetter || $0.isNumber ? $0 : "-" }
        return String(folded).split(separator: "-").joined(separator: "-")
    }

    /// "English (SUB)" -> `en`; the first words of a few common names, else `all`. The shim reports the same.
    static func langCode(_ language: String) -> String {
        let names = [
            "english": "en", "japanese": "ja", "spanish": "es", "french": "fr", "german": "de", "portuguese": "pt",
            "italian": "it", "russian": "ru", "arabic": "ar", "korean": "ko", "chinese": "zh", "indonesian": "id",
            "turkish": "tr", "hindi": "hi", "thai": "th", "vietnamese": "vi",
        ]
        let first = language.lowercased().split(whereSeparator: { !$0.isLetter }).first.map(String.init) ?? ""
        return names[first] ?? (first.count == 2 ? first : "all")
    }

    /// Sora's `type` (anime, movies, shows, or a mix) as the media types.
    static func types(_ text: String?) -> [String] {
        let lower = (text ?? "anime").lowercased()
        var out: [String] = []
        if lower.contains("anime") { out.append("anime") }
        if lower.contains("movie") || lower.contains("film") { out.append("movie") }
        if ["show", "tv", "series", "drama"].contains(where: lower.contains) { out.append("tv") }
        return out.isEmpty ? ["anime"] : out
    }
}
