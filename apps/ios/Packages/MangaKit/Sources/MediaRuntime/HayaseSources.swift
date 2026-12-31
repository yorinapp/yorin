// swiftlint:disable line_length
import Foundation
import MediaCore
import SourceShims

// Hayase extensions (contracts/source-shims/hayase): a manifest lists torrent, subtitle and web-seed extensions (and
// Usenet ones, which Yorin lists but refuses in words). The shim parses the manifest and runs each extension in its own
// JavaScriptCore context beside the media prelude; offers go to the torrent engine like Stremio `infoHash` streams.

/// One manifest entry as `__hayaseShim.parseManifest` reports it.
public struct HayaseEntry: Sendable, Hashable, Identifiable {
    public enum Kind: String, Sendable { case torrent, subtitle, webseed, nzb, unknown }

    public var id: String
    public var name: String
    public var version: String
    public var kind: Kind
    public var supported: Bool
    /// Why it cannot run, in words.
    public var reason: String?
    public var codeURL: URL?
    public var iconURL: URL?
    public var settings: [MediaSettingDef]
    /// `hayase`, or `seanime` for an anime torrent provider of that format (it runs on the same offers path).
    public var origin: String
    /// The entry exactly as the shim reported it; `load` takes it back.
    let json: JSONValue

    init(json: JSONValue) {
        self.json = json
        id = json["id"]?.string ?? ""
        name = json["name"]?.string ?? id
        version = json["version"]?.string ?? ""
        kind = Kind(rawValue: json["kind"]?.string ?? "") ?? .unknown
        supported = json["supported"]?.bool ?? false
        reason = json["reason"]?.nonEmptyString
        codeURL = json["code"]?.nonEmptyString.flatMap { URL(string: $0) }
        iconURL = json["icon"]?.nonEmptyString.flatMap { URL(string: $0) }
        settings = MediaSettingDef.list(.array(json["settings"]?.array ?? []))
        origin = json["origin"]?.nonEmptyString ?? "hayase"
    }
}

extension HayaseEntry {
    /// An anime torrent provider of Seanime as a torrent entry (origin `seanime`), from the shim's manifest answer.
    public static func seanime(_ manifest: SeanimeManifest) -> HayaseEntry? {
        guard var object = (try? JSONValue.parse(manifest.raw))?.object else { return nil }
        object["kind"] = .string("torrent")
        object["origin"] = .string("seanime")
        object["supported"] = .bool(manifest.supported)
        return HayaseEntry(json: .object(object))
    }
}

/// A parsed manifest.
public struct HayaseManifest: Sendable, Hashable {
    public var url: URL
    public var version: Int
    public var name: String?
    public var entries: [HayaseEntry]
}

/// What the app asks a Hayase extension (the shim's `queryFrom` reads these fields).
public struct HayaseQuery: Sendable, Hashable {
    public var anilistID: Int64?
    public var titles: [String]
    public var episode: Int?
    public var episodeCount: Int?
    /// "1080", "720" ...
    public var resolution: String
    public var exclusions: [String]
    /// "movie" for a film.
    public var type: String?

    public init(
        anilistID: Int64?, titles: [String], episode: Int? = nil, episodeCount: Int? = nil,
        resolution: String = "1080", exclusions: [String] = [], type: String? = nil
    ) {
        self.anilistID = anilistID
        self.titles = titles
        self.episode = episode
        self.episodeCount = episodeCount
        self.resolution = resolution
        self.exclusions = exclusions
        self.type = type
    }

    var json: JSONValue {
        var object: [String: JSONValue] = [
            "titles": .array(titles.map(JSONValue.string)), "resolution": .string(resolution),
            "exclusions": .array(exclusions.map(JSONValue.string)),
        ]
        if let anilistID { object["anilistId"] = .number(Double(anilistID)) }
        if let episode { object["episode"] = .number(Double(episode)) }
        if let episodeCount { object["episodeCount"] = .number(Double(episodeCount)) }
        if let type { object["type"] = .string(type) }
        return .object(object)
    }
}

/// What a torrent source answered: offers the torrent engine can start, offers that play over HTTP, and the results it
/// had to skip.
public struct HayaseOffers: Sendable, Hashable {
    public var torrents: [StremioTorrent] = []
    public var direct: [MediaStream] = []
    public var skipped: Int = 0

    /// Maps the shim's `{offers, skipped}`.
    public static func read(_ value: JSONValue, sourceName: String) -> HayaseOffers {
        var result = HayaseOffers()
        result.skipped = value["skipped"]?.array?.count ?? 0
        for offer in value["offers"]?.array ?? [] {
            let title = offer["title"]?.string ?? ""
            if let hash = offer["infoHash"]?.nonEmptyString {
                let seeders = offer["seeders"]?.int
                var detail = title
                if let seeders, seeders > 0 { detail += " · \(seeders) seeders" }
                result.torrents.append(StremioTorrent(
                    infoHash: hash.lowercased(),
                    fileIdx: offer["fileIdx"]?.int,
                    sources: (offer["sources"]?.array ?? []).compactMap(\.string),
                    filename: title.isEmpty ? nil : title,
                    videoSize: offer["size"]?.int.map(Int64.init),
                    quality: quality(in: title),
                    addonName: sourceName,
                    detail: detail.isEmpty ? nil : detail,
                    seeders: seeders,
                    name: title.isEmpty ? nil : title
                ))
            } else if offer["direct"]?.bool == true, let url = offer["url"]?.nonEmptyString {
                result.direct.append(MediaStream(
                    url: url, quality: quality(in: title), label: sourceName,
                    sizeBytes: offer["size"]?.int.map(Int64.init)
                ))
            } else {
                result.skipped += 1
            }
        }
        return result
    }

    static func quality(in title: String) -> String? {
        for height in ["2160", "1440", "1080", "720", "576", "480", "360"] where title.contains(height) {
            return "\(height)p"
        }
        return nil
    }
}

/// One extension in its own JavaScriptCore context.
public actor HayaseHost {
    public nonisolated let entry: HayaseEntry
    private let context: MediaJSContext
    private let callTimeout: Duration

    /// Loads `code` as `entry` (a refused entry, such as Usenet, loads and answers every call with its reason). A Seanime
    /// torrent provider (`entry.origin == "seanime"`) runs the Seanime shim, which answers on `__seanimeRuntime`; its
    /// `loadEntryJSON` is the `{manifest, manifestUrl}` that shim loads with.
    public init(
        entry: HayaseEntry,
        code: String,
        scriptID: String,
        settings: [String: JSONValue] = [:],
        transport: any MediaHTTPTransport = URLSessionMediaTransport(),
        callTimeout: Duration = .seconds(45),
        loadEntryJSON: String? = nil
    ) async throws {
        self.entry = entry
        self.callTimeout = callTimeout
        let seanime = entry.origin == "seanime"
        let loadEntry = seanime ? (loadEntryJSON ?? entry.json.jsonString) : entry.json.jsonString
        context = try MediaJSContext(
            script: seanime
                ? MediaShims.seanimeScript(typescript: SourceShims.seanimeIsTypeScript(entryJSON: loadEntry))
                : MediaShims.source(.hayase),
            name: entry.origin,
            sourceID: scriptID, settings: settings, transport: transport,
            runtimeName: seanime ? "__seanimeRuntime" : "__hayaseRuntime"
        )
        _ = try await context.evaluate(
            expression: seanime ? "(__seanimeShim.load(a0, a1), 'ok')" : "(__hayaseShim.load(a0, a1), 'ok')",
            arguments: [loadEntry, code]
        )
    }

    deinit {
        context.dispose()
    }

    /// `__hayaseRuntime.describe()`.
    public func describe() async throws -> JSONValue {
        let text = try await context.evaluate(
            expression: entry.origin == "seanime" ? "__seanimeRuntime.describe()" : "__hayaseRuntime.describe()", arguments: []
        )
        return try JSONValue.parse(text)
    }

    public func updateSettings(_ values: [String: JSONValue]) async {
        await context.setSettings(values)
    }

    /// `test`, `single`, `batch`, `movie` or `subtitles`.
    public func invoke(_ method: String, _ arguments: [JSONValue]) async throws -> JSONValue {
        let argumentsJSON = JSONValue.array(arguments).jsonString
        let limit = callTimeout
        let context = context
        let json = try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await context.invoke(method, argumentsJSON: argumentsJSON) }
            group.addTask {
                try await Task.sleep(for: limit)
                throw MediaRuntimeError.timeout(method: method, seconds: Double(limit.components.seconds))
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else { throw CancellationError() }
            return first
        }
        return try JSONValue.parse(json)
    }

    public func offers(_ method: String, query: HayaseQuery) async throws -> HayaseOffers {
        try await HayaseOffers.read(invoke(method, [query.json]), sourceName: entry.name)
    }

    public func subtitles(query: HayaseQuery) async throws -> [SubtitleRef] {
        let value = try await invoke("subtitles", [query.json])
        return (value.array ?? []).compactMap { track in
            guard let url = track["url"]?.nonEmptyString else { return nil }
            return SubtitleRef(
                url: url, label: track["label"]?.string ?? entry.name, lang: track["lang"]?.nonEmptyString,
                format: track["format"]?.nonEmptyString, isDefault: track["default"]?.bool
            )
        }
    }
}

/// Reads a manifest text with the shim (version 2 `{manifestVersion, extensions}` or version 1 bare array).
public enum HayaseManifestReader {
    public static func parse(_ text: String, url: URL, transport: any MediaHTTPTransport = URLSessionMediaTransport()) async throws -> HayaseManifest {
        let context = try MediaJSContext(
            script: MediaShims.source(.hayase), name: "hayase-manifest", sourceID: "hayase.manifest", settings: [:],
            transport: transport, runtimeName: "__hayaseRuntime"
        )
        defer { context.dispose() }
        let json: String
        do {
            json = try await context.evaluate(
                expression: "JSON.stringify(__hayaseShim.parseManifest(a0, a1))", arguments: [text, url.absoluteString]
            )
        } catch {
            throw MediaRuntimeError.repository("This is not a Hayase manifest: \(error.localizedDescription)")
        }
        let value = try JSONValue.parse(json)
        return HayaseManifest(
            url: url,
            version: value["manifestVersion"]?.int ?? 2,
            name: value["name"]?.nonEmptyString,
            entries: (value["extensions"]?.array ?? []).map(HayaseEntry.init(json:))
        )
    }
}
