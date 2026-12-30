import Foundation
import ExtensionRuntime
import MangaData
import SourceRuntime
import YorinAccount

/// The manga source repos in backups (`ShioriExtras.mangaRepos`): the JavaScript repositories in `AppPreferences`,
/// the Aidoku source lists, the shim repositories and the rows of kinds this app doesn't run, kept as they came
/// (`docs/media-backup-format.md`, "ShioriExtras"). Kotatsu parser files and Shosetsu repositories run in the shared host and
/// are kept in `HostedRepositoryStore`. IReader indexes live with
/// the novel repos and are written and restored by `MangaData` (`novel_source_repo.kind = 'ireader'`). A restore adds
/// the ones missing here and never removes any.
@MainActor
enum MangaRepoBackup {
    /// The kinds this app runs; others in a backup are kept, not run. `ireader` is restored by `MangaData`.
    static let runs: Set<String> = [
        BackupMangaSourceRepo.Kind.yorinJS, BackupMangaSourceRepo.Kind.aidoku, BackupMangaSourceRepo.Kind.paperback,
        BackupMangaSourceRepo.Kind.mana, BackupMangaSourceRepo.Kind.suwatte, BackupMangaSourceRepo.Kind.seanime,
        BackupMangaSourceRepo.Kind.ireader, BackupMangaSourceRepo.Kind.kotatsu, BackupMangaSourceRepo.Kind.shosetsu,
    ]

    /// Where the kept rows are, as `[url, name, kind]` dictionaries.
    static let keptKey = "backup.keptMangaRepos"

    static func kept(defaults: UserDefaults = .standard) -> [BackupMangaSourceRepo] {
        (defaults.array(forKey: keptKey) as? [[String: String]] ?? []).compactMap { row in
            guard let url = row["url"], let kind = row["kind"] else { return nil }
            return BackupMangaSourceRepo(url: url, name: row["name"] ?? "", kind: kind)
        }
    }

    static func keep(_ repos: [BackupMangaSourceRepo], defaults: UserDefaults = .standard) {
        guard !repos.isEmpty else { return }
        let rows = (kept(defaults: defaults) + repos).map { ["url": $0.url, "name": $0.name, "kind": $0.kind] }
        defaults.set(rows, forKey: keptKey)
    }

    static func current(defaults: UserDefaults = .standard) -> [BackupMangaSourceRepo] {
        typealias Kind = BackupMangaSourceRepo.Kind
        let javaScript = defaults.stringArray(forKey: AppPreferences.Keys.extensionRepositories) ?? []
        return javaScript.map { BackupMangaSourceRepo(url: $0, kind: Kind.yorinJS) }
            + AidokuSourceLists.shared.urls.map { BackupMangaSourceRepo(url: $0, kind: Kind.aidoku) }
            + ShimRepositoryStore().items.map { BackupMangaSourceRepo(url: $0.url, kind: $0.format.rawValue) }
            + HostedRepositoryStore(defaults: defaults).items.map { BackupMangaSourceRepo(url: $0.url, name: $0.name, kind: $0.kind) }
            + kept(defaults: defaults).filter { row in
                // A row kept before these kinds ran is now in the hosted store: written once.
                !HostedRepositoryStore.kinds.contains(row.kind)
                    || !HostedRepositoryStore(defaults: defaults).items.contains { $0.url == row.url }
            }
    }

    /// Adds the backup's repos that aren't here yet (one address is one repo, by the setup URL normalisation).
    @discardableResult
    static func restore(_ repos: [BackupMangaSourceRepo], preferences: AppPreferences, app: AppModel) async -> Int {
        let lists = AidokuSourceLists.shared
        let local = preferences.extensionRepositories.map { (url: $0, kind: BackupMangaSourceRepo.Kind.yorinJS) }
            + lists.urls.map { (url: $0, kind: BackupMangaSourceRepo.Kind.aidoku) }
            + ShimRepositoryStore().items.map { (url: $0.url, kind: $0.format.rawValue) }
            + HostedRepositoryStore().items.map { (url: $0.url, kind: $0.kind) }
            + kept().map { (url: $0.url, kind: $0.kind) }
        let merged = BackupMangaSourceRepo.merge(repos, local: local, runs: runs) {
            SetupURL.normalize($0) ?? $0.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        keep(merged.kept)
        let added = merged.added.filter { $0.kind != BackupMangaSourceRepo.Kind.ireader }
        for repo in added {
            switch repo.kind {
            case BackupMangaSourceRepo.Kind.yorinJS: preferences.extensionRepositories.append(repo.url)
            case BackupMangaSourceRepo.Kind.aidoku: lists.urls.append(repo.url)
            case BackupMangaSourceRepo.Kind.kotatsu, BackupMangaSourceRepo.Kind.shosetsu:
                // Remembered here; their extensions install from the Add sheet (needs the runtime or a server).
                HostedRepositoryStore().add(url: repo.url, name: repo.name, kind: repo.kind)
            default:
                // A Paperback, Mana, Suwatte or Seanime repository is remembered here; its sources install from the Add sheet.
                if let format = ShimFormat(rawValue: repo.kind) { ShimRepositoryStore().add(format, url: repo.url) }
            }
        }
        if !added.isEmpty {
            // The same refresh the Sources pages do, so the new repos and lists list their sources at once.
            await SourcesPageModel.shared.load(app: app, preferences: preferences, reload: true)
        }
        return added.count
    }
}
