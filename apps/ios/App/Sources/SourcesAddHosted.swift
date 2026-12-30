import Foundation
import MangaCore
import NovelRuntime
import SourceRuntime

/// Where the Add sheet runs Kotatsu, Shosetsu and IReader (APK or JAR) extensions: the shared Kotlin host in this
/// iPhone's runtime (the beta switch), or a connected Yorin server's Mihon engine (`mihon/call`). Both answer the same
/// `hosted.*` calls (docs/sources-everywhere.md, step 4).
enum HostedTarget {
    case thisIPhone
    case server(name: String, url: URL)

    /// This iPhone's runtime when it is on, else a connected server that runs Mihon; nil when neither.
    @MainActor
    static func available(app: AppModel) -> HostedTarget? {
        let hub = app.localExtensions
        if hub.isInBuild, hub.enabled {
            return .thisIPhone
        }
        return app.yorinServer.mihonHost().map { .server(name: $0.name, url: $0.url) }
    }

    /// Why nothing runs these formats here, in words (the switch, or no runtime in this build).
    @MainActor
    static func unavailableMessage(app: AppModel) -> String {
        let hub = app.localExtensions
        if hub.isInBuild, !hub.enabled {
            return "These extensions run on this iPhone, which needs extensions on this iPhone turned on, or on a "
                + "connected Yorin server."
        }
        return "These extensions need a connected Yorin server, or extensions on this iPhone (not in this build)."
    }

    var installedWhere: String {
        switch self {
        case .thisIPhone: "this iPhone"
        case let .server(name, _): name
        }
    }

    @MainActor
    func repo(format: HostedFormat, url: String, app: AppModel) async throws -> HostedRepo {
        switch self {
        case .thisIPhone: try await app.localExtensions.hostedRepo(format: format, url: url)
        case let .server(_, endpoint): try await YorinServerMihonHost(url: endpoint).hostedRepo(
                format: format,
                url: url
            )
        }
    }

    @MainActor
    func install(_ args: [String: any Sendable], repository: String, app: AppModel) async throws {
        switch self {
        case .thisIPhone:
            try await app.localExtensions.installHosted(args, repository: repository)
        case let .server(_, endpoint):
            _ = try await YorinServerMihonHost(url: endpoint).hostedInstall(args)
            await app.hostedServer.refresh()
        }
    }
}

@MainActor
extension ShimPreviewLoader {
    /// A Kotatsu parsers file (`.jar` address): one entry, installed with its sources into Manga.
    static func loadKotatsu(address: URL, app: AppModel) throws -> ShimPreview {
        guard let target = HostedTarget.available(app: app) else {
            throw LocalExtensionError(code: "unavailable", message: HostedTarget.unavailableMessage(app: app))
        }
        let stem = address.deletingPathExtension().lastPathComponent
        let name = stem.isEmpty ? "Kotatsu parsers" : stem
        let entry = ShimPreview.Entry(
            id: address.absoluteString, name: name, detail: "Kotatsu parsers · installs on \(target.installedWhere)",
            iconURL: nil, reason: nil, installed: false,
            work: .hosted(
                args: HostedCalls.kotatsuInstall(url: address.absoluteString, name: name),
                repository: address.absoluteString
            )
        )
        return ShimPreview(format: "kotatsu", url: address, name: name, entries: [entry], note: nil, hosted: target)
    }

    /// A Shosetsu repository (or a `shosetsu://` link): its scripts, read by the host.
    static func loadShosetsu(address: URL, app: AppModel) async throws -> ShimPreview {
        guard let target = HostedTarget.available(app: app) else {
            throw LocalExtensionError(code: "unavailable", message: HostedTarget.unavailableMessage(app: app))
        }
        let repo = try await target.repo(format: .shosetsu, url: address.absoluteString, app: app)
        let entries = repo.entries.map { entry in
            ShimPreview.Entry(
                id: entry.id, name: entry.name,
                detail: [SourceSections.languageName(entry.lang), entry.version.isEmpty ? "" : "v\(entry.version)"]
                    .filter { !$0.isEmpty }.joined(separator: " · "),
                iconURL: entry.iconUrl.flatMap(URL.init(string:)), reason: nil,
                installed: entry.installed && entry.installedVersion == entry.version,
                work: .hosted(args: HostedCalls.shosetsuInstall(repoURL: repo.url, id: entry.id), repository: repo.url),
                lang: entry.lang, version: entry.version
            )
        }
        return ShimPreview(
            format: "shosetsu",
            url: address,
            name: repo.name,
            entries: entries,
            note: nil,
            hosted: target
        )
    }

    /// The APK and JAR entries of an IReader repository that have no script: they run in the host. Empty (with the
    /// reason in `note`) when no host is here or it can't read the repository.
    static func ireaderHostedEntries(
        address: URL, scriptIDs: Set<String>, app: AppModel
    ) async -> (entries: [ShimPreview.Entry], note: String?, target: HostedTarget?) {
        guard let target = HostedTarget.available(app: app) else {
            return (
                [],
                "More entries (APK or JAR only) need extensions on this iPhone or a connected Yorin server",
                nil
            )
        }
        do {
            let repo = try await target.repo(format: .ireader, url: address.absoluteString, app: app)
            let entries = repo.entries.filter { $0.hasBinary && !scriptIDs.contains($0.pkg) }.map { entry in
                ShimPreview.Entry(
                    id: entry.pkg, name: entry.name,
                    detail: [SourceSections.languageName(entry.lang), entry.version.isEmpty ? "" : "v\(entry.version)"]
                        .filter { !$0.isEmpty }.joined(separator: " · "),
                    iconURL: entry.iconUrl.flatMap(URL.init(string:)), reason: nil,
                    installed: entry.installed && entry.installedVersion == entry.version,
                    work: .hosted(args: HostedCalls.ireaderInstall(entry), repository: address.absoluteString),
                    lang: entry.lang, version: entry.version
                )
            }
            return (entries, nil, target)
        } catch {
            return ([], "The APK and JAR entries could not be read: \(error.localizedDescription)", target)
        }
    }
}
