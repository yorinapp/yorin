import Foundation
import GRDB
import MangaCore

// Pinned library titles and media category sections (`contracts/fixtures/library/README.md`): the columns
// `mangas.pinned_at`, `media.pinned_at`, `novel.pinned_at` (ms, 0 = not pinned) and `media_category.section`
// (`anime`, `movies`, NULL = shared), added by `v113-library-pins`. The sort and filter rules are in MangaCore
// (`LibraryPins.pinnedFirst`, `MediaCategorySection.categories(_:in:section:)`).

/// Which library table a pin belongs to.
public enum LibraryPinKind: String, CaseIterable, Sendable {
    case manga, media, novel

    var table: String {
        switch self {
        case .manga: "mangas"
        case .media: "media"
        case .novel: "novel"
        }
    }
}

enum LibraryPinSchema {
    static func register(in migrator: inout DatabaseMigrator) {
        migrator.registerMigration("v113-library-pins") { db in
            for statement in statements {
                try db.execute(sql: statement)
            }
        }
    }

    static var statements: [String] {
        var result = [
            "ALTER TABLE mangas ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE media ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE novel ADD COLUMN pinned_at INTEGER NOT NULL DEFAULT 0",
            "ALTER TABLE media_category ADD COLUMN section TEXT",
            // Change stamps, so a pin or a section is a change of the synced row (cloud sync reads them).
            SyncSchema.onUpdate(
                "mangas",
                ["pinned_at"],
                entity: "manga",
                key: SyncSchema.mangaKey("NEW"),
                field: pinnedField
            ),
            MediaSyncSchema.onUpdate(
                "media",
                ["pinned_at"],
                entity: "media",
                key: MediaSyncSchema.mediaKey("NEW"),
                field: pinnedField
            ),
            NovelSyncSchema.onUpdate(
                "novel",
                ["pinned_at"],
                entity: "novel",
                key: NovelSyncSchema.novelKey("NEW"),
                field: pinnedField
            ),
            MediaSyncSchema.onUpdate(
                "media_category",
                ["section"],
                entity: "category",
                key: "NEW.sync_uuid",
                field: sectionField
            ),
        ]
        // Leaving the library clears the pin, on every write path (screens, restores, sync).
        for (table, key) in [("mangas", "_id"), ("media", "_id"), ("novel", "_id")] {
            result.append("""
            CREATE TRIGGER library_unpin_\(table) AFTER UPDATE OF favorite ON \(table) FOR EACH ROW
            WHEN NEW.favorite = 0 AND NEW.pinned_at <> 0 BEGIN
                UPDATE \(table) SET pinned_at = 0 WHERE \(key) = NEW.\(key);
            END
            """)
        }
        return result
    }

    /// The change-tracking field of a title's pin (`sync_changes`, `media_sync_changes`, `novel_sync_changes`).
    static let pinnedField = "pinned"
    /// The change-tracking field of a media category's section (`media_sync_changes`).
    static let sectionField = "section"
}

/// Pin reads and writes inside a transaction, shared by the screens' API, backups and sync.
enum LibraryPinStore {
    static func pinnedAt(_ kind: LibraryPinKind, id: Int64, db: Database) throws -> Int64 {
        try LibraryPins.pinnedAt(
            Int64.fetchOne(db, sql: "SELECT pinned_at FROM \(kind.table) WHERE _id = ?", arguments: [id]) ?? 0
        )
    }

    static func set(_ kind: LibraryPinKind, id: Int64, pinnedAt: Int64, db: Database) throws {
        try db.execute(
            sql: "UPDATE \(kind.table) SET pinned_at = ? WHERE _id = ? AND pinned_at IS NOT ?",
            arguments: [LibraryPins.pinnedAt(pinnedAt), id, LibraryPins.pinnedAt(pinnedAt)]
        )
    }

    /// A restore's pin for a favorite: the later of the device's and the backup's.
    static func restore(_ kind: LibraryPinKind, id: Int64, isNew: Bool, backup: Int64, db: Database) throws {
        let local = try pinnedAt(kind, id: id, db: db)
        let pin = LibraryPins.restored(local: isNew ? nil : local, backup: backup)
        if pin != local {
            try set(kind, id: id, pinnedAt: pin, db: db)
        }
    }

    static func section(categoryID: Int64, db: Database) throws -> MediaCategorySection? {
        try MediaCategorySection(raw: String.fetchOne(
            db,
            sql: "SELECT section FROM media_category WHERE _id = ?",
            arguments: [categoryID]
        ))
    }

    static func setSection(categoryID: Int64, _ section: MediaCategorySection?, db: Database) throws {
        try db.execute(
            sql: "UPDATE media_category SET section = ? WHERE _id = ? AND section IS NOT ?",
            arguments: [section?.rawValue, categoryID, section?.rawValue]
        )
    }
}

public extension AppDatabase {
    /// Pin times of the pinned library titles of one kind, by row id (unpinned titles are absent). Pass them to
    /// `LibraryPins.pinnedFirst` after the active sort.
    func libraryPins(_ kind: LibraryPinKind) async throws -> [Int64: Int64] {
        try await writer.read { db in
            let rows = try Row.fetchAll(
                db,
                sql: "SELECT _id, pinned_at FROM \(kind.table) WHERE favorite = 1 AND pinned_at > 0"
            )
            return Dictionary(rows.map { ($0["_id"] as Int64, $0["pinned_at"] as Int64) }, uniquingKeysWith: max)
        }
    }

    /// Pins (at `at`, default now; pass the sync clock when signed in) or unpins library titles. Titles not in the
    /// library are never pinned.
    func setPinned(_ kind: LibraryPinKind, ids: [Int64], pinned: Bool, at: Int64 = .now) async throws {
        try await writer.write { db in
            for id in ids {
                let favorite = try Bool.fetchOne(
                    db,
                    sql: "SELECT favorite FROM \(kind.table) WHERE _id = ?",
                    arguments: [id]
                ) ?? false
                try LibraryPinStore.set(kind, id: id, pinnedAt: pinned && favorite ? max(1, at) : 0, db: db)
            }
        }
    }

    /// Media categories one library shows (its own and the shared ones), in order.
    func mediaCategories(in section: MediaCategorySection) async throws -> [MediaCategoryRecord] {
        try await MediaCategorySection.categories(mediaCategories(), in: section, section: \.section)
    }

    /// A new media category at the end, in one library (`section`) or shared (nil).
    func createMediaCategory(named name: String, section: MediaCategorySection?) async throws -> MediaCategoryRecord {
        try await writer.write { db in
            let last = try Int.fetchOne(db, sql: "SELECT MAX(sort) FROM media_category") ?? -1
            var category = MediaCategoryRecord(name: name, order: last + 1, section: section?.rawValue)
            try category.insert(db)
            return category
        }
    }

    /// Moves a media category to one library, or makes it shared by both (nil).
    func setMediaCategorySection(id: Int64, _ section: MediaCategorySection?) async throws {
        try await writer.write { db in
            try LibraryPinStore.setSection(categoryID: id, section, db: db)
        }
    }
}
