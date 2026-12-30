import Foundation
import NovelRuntime
import Observation
import os
import SourceRuntime

/// The Kotatsu, Shosetsu and IReader extensions installed on a connected Yorin server (`hosted.install` through
/// `mihon/call`), as sources here: Kotatsu ones in Manga, the others in Novels, like the ones installed on this
/// iPhone. The list is the server's `installed` answer, remembered per server so the sources are there at launch
/// before the server answers (a server that doesn't answer is Paused: the sources stay, their calls fail).
@MainActor
@Observable
final class HostedServerHub {
    private static let key = "yorin.hostedServer.installed"
    private static let logger = Logger(subsystem: "Tachiyomi", category: "hosted-server")

    /// A server's hosted extensions.
    struct Entry: Codable, Hashable {
        var serverID: Int64
        var extensions: [LocalInstalledExtension]
    }

    private(set) var entries: [Entry] = []
    /// Package names whose repository lists a newer version.
    private(set) var updates: Set<String> = []

    /// Set by the app: sources changed (Manga list, Novels).
    @ObservationIgnored var onChange: (@MainActor () async -> Void)?
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private weak var servers: YorinServerHub?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        if let data = defaults.data(forKey: Self.key), let list = try? JSONDecoder().decode([Entry].self, from: data) {
            entries = list
        }
    }

    func attach(servers: YorinServerHub) {
        self.servers = servers
    }

    // MARK: Hosts

    private func host(_ serverID: Int64) -> YorinServerMihonHost? {
        guard let servers, let record = servers.server(serverID), !record.isOnThisIPhone,
              let urls = servers.urls(record), let url = URL(string: urls.mihonCall) else { return nil }
        return YorinServerMihonHost(url: url)
    }

    /// The server that has `pkg` installed.
    func serverID(pkg: String) -> Int64? {
        entries.first { $0.extensions.contains { $0.pkgName == pkg } }?.serverID
    }

    /// The package of the extension that has the source `id`.
    func pkg(owningSource id: Int64) -> String? {
        installed.first { $0.ext.sources.contains { Int64($0.id) == id } }?.ext.pkgName
    }

    func serverName(_ serverID: Int64) -> String {
        servers?.server(serverID)?.name ?? "Yorin server"
    }

    /// Every hosted extension on a server, with the server it is on.
    var installed: [(serverID: Int64, ext: LocalInstalledExtension)] {
        entries.flatMap { entry in entry.extensions.map { (entry.serverID, $0) } }
    }

    // MARK: Sources

    /// Kotatsu sources (and any non-novel hosted source) for the Manga list.
    func sources() -> [any InstalledSource] {
        installed.flatMap { serverID, ext -> [any InstalledSource] in
            guard let host = host(serverID) else { return [] }
            return ext.sources.filter { !$0.isNovel }.map { LocalExtensionSource(info: $0, host: host) }
        }
    }

    /// Shosetsu and IReader sources for Novels, with the extension's version and format.
    func novelHostSources() -> [(backend: HostedNovelBackend, version: String, format: String)] {
        installed.flatMap { serverID, ext in
            guard let host = host(serverID) else { return [(
                backend: HostedNovelBackend,
                version: String,
                format: String
            )]() }
            return ext.sources.filter(\.isNovel).map { info in
                let site = info.baseUrl.flatMap(URL.init(string:))
                return (
                    HostedNovelBackend(info: info, host: GatedLocalHost(host, site: site)),
                    ext.versionName,
                    info.format ?? ext.format ?? "tsundoku"
                )
            }
        }
    }

    // MARK: Reading the server

    /// Reads `installed` from every connected server that runs the engine, then the updates its repositories show.
    func refresh() async {
        guard let servers else { return }
        var next = entries
        for record in servers.servers where !record.isOnThisIPhone && record.parsedState == .connected
            && record.engines.contains(YorinServerRules.mihon) {
            guard let host = host(record.serverID) else { continue }
            do {
                let list = try await host.call("installed", as: [LocalInstalledExtension].self)
                let hosted = HostedServerList.hosted(list)
                next.removeAll { $0.serverID == record.serverID }
                if !hosted.isEmpty {
                    next.append(Entry(serverID: record.serverID, extensions: hosted))
                }
            } catch {
                Self.logger.error("A Yorin server's installed list failed: \(error.localizedDescription)")
            }
        }
        await apply(next)
        await checkUpdates()
    }

    /// A server was removed: its sources go with it.
    func forget(_ serverID: Int64) async {
        await apply(entries.filter { $0.serverID != serverID })
    }

    private func apply(_ next: [Entry]) async {
        let sameList = next == entries
        entries = next
        if let data = try? JSONEncoder().encode(next) {
            defaults.set(data, forKey: Self.key)
        }
        if !sameList {
            await onChange?()
        }
    }

    /// Asks the host to read the repositories the person added (`hosted.repo`) for versions newer than installed.
    func checkUpdates() async {
        var found = Set<String>()
        let repositories = HostedRepositoryStore().items
        for entry in entries {
            guard let host = host(entry.serverID) else { continue }
            for repo in repositories {
                guard let format = HostedFormat(rawValue: repo.kind),
                      let listing = try? await host.hostedRepo(format: format, url: repo.url) else { continue }
                found.formUnion(HostedServerList.updates(installed: entry.extensions, entries: listing.entries))
            }
        }
        updates = found
    }

    // MARK: Changes

    /// After an install on a server: read its list again so the new sources show at once.
    func installed(on serverID: Int64) async {
        await refresh()
    }

    func uninstall(pkg: String) async throws {
        guard let serverID = serverID(pkg: pkg), let host = host(serverID) else { return }
        do {
            _ = try await host.call("uninstall", ["pkgName": pkg], as: Bool.self)
        } catch let error as LocalExtensionError where error.code == "notInstalled" {
            // Already gone from the server.
        }
        await apply(entries.compactMap { entry in
            guard entry.serverID == serverID else { return entry }
            var copy = entry
            copy.extensions.removeAll { $0.pkgName == pkg }
            return copy.extensions.isEmpty ? nil : copy
        })
    }
}
