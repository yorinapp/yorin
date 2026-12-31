// swiftlint:disable line_length function_body_length cyclomatic_complexity
import ExtensionRuntime
import Foundation
import MangaCore
import MediaRuntime
import NovelRuntime
import SourceRuntime
import SwiftUI

/// What the Add sheet shows for the JS formats of step 3 and 5 (Paperback, Mana, Suwatte, Seanime, IReader JS): a
/// repository or manifest read by the same code the runtime uses, and the sources in it.
struct ShimPreview {
    enum Work {
        case manga(ShimRepoEntry)
        case novel(NovelRepoEntry)
        case seanimeStream(manifest: String, address: URL)
        case seanimeTorrent(manifest: String, address: URL)
        /// Kotatsu, Shosetsu or IReader (APK or JAR) in the shared Kotlin host: the `hosted.install` arguments.
        case hosted(args: [String: any Sendable], repository: String)
    }

    struct Entry: Identifiable {
        let id: String
        let name: String
        let detail: String
        let iconURL: URL?
        /// Why it cannot run on this device, in words.
        let reason: String?
        let installed: Bool
        let work: Work
        /// Its language code; empty when the format says none.
        var lang = ""
        var version = ""
        /// "Anime streams", "Anime torrents", "Manga" (Seanime).
        var kind = ""

        var runnable: Bool {
            reason == nil
        }
    }

    let format: String
    let url: URL
    let name: String
    let entries: [Entry]
    /// A line under the list (entries that need the JVM host, for example).
    let note: String?
    /// Where the host entries are installed (`hosted` work).
    var hosted: HostedTarget?

    var formatName: String {
        switch format {
        case "paperback": "Paperback repo"
        case "mana": "Mana repo"
        case "suwatte": "Suwatte list"
        case "seanime": entries.count > 1 ? "Seanime marketplace" : "Seanime extension"
        case "kotatsu": "Kotatsu parsers"
        case "shosetsu": "Shosetsu repo"
        default: "IReader repo"
        }
    }

    /// Repositories are remembered; a Seanime manifest is one extension.
    var isRepository: Bool {
        (format != "seanime" || entries.count > 1) && format != "kotatsu"
    }
}

enum ShimPreviewLoader {
    static let formats: Set<String> = ["paperback", "mana", "suwatte", "seanime", "ireader"]

    @MainActor
    static func load(format: String, address: URL, body: String, app: AppModel) async throws -> ShimPreview {
        if format == "ireader" {
            let (index, skipped) = try NovelRepoParser.parseIReader(body, repository: address)
            let installed = Set(app.novels.installed.map(\.pluginID))
            let entries = index.entries.map { entry in
                ShimPreview.Entry(
                    id: entry.pluginID, name: entry.name,
                    detail: "\(SourceSections.languageName(entry.lang)) · v\(entry.version)",
                    iconURL: entry.iconURL, reason: nil, installed: installed.contains(entry.pluginID),
                    work: .novel(entry),
                    lang: entry.lang, version: entry.version
                )
            }
            var all = entries
            var note: String?
            var target: HostedTarget?
            if skipped > 0 {
                // Entries with only an APK or a JAR run in the JVM host (this iPhone's runtime or a Yorin server).
                let hosted = await ireaderHostedEntries(
                    address: address, scriptIDs: Set(index.entries.map(\.pluginID)), app: app
                )
                all += hosted.entries
                note = hosted.note
                target = hosted.target
            }
            return ShimPreview(format: format, url: address, name: index.name, entries: all, note: note, hosted: target)
        }
        guard let shim = ShimFormat(rawValue: format)
        else { throw ShimRepositoryError.badAddress(address.absoluteString) }
        let repository = try ShimRepositoryReader.parse(shim, body: body, url: address)
        let installed = await Dictionary(
            app.extensions.installedExtensions().map { ($0.info.pkg, $0.info.versionName) },
            uniquingKeysWith: { first, _ in first }
        )
        let animeInstalled = await app.media.installedSeanime()
        // Mana book sources are installed in Novels as `mana.<id>` (`AppModel.installShimSource`).
        let novelInstalled = Dictionary(
            app.novels.installed.map { ($0.pluginID, $0.version) }, uniquingKeysWith: { first, _ in first }
        )
        let entries = repository.entries.map { entry -> ShimPreview.Entry in
            var reason = entry.reason
            let work: ShimPreview.Work
            // A Seanime entry carries its own manifest and address.
            let (manifest, manifestAddress) = entry.seanimeManifest ?? (body, address)
            switch entry.seanimeKind {
            case "stream"?:
                work = .seanimeStream(manifest: manifest, address: manifestAddress)
            case "torrent"?:
                work = .seanimeTorrent(manifest: manifest, address: manifestAddress)
            case "manga"?, nil:
                work = .manga(entry)
            default:
                work = .manga(entry)
                reason = reason ?? "This kind of Seanime extension is not supported in Yorin yet"
            }
            let have = (entry.isAnimeProvider ? animeInstalled : installed)[entry.pkg]
                ?? (entry.format == .mana ? novelInstalled[entry.pkg] : nil)
            let state = have.map { $0 == entry.version ? "Installed" : "Update from v\($0)" }
            let kind = switch entry.seanimeKind {
            case "stream"?: "Anime streams"
            case "torrent"?: "Anime torrents"
            case "manga"?: "Manga"
            default: ""
            }
            let detail = [
                kind,
                entry.format == .seanime ? "" : SourceSections.languageName(entry.lang),
                entry.version.isEmpty ? "" : "v\(entry.version)",
                state ?? "",
            ]
            .filter { !$0.isEmpty }.joined(separator: " · ")
            return ShimPreview.Entry(
                id: entry.pkg, name: entry.name, detail: detail, iconURL: entry.iconURL, reason: reason,
                installed: have == entry.version, work: work,
                // A Seanime `lang` is the content's: the pick list groups and filters by it, like Browse.
                lang: entry.lang, version: entry.version, kind: kind
            )
        }
        return ShimPreview(format: format, url: repository.url, name: repository.name, entries: entries, note: nil)
    }

    /// Remembers the repository and installs `chosen`; returns what failed, in words.
    @MainActor
    static func add(_ preview: ShimPreview, chosen: [ShimPreview.Entry], app: AppModel) async throws -> [String] {
        var failed: [String] = []
        switch preview.format {
        case "ireader":
            try await app.novels.manager.addIReaderRepository(preview.url)
        case "kotatsu":
            HostedRepositoryStore().add(url: preview.url.absoluteString, name: preview.name, kind: "kotatsu")
        case "shosetsu":
            HostedRepositoryStore().add(url: preview.url.absoluteString, name: preview.name, kind: "shosetsu")
        default:
            if let format = ShimFormat(rawValue: preview.format) {
                ShimRepositoryStore().add(format, url: preview.url.absoluteString)
            }
        }
        for entry in chosen {
            do {
                switch entry.work {
                case let .manga(source): try await app.installShimSource(source)
                case let .novel(plugin): _ = try await app.novels.manager.install(plugin)
                case let .hosted(args, repository):
                    guard let target = preview.hosted else {
                        throw LocalExtensionError(
                            code: "unavailable",
                            message: HostedTarget.unavailableMessage(app: app)
                        )
                    }
                    try await target.install(args, repository: repository, app: app)
                case let .seanimeStream(manifest, address):
                    _ = try await app.media.manager.installSeanimeStream(
                        manifest: manifest,
                        address: address,
                        payload: nil
                    )
                case let .seanimeTorrent(manifest, address):
                    _ = try await app.media.hayase.installSeanimeTorrent(
                        manifest: manifest,
                        address: address,
                        payload: nil
                    )
                }
            } catch {
                failed.append("\(entry.name): \(error.localizedDescription)")
            }
        }
        await app.refreshSources()
        await app.media.refresh()
        await app.novels.refresh()
        return failed
    }
}

extension AppModel {
    /// Installs a manga shim source. A Mana source whose chapters are documents (a book source, `ManaBundle`'s rule
    /// on its code) is installed in Novels instead, where it reads as text.
    func installShimSource(_ entry: ShimRepoEntry) async throws {
        guard entry.format == .mana, entry.supported, entry.inlineCode == nil, let codeURL = entry.codeURL else {
            try await extensions.installShimSource(entry)
            return
        }
        let (data, response) = try await URLSession.shared.data(for: URLRequest(
            url: codeURL, cachePolicy: .reloadIgnoringLocalCacheData
        ))
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw HTTPError.status(http.statusCode, url: codeURL)
        }
        let code = String(decoding: data, as: UTF8.self)
        if ManaBundle.isDocumentSource(code),
           let novel = ManaBundle.entry(entryJSON: entry.entryJSON, codeURL: codeURL, iconURL: entry.iconURL) {
            _ = try await novels.manager.install(novel)
            await novels.refresh()
            return
        }
        try await extensions.installShim(entry, code: code)
    }
}

extension MediaHub {
    /// The installed Seanime streaming and torrent providers: package name (`seanime.<id>`) to version.
    func installedSeanime() async -> [String: String] {
        await start()
        var found: [String: String] = [:]
        for source in await manager.installedSources() where source.entry.format == .seanime {
            found[source.entry.scriptID] = source.entry.version
        }
        for source in await hayase.installed() where source.entry.origin == "seanime" {
            found["seanime.\(source.entry.id)"] = source.entry.version
        }
        return found
    }

    /// Installs a marketplace's streaming or torrent provider.
    func installSeanime(_ entry: ShimRepoEntry) async throws {
        guard let (manifest, address) = entry.seanimeManifest else {
            throw MediaRuntimeError.repository("This Seanime extension has no manifest.")
        }
        if entry.seanimeKind == "torrent" {
            _ = try await hayase.installSeanimeTorrent(manifest: manifest, address: address, payload: nil)
        } else {
            _ = try await manager.installSeanimeStream(manifest: manifest, address: address, payload: nil)
        }
    }

    func uninstallSeanime(_ entry: ShimRepoEntry) async {
        if entry.seanimeKind == "torrent" {
            for source in await hayase.installed()
                where source.entry.origin == "seanime" && entry.pkg == "seanime.\(source.entry.id)" {
                try? await hayase.uninstall(source.id)
            }
        } else {
            for source in await manager.installedSources() where source.entry.scriptID == entry.pkg {
                try? await manager.uninstall(source.id)
            }
        }
    }
}
