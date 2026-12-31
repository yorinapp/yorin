import Foundation
import GRDB
import MangaCore

// MARK: - A source that changed its id

public extension AppDatabase {
    /// Moves the novels saved under source `from` to `to`, with their sync stamps. Where both ids have the same novel,
    /// the one with nothing of the user's is deleted; if both have, the old one stays. Does nothing when no novel is
    /// saved under `from`.
    func moveNovelSource(from: Int64, to: Int64) async throws {
        let saved = try await writer.read {
            try NovelRecord.filter(NovelRecord.CodingKeys.sourceID == from).fetchCount($0)
        }
        guard saved > 0, from != to else { return }
        try await writer.write { db in
            // Not the user's changes: nothing is stamped for sync, the existing stamps move with their novels.
            let suppress = try Int.fetchOne(db, sql: "SELECT suppress FROM sync_flags WHERE id = 1") ?? 0
            try db.execute(sql: "UPDATE sync_flags SET suppress = 1 WHERE id = 1")
            for var novel in try NovelRecord.filter(NovelRecord.CodingKeys.sourceID == from).fetchAll(db) {
                guard let id = novel.id else { continue }
                if let otherID = try Self.novel(sourceID: to, url: novel.url, db: db)?.id {
                    if try !Self.hasUserData(novelID: otherID, db: db) {
                        try NovelRecord.deleteOne(db, key: otherID)
                    } else {
                        if try !Self.hasUserData(novelID: id, db: db) {
                            try NovelRecord.deleteOne(db, key: id)
                        }
                        continue
                    }
                }
                novel.sourceID = to
                try novel.update(db)
                let oldKey = "\(from)\n\(novel.url)"
                let newKey = "\(to)\n\(novel.url)"
                for (table, filter) in [
                    ("novel_sync_changes", "entity != 'category' AND "),
                    ("novel_sync_position_devices", ""),
                ] {
                    try db.execute(
                        sql: """
                        UPDATE OR REPLACE \(table) SET key = :new || substr(key, length(:old) + 1)
                        WHERE \(filter)(key = :old OR substr(key, 1, length(:old) + 1) = :old || char(10))
                        """,
                        arguments: ["new": newKey, "old": oldKey]
                    )
                }
            }
            try db.execute(sql: "UPDATE sync_flags SET suppress = ? WHERE id = 1", arguments: [suppress])
        }
    }

    /// Whether deleting the novel would lose something of the user's.
    private static func hasUserData(novelID: Int64, db: Database) throws -> Bool {
        try Bool.fetchOne(
            db,
            sql: """
            SELECT n.favorite = 1 OR n.file_path IS NOT NULL OR EXISTS(
                SELECT 1 FROM novel_chapter c WHERE c.novel_id = n._id AND (
                    c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0 OR c.downloaded = 1
                    OR EXISTS(SELECT 1 FROM novel_history h WHERE h.chapter_id = c._id)))
            FROM novel n WHERE n._id = ?
            """,
            arguments: [novelID]
        ) ?? false
    }
}
