// swiftlint:disable line_length optional_data_string_conversion statement_position
import Foundation
import MediaCore
import SourceShims

/// Installed Hayase extensions: add a manifest, install and remove its entries, keep them loaded, and ask them for
/// torrent offers and subtitles. State is one JSON file (`hayase.json`) in `directory`; settings go through the same
/// store as media sources, keyed by `md5(manifest|id)`.
public actor HayaseManager {
    public struct Installed: Sendable, Identifiable {
        public let id: Int64
        public let entry: HayaseEntry
        public let manifestURL: URL
        public let host: HayaseHost?
        /// Set when the code could not be loaded.
        public let problem: String?
    }

    private struct Record: Codable {
        var manifest: String
        var entry: String
        var code: String
        /// Seanime torrent providers: the `{manifest, manifestUrl}` the Seanime shim loads with.
        var loadEntry: String?
    }

    private struct State: Codable {
        var manifests: [String] = []
        var sources: [Record] = []
    }

    private let file: URL
    private let settings: MediaSettingsStore
    private let transport: any MediaHTTPTransport
    private let session: URLSession
    private var state = State()
    private var loaded: [Int64: Installed] = [:]

    public init(
        directory: URL,
        settings: MediaSettingsStore = MediaSettingsStore(),
        transport: any MediaHTTPTransport = URLSessionMediaTransport(),
        session: URLSession = .shared
    ) {
        file = directory.appendingPathComponent("hayase.json")
        self.settings = settings
        self.transport = transport
        self.session = session
    }

    public static func defaultDirectory() throws -> URL {
        try FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("HayaseSources", isDirectory: true)
    }

    public static func sourceID(manifest: URL, entryID: String) -> Int64 {
        MediaSourceID.generate(repository: manifest.absoluteString, scriptID: entryID)
    }

    // MARK: Loading

    public func loadInstalled() async {
        state = (try? JSONDecoder().decode(State.self, from: Data(contentsOf: file))) ?? State()
        loaded = [:]
        for record in state.sources {
            if let installed = await load(record) {
                loaded[installed.id] = installed
            }
        }
    }

    private func load(_ record: Record) async -> Installed? {
        guard let manifest = URL(string: record.manifest),
              let json = try? JSONValue.parse(record.entry) else { return nil }
        let entry = HayaseEntry(json: json)
        let id = Self.sourceID(manifest: manifest, entryID: entry.id)
        let scriptID = "\(entry.origin).\(entry.id)"
        do {
            let host = try await HayaseHost(
                entry: entry, code: record.code, scriptID: scriptID,
                settings: settings.values(for: id, definitions: entry.settings), transport: transport,
                loadEntryJSON: record.loadEntry
            )
            return Installed(id: id, entry: entry, manifestURL: manifest, host: host, problem: nil)
        } catch {
            return Installed(
                id: id,
                entry: entry,
                manifestURL: manifest,
                host: nil,
                problem: error.localizedDescription
            )
        }
    }

    // MARK: Manifests

    public func manifests() -> [URL] {
        state.manifests.compactMap(URL.init(string:))
    }

    /// Fetches and reads a manifest, and remembers it.
    @discardableResult
    public func addManifest(_ url: URL) async throws -> HayaseManifest {
        let manifest = try await fetchManifest(url)
        if !state.manifests.contains(url.absoluteString) {
            state.manifests.append(url.absoluteString)
            try save()
        }
        return manifest
    }

    public func fetchManifest(_ url: URL) async throws -> HayaseManifest {
        let (data, response) = try await session.data(for: URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData
        ))
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw MediaRuntimeError.repository("\(url.absoluteString) answered HTTP \(http.statusCode).")
        }
        return try await HayaseManifestReader.parse(
            String(decoding: data, as: UTF8.self),
            url: url,
            transport: transport
        )
    }

    /// Forgets a manifest; its installed extensions stay.
    public func removeManifest(_ url: URL) throws {
        state.manifests.removeAll { $0 == url.absoluteString }
        try save()
    }

    // MARK: Installed

    public func installed() -> [Installed] {
        loaded.values.sorted { $0.entry.name.localizedCaseInsensitiveCompare($1.entry.name) == .orderedAscending }
    }

    /// Downloads `entry`'s code and loads it. A Usenet or code-less entry is refused with its reason.
    @discardableResult
    public func install(_ entry: HayaseEntry, from manifest: URL) async throws -> Installed {
        guard entry.supported, let codeURL = entry.codeURL
        else { throw MediaRuntimeError.repository(entry.reason ?? "\(entry.name) cannot run in Yorin.") }
        let (data, response) = try await session.data(for: URLRequest(
            url: codeURL,
            cachePolicy: .reloadIgnoringLocalCacheData
        ))
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw MediaRuntimeError.repository("\(codeURL.absoluteString) answered HTTP \(http.statusCode).")
        }
        return try await install(entry, code: String(decoding: data, as: UTF8.self), from: manifest)
    }

    @discardableResult
    public func install(_ entry: HayaseEntry, code: String, from manifest: URL) async throws -> Installed {
        guard entry.supported
        else { throw MediaRuntimeError.repository(entry.reason ?? "\(entry.name) cannot run in Yorin.") }
        let record = Record(manifest: manifest.absoluteString, entry: entry.json.jsonString, code: code)
        guard let installed = await load(record)
        else { throw MediaRuntimeError.load("The extension could not be read.") }
        if let problem = installed.problem {
            throw MediaRuntimeError.load(problem)
        }
        state.sources
            .removeAll {
                $0.manifest == record.manifest && HayaseEntry(json: (try? JSONValue.parse($0.entry)) ?? .null)
                    .id == entry
                    .id
            }
        state.sources.append(record)
        try save()
        loaded[installed.id] = installed
        return installed
    }

    /// Installs one Seanime anime torrent provider: the manifest (read by the Seanime shim) and its payload. It shows
    /// up
    /// beside the Hayase sources and answers the same way.
    @discardableResult
    public func installSeanimeTorrent(
        manifest summary: String,
        address: URL,
        payload: String?
    ) async throws -> Installed {
        let (text, address) = try await SeanimeManifest.complete(manifest: summary, address: address, session: session)
        guard let parsed = try SeanimeManifest.parse(text, url: address), parsed.kind == "torrent"
        else { throw MediaRuntimeError.repository("This Seanime extension is not an anime torrent provider.") }
        guard parsed.supported
        else {
            throw MediaRuntimeError.repository(parsed.reason ?? "This Seanime extension is not supported in Yorin.")
        }
        var code = payload ?? parsed.payload
        if code == nil, let url = parsed.payloadURL {
            let (data, response) = try await session.data(for: URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData
            ))
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                throw MediaRuntimeError.repository("\(url.absoluteString) answered HTTP \(http.statusCode).")
            }
            code = String(decoding: data, as: UTF8.self)
        }
        guard let entry = HayaseEntry.seanime(parsed)
        else { throw MediaRuntimeError.load("The extension could not be read.") }
        let display = entry.json.jsonString
        let manifestObject = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? [:]
        let loadEntry = String(decoding: (try? JSONSerialization.data(
            withJSONObject: ["manifest": manifestObject, "manifestUrl": address.absoluteString], options: [.sortedKeys]
        )) ?? Data(), as: UTF8.self)
        let record = Record(manifest: address.absoluteString, entry: display, code: code ?? "", loadEntry: loadEntry)
        guard let installed = await load(record)
        else { throw MediaRuntimeError.load("The extension could not be read.") }
        if let problem = installed.problem {
            throw MediaRuntimeError.load(problem)
        }
        state.sources
            .removeAll {
                $0.manifest == record.manifest && HayaseEntry(json: (try? JSONValue.parse($0.entry)) ?? .null)
                    .id == installed.entry.id
            }
        state.sources.append(record)
        try save()
        loaded[installed.id] = installed
        return installed
    }

    public func uninstall(_ id: Int64) throws {
        guard let installed = loaded[id] else { return }
        state.sources.removeAll {
            $0.manifest == installed.manifestURL.absoluteString
                && HayaseEntry(json: (try? JSONValue.parse($0.entry)) ?? .null).id == installed.entry.id
        }
        settings.removeAll(for: id, definitions: installed.entry.settings)
        loaded[id] = nil
        try save()
    }

    public func setSetting(_ value: JSONValue?, key: String, for id: Int64) async {
        guard let installed = loaded[id] else { return }
        let secret = installed.entry.settings.first { $0.key == key }?.isSecret ?? false
        settings.set(value, key: key, secret: secret, for: id)
        await installed.host?.updateSettings(settings.values(for: id, definitions: installed.entry.settings))
    }

    // MARK: Asking

    /// Torrent offers from every installed torrent and web-seed extension, for an episode (`single`), a batch or a
    /// film. A source that fails adds its message to `problems`; the others still answer.
    public func offers(
        for query: HayaseQuery,
        methods: [String] = ["single", "batch"]
    ) async -> (offers: HayaseOffers, problems: [String]) {
        let hosts = loaded.values.filter { $0.entry.kind == .torrent || $0.entry.kind == .webseed }
        var merged = HayaseOffers()
        var problems: [String] = []
        var seen = Set<String>()
        await withTaskGroup(of: (String, Result<HayaseOffers, Error>).self) { group in
            for source in hosts {
                guard let host = source.host else {
                    problems.append("\(source.entry.name): \(source.problem ?? "not loaded")")
                    continue
                }
                for method in methods {
                    group.addTask {
                        do { return try await (
                            source.entry.name,
                            Result<HayaseOffers, Error>.success(host.offers(method, query: query))
                        ) } catch { return (source.entry.name, .failure(error)) }
                    }
                }
            }
            for await (name, result) in group {
                switch result {
                case let .success(offers):
                    merged.torrents += offers.torrents.filter { seen.insert($0.infoHash).inserted }
                    merged.direct += offers.direct
                    merged.skipped += offers.skipped
                case let .failure(error):
                    if !(error is CancellationError) {
                        problems.append("\(name): \(error.localizedDescription)")
                    }
                }
            }
        }
        return (merged, problems)
    }

    /// Subtitle tracks from every installed subtitle extension.
    public func subtitles(for query: HayaseQuery) async -> [SubtitleRef] {
        var tracks: [SubtitleRef] = []
        for source in loaded.values where source.entry.kind == .subtitle {
            if let host = source.host, let found = try? await host.subtitles(query: query) {
                tracks += found
            }
        }
        return tracks
    }

    private func save() throws {
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(state).write(to: file, options: .atomic)
    }
}
