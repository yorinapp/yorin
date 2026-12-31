import Foundation
import MangaCore
import MangaData
import NovelCore
import SourceRuntime

/// Repositories, installs, updates and loaded plugins. Repositories are saved in `novel_source_repo`; installed
/// plugins live in the `NovelPluginStore`; a plugin's context is created on first use and kept.
public actor NovelSourceManager {
    private let database: AppDatabase
    private let store: NovelPluginStore
    private let transport: any NovelHTTPTransport
    private let storage: any NovelPluginStorage
    /// Browser mode for the plugins' requests; nil sends everything directly.
    public nonisolated let browser: NovelBrowserSupport?
    private var loaded: [Int64: NovelPlugin] = [:]
    /// Novel sources of the shared extension host (`setHosted`), by source id.
    private var hosted: [Int64: HostedNovelBackend] = [:]

    public init(
        database: AppDatabase,
        store: NovelPluginStore,
        transport: any NovelHTTPTransport = HTTPClientNovelTransport(),
        storage: any NovelPluginStorage = UserDefaultsNovelPluginStorage(),
        browser: NovelBrowserSupport? = nil
    ) {
        self.browser = browser
        self.database = database
        self.store = store
        self.transport = transport
        self.storage = storage
    }

    // MARK: Repositories

    public func repositories() async throws -> [NovelSourceRepoRecord] {
        try await database.novelSourceRepos()
    }

    /// Fetches `url` and remembers it when it is a plugin index.
    @discardableResult
    public func addRepository(_ url: URL) async throws -> NovelRepoIndex {
        let index: NovelRepoIndex
        do {
            index = try await fetchIndex(url)
        } catch let NovelRuntimeError.challenge(message, checked) {
            // A repository behind a browser check is still added: its row offers the check, and the list fills in
            // once the user has passed it.
            try await database.saveNovelSourceRepo(NovelSourceRepoRecord(
                url: url.absoluteString, name: "", kind: "lnreader", addedAt: .now
            ))
            throw NovelRuntimeError.challenge(message, url: checked)
        }
        try await database.saveNovelSourceRepo(NovelSourceRepoRecord(
            url: url.absoluteString,
            name: index.name,
            kind: "lnreader",
            addedAt: .now
        ))
        return index
    }

    public func removeRepository(_ url: URL) async throws {
        try await database.removeNovelSourceRepo(url: url.absoluteString)
    }

    public func fetchIndex(_ url: URL) async throws -> NovelRepoIndex {
        let response = try await get(url)
        return try NovelRepoParser.parse(response, repository: url)
    }

    /// Fetches an IReader repository index; its APK and JAR only entries are counted, not listed.
    public func fetchIReaderIndex(_ url: URL) async throws -> (index: NovelRepoIndex, skipped: Int) {
        try await NovelRepoParser.parseIReader(String(decoding: get(url), as: UTF8.self), repository: url)
    }

    /// Fetches `url` and remembers it as an IReader repository.
    @discardableResult
    public func addIReaderRepository(_ url: URL) async throws -> NovelRepoIndex {
        let (index, _) = try await fetchIReaderIndex(url)
        try await database.saveNovelSourceRepo(NovelSourceRepoRecord(
            url: url.absoluteString, name: index.name, kind: "ireader", addedAt: .now
        ))
        return index
    }

    /// The `ireader` body rule of `contracts/fixtures/sources/format-links.json`.
    public static func isIReaderIndex(url: String, body: String) -> Bool {
        SourceFormats.detectFormat(url, fetched: body).format == "ireader"
    }

    /// The entries of every saved repository; one that cannot be fetched is skipped (its error is returned).
    public func allIndexes() async throws -> (indexes: [NovelRepoIndex], failures: [URL: String]) {
        var indexes: [NovelRepoIndex] = []
        var failures: [URL: String] = [:]
        for repo in try await repositories() {
            guard let url = URL(string: repo.url) else { continue }
            do {
                if repo.kind == "ireader" {
                    try await indexes.append(fetchIReaderIndex(url).index)
                } else {
                    let text = try await String(decoding: get(url), as: UTF8.self)
                    if Self.isIReaderIndex(url: repo.url, body: text) {
                        // An IReader index restored with the LNReader repos (an older backup's field 6) is kept as one
                        // from now on, so the next backup writes it in `mangaRepos` (repo_layout_cases.json).
                        var record = repo
                        record.kind = "ireader"
                        try await database.saveNovelSourceRepo(record)
                        try indexes.append(NovelRepoParser.parseIReader(text, repository: url).index)
                    } else {
                        try indexes.append(NovelRepoParser.parse(Data(text.utf8), repository: url))
                    }
                }
            } catch {
                failures[url] = error.localizedDescription
            }
        }
        return (indexes, failures)
    }

    // MARK: Installed plugins

    /// Installed plugins whose files still match their hashes.
    public func installed() -> NovelPluginStore.Scan {
        store.scan()
    }

    public func install(_ entry: NovelRepoEntry) async throws -> InstalledNovelPlugin {
        var script = try await get(entry.scriptURL)
        if let runtimeURL = entry.runtimeURL, let json = entry.ireaderEntryJSON {
            let runtime = try await get(runtimeURL)
            script = Data(IReaderBundle(
                entryJSON: json, runtime: String(decoding: runtime, as: UTF8.self),
                code: String(decoding: script, as: UTF8.self)
            ).script.utf8)
        } else if let json = entry.manaEntryJSON {
            script = Data(ManaBundle(entryJSON: json, code: String(decoding: script, as: UTF8.self)).script.utf8)
        }
        // The plugin must load before it is kept.
        _ = try NovelPlugin(
            source: String(bytes: script, encoding: .utf8) ?? "",
            pluginID: entry.pluginID,
            transport: transport(for: entry.pluginID),
            storage: storage
        )
        let record = try store.install(entry, script: script)
        loaded[record.id] = nil
        return record
    }

    /// The host's novel sources now installed; a source that left the list is dropped from the loaded plugins.
    public func setHosted(_ backends: [HostedNovelBackend]) {
        let next = Dictionary(backends.map { ($0.sourceID, $0) }, uniquingKeysWith: { first, _ in first })
        for id in hosted.keys where next[id] == nil {
            loaded[id] = nil
        }
        hosted = next
    }

    public func uninstall(_ plugin: InstalledNovelPlugin) throws {
        // A host source is removed with its extension (Local extensions), not with a plugin file.
        guard plugin.hostedSourceID == nil else { return }
        loaded[plugin.id] = nil
        try store.remove(plugin)
        storage.clear(plugin: plugin.pluginID)
        browser?.hosts.clear(plugin: plugin.pluginID)
    }

    /// The plugin's own transport: the shared one, with browser mode when the app provides it.
    private func transport(for pluginID: String) -> any NovelHTTPTransport {
        guard let browser else { return transport }
        return NovelBrowserTransport(direct: transport, support: browser, pluginID: pluginID)
    }

    public func updates() async throws -> [(installed: InstalledNovelPlugin, available: NovelRepoEntry)] {
        let (indexes, _) = try await allIndexes()
        return NovelPluginStore.updates(installed: store.installed(), indexes: indexes)
    }

    /// The saved setting values of an installed plugin.
    public nonisolated func settings(pluginID: String) -> NovelPluginSettingsStore {
        NovelPluginSettingsStore(pluginID: pluginID, storage: storage)
    }

    /// Drops the running plugin so the next call loads it again and reads its settings afresh.
    public func reloadPlugin(sourceID: Int64) {
        loaded[sourceID] = nil
    }

    /// The running plugin for a source id; throws `notInstalled`, `integrity` or a load error.
    public func plugin(sourceID: Int64) throws -> NovelPlugin {
        if let plugin = loaded[sourceID] {
            return plugin
        }
        if let backend = hosted[sourceID] {
            let plugin = try NovelPlugin(hosted: backend)
            loaded[sourceID] = plugin
            return plugin
        }
        guard let record = store.installed().first(where: { $0.id == sourceID }) else {
            // A saved novel not moved to its source's new id yet still opens.
            if let backend = hosted.values.first(where: { $0.legacyIDs.contains(sourceID) }) {
                return try plugin(sourceID: backend.sourceID)
            }
            if store.scan().corrupt.contains(where: { $0.id == sourceID }),
               let corrupt = store.scan().corrupt.first(where: { $0.id == sourceID }) {
                throw NovelRuntimeError.integrity(pluginID: corrupt.pluginID)
            }
            throw NovelRuntimeError.notInstalled(sourceID)
        }
        let plugin = try NovelPlugin(
            source: store.script(for: record),
            pluginID: record.pluginID,
            transport: transport(for: record.pluginID),
            storage: storage
        )
        loaded[sourceID] = plugin
        return plugin
    }

    /// A repository or script address that answers with a browser check is a `challenge` at that address (the app
    /// offers
    /// the in-app browser), and one that answers with a site block page is `blocked`; any other status is a plain
    /// answer.
    static func checkError(for response: NovelHTTPResponse, requested: URL) -> NovelRuntimeError? {
        let address = URL(string: response.url) ?? requested
        let place = address.host(percentEncoded: false) ?? address.absoluteString
        // A 520 to 527 is the site being down, though its page has a block page's marks.
        if !(520 ... 527).contains(response.status),
           CloudflareChallenge.isBlockPage(headers: response.headers, body: response.body) {
            return .blocked("\(place) refused the request.", url: address.absoluteString)
        }
        let head = (String(bytes: response.body.prefix(4000), encoding: .utf8) ?? "").lowercased()
        let marked = ["just a moment", "cf-chl", "challenge-platform", "attention required", "ddos-guard"]
            .contains(where: head.contains)
        guard [403, 429, 503].contains(response.status),
              marked || response.headers["cf-mitigated"]?.lowercased() == "challenge" else { return nil }
        return .challenge("Blocked by a browser check at \(address.absoluteString)", url: address.absoluteString)
    }

    private func get(_ url: URL) async throws -> Data {
        let response = try await transport.send(NovelHTTPRequest(url: url.absoluteString))
        guard (200 ..< 300).contains(response.status) else {
            if let error = Self.checkError(for: response, requested: url) {
                throw error
            }
            throw NovelRuntimeError.repository("\(url.host ?? url.absoluteString) answered \(response.status).")
        }
        return response.body
    }
}
