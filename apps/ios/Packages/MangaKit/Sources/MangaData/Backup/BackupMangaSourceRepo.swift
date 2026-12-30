import Foundation

/// A manga source repo in `ShioriExtras.mangaRepos` (field 7): a Yorin JS `index.json`, an Aidoku source list, the
/// repo of a shim format, an IReader index, a Kotatsu parsers file or a Shosetsu repository
/// (`docs/media-backup-format.md`, "ShioriExtras"). APK repos never go here (Android writes Mihon's in top-level 106),
/// so Mihon and Aniyomi never see one they can't install. All three fields are always written.
public struct BackupMangaSourceRepo: Equatable, Sendable {
    /// The repo's format (`contracts/fixtures/sources/format-links.json` ids).
    public enum Kind {
        public static let yorinJS = "yorin-js"
        public static let aidoku = "aidoku"
        public static let paperback = "paperback"
        public static let mana = "mana"
        public static let suwatte = "suwatte"
        /// A Seanime extension manifest.
        public static let seanime = "seanime"
        /// An IReader index, for its JS and its APK/JAR entries alike; this app keeps it with its novel repos
        /// (`novel_source_repo.kind`) and runs its JS entries.
        public static let ireader = "ireader"
        /// A Kotatsu parsers file (its address); runs only where the JVM host does (Android).
        public static let kotatsu = "kotatsu"
        /// A Shosetsu repository; runs only where the JVM host does (Android).
        public static let shosetsu = "shosetsu"
    }

    public var url: String
    public var name = ""
    public var kind: String

    public init(url: String, name: String = "", kind: String) {
        self.url = url
        self.name = name
        self.kind = kind
    }

    init(protobuf data: Data) throws {
        typealias Field = BackupFieldPlan.MangaSourceRepo
        url = ""
        kind = ""
        var reader = Protobuf.Reader(data)
        for (field, value) in try reader.fields() {
            switch field {
            case Field.url: url = value.string
            case Field.name: name = value.string
            case Field.kind: kind = value.string
            default: break
            }
        }
    }

    func protobuf() -> Data {
        typealias Field = BackupFieldPlan.MangaSourceRepo
        var writer = Protobuf.Writer()
        writer.string(Field.url, url, always: true)
        writer.string(Field.name, name, always: true)
        writer.string(Field.kind, kind, always: true)
        return writer.data
    }

    /// The kinds an older Flutter build wrote in `mediaSourceRepos` (field 4); they are manga repos.
    public static let legacyMediaKinds: Set<String> = [Kind.paperback, Kind.mana, Kind.suwatte, Kind.seanime]

    /// An older backup's layout read as today's (`contracts/fixtures/backup/repo_layout_cases.json`, `lift`): field 4
    /// rows of `legacyMediaKinds` follow the field 7 rows as manga repos and are no media repos.
    public static func lift(
        mangaRepos: [BackupMangaSourceRepo],
        mediaSourceRepos: [BackupMediaSourceRepo]
    ) -> (mangaRepos: [BackupMangaSourceRepo], mediaSourceRepos: [BackupMediaSourceRepo]) {
        let shims = mediaSourceRepos.filter { legacyMediaKinds.contains($0.kind) }
        return (
            mangaRepos + shims.map { BackupMangaSourceRepo(url: $0.url, name: $0.name, kind: $0.kind) },
            mediaSourceRepos.filter { !legacyMediaKinds.contains($0.kind) }
        )
    }

    /// What a restore does with a backup's repos: `added` go to the lists of their kinds, `kept` are kept unrun.
    public struct Merged: Equatable, Sendable {
        public var added: [BackupMangaSourceRepo]
        public var kept: [BackupMangaSourceRepo]
    }

    /// The repos of `backup` for a device that has `local` (url and kind, kept rows included) and runs the kinds in
    /// `runs`, in backup order, with their URL trimmed. A repo is skipped when its URL is empty or its `key` (the
    /// normalised URL) matches one already there under any kind, or one before it: one address is one repo, the first
    /// row wins. The rest are `added` when their kind is run here, else `kept`. Nothing is removed
    /// (`contracts/fixtures/backup/manga_repos_cases.json`).
    public static func merge(
        _ backup: [BackupMangaSourceRepo],
        local: [(url: String, kind: String)],
        runs: Set<String>,
        key: (String) -> String
    ) -> Merged {
        var seen = Set(local.map { key($0.url) })
        var merged = Merged(added: [], kept: [])
        for repo in backup {
            let url = repo.url.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !url.isEmpty, seen.insert(key(url)).inserted else { continue }
            let row = BackupMangaSourceRepo(url: url, name: repo.name, kind: repo.kind)
            if runs.contains(repo.kind) { merged.added.append(row) } else { merged.kept.append(row) }
        }
        return merged
    }

    /// The repos of `backup` to add to the lists this device runs (`merge`'s `added`).
    public static func toRestore(
        _ backup: [BackupMangaSourceRepo],
        local: [(url: String, kind: String)],
        runs: Set<String>,
        key: (String) -> String
    ) -> [BackupMangaSourceRepo] {
        merge(backup, local: local, runs: runs, key: key).added
    }
}
