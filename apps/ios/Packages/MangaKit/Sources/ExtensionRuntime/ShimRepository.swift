// swiftlint:disable cyclomatic_complexity function_body_length
import Foundation
import SourceShims

/// One source a shim repository (or Seanime manifest) offers.
public struct ShimRepoEntry: Sendable, Hashable, Identifiable {
    public let format: ShimFormat
    /// The source's id inside its repository.
    public let sourceID: String
    public let name: String
    public let version: String
    public let lang: String
    public let nsfw: Bool
    public let iconURL: URL?
    public let website: String?
    /// The code's address; nil when the code is in the manifest itself (Seanime `payload`).
    public let codeURL: URL?
    public let inlineCode: String?
    /// What the format's `load(entryJSON, code)` takes.
    public let entryJSON: String
    public let supported: Bool
    /// Why it cannot run, in words.
    public let reason: String?
    public let repository: URL
    /// Seanime only: `manga`, `stream`, `torrent`, `plugin` or `unknown`; nil for the other formats.
    public let seanimeKind: String?

    public var id: String {
        pkg
    }

    /// The extension package name it installs under.
    public var pkg: String {
        "\(format.rawValue).\(sourceID)"
    }

    /// A Seanime online-streaming or torrent provider: installed in the media hosts and listed under Anime.
    public var isAnimeProvider: Bool {
        seanimeKind == "stream" || seanimeKind == "torrent"
    }

    /// The Seanime manifest of this entry and the address it resolves against.
    public var seanimeManifest: (manifest: String, address: URL)? {
        guard format == .seanime,
              let wrapper = (try? JSONSerialization.jsonObject(with: Data(entryJSON.utf8))) as? [String: Any],
              let item = wrapper["manifest"], JSONSerialization.isValidJSONObject(item),
              let data = try? JSONSerialization.data(withJSONObject: item),
              let address = (wrapper["manifestUrl"] as? String).flatMap(URL.init(string:))
        else { return nil }
        return (String(decoding: data, as: UTF8.self), address)
    }
}

/// A fetched repository: Paperback `versioning.json`, Mana `sources.json`, Suwatte `runners.json` or one Seanime
/// manifest.
public struct ShimRepository: Sendable, Hashable {
    public let format: ShimFormat
    /// The address as given (the repository base for Paperback).
    public let url: URL
    public let name: String
    public let entries: [ShimRepoEntry]
}

public enum ShimRepositoryError: Error, LocalizedError, Equatable {
    case notARepository(ShimFormat)
    case badAddress(String)

    public var errorDescription: String? {
        switch self {
        case let .notARepository(format): "This is not a \(format.displayName) repository."
        case let .badAddress(text): "\(text) is not a valid address."
        }
    }
}

/// Reads the repository files of the manga shim formats (`contracts/fixtures/sources/<format>/`).
public enum ShimRepositoryReader {
    /// Paperback: the repository base (the folder of `versioning.json`).
    public static func paperbackBase(_ url: URL) -> URL {
        var text = url.absoluteString
        if let range = text.range(of: "versioning.json", options: [.caseInsensitive, .backwards]),
           text.hasSuffix(String(text[range])) {
            text.removeSubrange(range)
        }
        while text.hasSuffix("/") {
            text.removeLast()
        }
        return URL(string: text) ?? url
    }

    /// Where `versioning.json` is for a Paperback repository base.
    public static func paperbackIndexURL(_ base: URL) -> URL {
        base.appendingPathComponent("versioning.json")
    }

    public static func parse(_ format: ShimFormat, body: String, url: URL) throws -> ShimRepository {
        switch format {
        case .paperback: try paperback(body, url: url)
        case .mana: try listed(.mana, body: body, url: url, listKey: "sources", nameKey: "repositoryName")
        case .suwatte:
            // A v1 list has `runners` (code in runners/); the newer catalog has `sources` (code in sources/).
            try listed(
                .suwatte,
                body: body,
                url: url,
                listKey: object(body)?["runners"] is [Any] ? "runners" : "sources",
                nameKey: "listName"
            )
        case .seanime: try seanime(body, url: url)
        }
    }

    private static func object(_ body: String) -> [String: Any]? {
        (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
    }

    private static func text(_ value: Any?) -> String? {
        if let string = value as? String {
            return string.isEmpty ? nil : string
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return nil
    }

    private static func json(_ value: Any) -> String {
        (try? JSONSerialization.data(withJSONObject: value, options: [.sortedKeys]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
    }

    private static func language(_ value: Any?) -> String {
        let first = (value as? [Any])?.first ?? value
        guard let raw = text(first) else { return "all" }
        let code = raw.split(whereSeparator: { $0 == "_" || $0 == "-" }).first.map { String($0).lowercased() } ?? "all"
        return code.isEmpty ? "all" : code
    }

    // MARK: Paperback

    private static func paperback(_ body: String, url: URL) throws -> ShimRepository {
        guard let root = object(body), let sources = root["sources"] as? [[String: Any]], root["builtWith"] != nil
        else { throw ShimRepositoryError.notARepository(.paperback) }
        let base = paperbackBase(url)
        let builtWith = root["builtWith"] ?? [:]
        let name = ((root["repository"] as? [String: Any])?["name"] as? String) ?? base.host() ?? base.absoluteString
        // The 0.8 toolchain writes `<id>/source.js`; 0.9 (1.0.0-alpha) writes `<id>/index.js`.
        let toolchain = builtWith as? [String: Any]
        let version = text(toolchain?["types"]) ?? text(toolchain?["toolchain"]) ?? ""
        let bundleFile = version.hasPrefix("0.") && !version.hasPrefix("0.9") ? "source.js" : "index.js"
        let entries: [ShimRepoEntry] = sources.compactMap { source in
            guard let id = text(source["id"]) else { return nil }
            // 0.8 intents: 1 is chapters, 2 is tracking. A tracker without chapters has nothing to read.
            let tracker = bundleFile == "source.js" && ((source["intents"] as? Int) ?? 0) & 3 == 2
            let adult = (text(source["contentRating"]) ?? "").uppercased() == "ADULT"
            let icon = text(source["icon"]).flatMap { URL(
                string: "\(id)/includes/\($0)",
                relativeTo: base.appendingPathComponent("")
            )?.absoluteURL }
            return ShimRepoEntry(
                format: .paperback, sourceID: id, name: text(source["name"]) ?? id,
                version: text(source["version"]) ?? "",
                lang: language(source["language"]), nsfw: adult, iconURL: icon,
                website: text(source["websiteBaseURL"]) ?? text(source["website"]),
                codeURL: URL(string: "\(id)/\(bundleFile)", relativeTo: base.appendingPathComponent(""))?.absoluteURL,
                inlineCode: nil,
                entryJSON: json(["source": source, "builtWith": builtWith, "repoUrl": base.absoluteString]),
                supported: !tracker, reason: tracker ? "Paperback trackers are not supported in Yorin" : nil,
                repository: base, seanimeKind: nil
            )
        }
        return ShimRepository(format: .paperback, url: base, name: name, entries: entries)
    }

    // MARK: Mana and Suwatte

    private static func listed(
        _ format: ShimFormat,
        body: String,
        url: URL,
        listKey: String,
        nameKey: String
    ) throws -> ShimRepository {
        guard let root = object(body), let list = root[listKey] as? [[String: Any]], root["builtWith"] == nil
        else { throw ShimRepositoryError.notARepository(format) }
        let folder = format == .mana || listKey == "sources" ? "sources" : "runners"
        let ext = format == .mana ? "mana" : "stt"
        let entryKey = format == .mana ? "source" : "runner"
        let listKeyName = format == .mana ? "repoUrl" : "listUrl"
        let entries: [ShimRepoEntry] = list.compactMap { item in
            guard let id = text(item["id"]) else { return nil }
            let path = text(item["path"]) ?? text(item["name"]) ?? id
            let environment = text(item["environment"]) ?? "source"
            let tracker = !["source", "jsc"].contains(environment.lowercased())
            let novels = !tracker && format == .suwatte && ((item["capabilities"] as? [Any]) ?? [])
                .contains { ($0 as? String) == "novels" }
            return ShimRepoEntry(
                format: format, sourceID: id, name: text(item["name"]) ?? id, version: text(item["version"]) ?? "",
                lang: language(item["supportedLanguages"] ?? item["languages"]),
                // 0 safe, 1 mixed (most scanlation sites), 2 NSFW, as the shims read it.
                nsfw: (item["rating"] as? Int ?? 0) >= 2 || (text(item["rating"]) ?? "") == "NSFW",
                iconURL: text(item["thumbnail"]).flatMap { URL(string: $0, relativeTo: url)?.absoluteURL },
                website: text(item["website"]),
                codeURL: URL(string: "\(folder)/\(path).\(ext)", relativeTo: url)?.absoluteURL
                    ?? URL(
                        string: "\(folder)/\(path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? path).\(ext)",
                        relativeTo: url
                    )?.absoluteURL,
                inlineCode: nil,
                entryJSON: json([entryKey: item, listKeyName: url.absoluteString]),
                supported: !tracker && !novels,
                reason: tracker ? "\(format.displayName) trackers are not supported in Yorin"
                    : novels ? "Suwatte novel sources are not supported in Yorin yet" : nil,
                repository: url, seanimeKind: nil
            )
        }
        return ShimRepository(
            format: format,
            url: url,
            name: text(root[nameKey]) ?? url.host() ?? url.absoluteString,
            entries: entries
        )
    }

    // MARK: Seanime

    /// A marketplace entry with its own manifest in place of the summary (`SeanimeManifest.complete`).
    static func completeSeanime(_ entry: ShimRepoEntry, session: URLSession) async throws -> ShimRepoEntry {
        guard let wrapper = object(entry.entryJSON),
              let item = wrapper["manifest"] as? [String: Any] else { return entry }
        let address = (wrapper["manifestUrl"] as? String).flatMap(URL.init(string:)) ?? entry.repository
        let (manifest, url) = try await SeanimeManifest.complete(
            manifest: json(item),
            address: address,
            session: session
        )
        guard manifest != json(item), let full = try SeanimeManifest.parse(manifest, url: url) else { return entry }
        return ShimRepoEntry(
            format: .seanime, sourceID: entry.sourceID, name: entry.name, version: full.version, lang: entry.lang,
            nsfw: entry.nsfw || full.nsfw, iconURL: entry.iconURL, website: full.website ?? entry.website,
            codeURL: full.payloadURL, inlineCode: full.payload,
            entryJSON: json(["manifest": object(manifest) ?? [:], "manifestUrl": url.absoluteString]),
            supported: full.supported, reason: full.reason, repository: entry.repository, seanimeKind: full.kind
        )
    }

    /// A Seanime extension manifest. Manga providers install in the manga context, streaming and torrent providers in
    /// the media context (the app routes by `seanimeKind`). Reasons come from the shim itself.
    private static func seanime(_ body: String, url: URL) throws -> ShimRepository {
        if let list = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [[String: Any]] {
            guard SeanimeManifest.looksLikeList(list) else { throw ShimRepositoryError.notARepository(.seanime) }
            // A marketplace: every item is read like a single manifest; plugins and other kinds stay listed,
            // unsupported.
            let entries = try SeanimeManifest.parseList(body, url: url).map { parsed, address, item in
                ShimRepoEntry(
                    format: .seanime, sourceID: parsed.id, name: parsed.name, version: parsed.version,
                    lang: parsed.lang,
                    nsfw: parsed.nsfw,
                    iconURL: parsed.icon.flatMap { URL(string: $0, relativeTo: address)?.absoluteURL },
                    website: parsed.website, codeURL: parsed.payloadURL, inlineCode: parsed.payload,
                    entryJSON: json(["manifest": item, "manifestUrl": address.absoluteString]),
                    supported: parsed.supported, reason: parsed.reason, repository: url, seanimeKind: parsed.kind
                )
            }
            return ShimRepository(format: .seanime, url: url, name: url.host() ?? url.absoluteString, entries: entries)
        }
        guard let parsed = try SeanimeManifest.parse(body, url: url)
        else { throw ShimRepositoryError.notARepository(.seanime) }
        let entry = ShimRepoEntry(
            format: .seanime, sourceID: parsed.id, name: parsed.name, version: parsed.version, lang: parsed.lang,
            nsfw: parsed.nsfw, iconURL: parsed.icon.flatMap { URL(string: $0, relativeTo: url)?.absoluteURL },
            website: parsed.website, codeURL: parsed.payloadURL, inlineCode: parsed.payload,
            entryJSON: json(["manifest": object(body) ?? [:], "manifestUrl": url.absoluteString]),
            supported: parsed.supported, reason: parsed.reason, repository: url, seanimeKind: parsed.kind
        )
        return ShimRepository(format: .seanime, url: url, name: parsed.name, entries: [entry])
    }
}
