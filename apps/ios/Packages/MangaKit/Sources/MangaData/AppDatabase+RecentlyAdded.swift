import Foundation
import GRDB
import MangaCore

// The recently added row's queries (`MangaCore.RecentlyAdded`): library titles added since a time, newest first.

public extension AppDatabase {
    /// Library media added since `since` (ms), newest first, of the given kinds (nil = all).
    func recentlyAddedMedia(
        kinds: Set<MediaKind>? = nil,
        since: Millis = 0,
        limit: Int = RecentlyAdded.limit
    ) async throws -> [MediaRecord] {
        try await writer.read { db in
            var sql = "SELECT * FROM media WHERE favorite = 1 AND date_added > 0 AND date_added >= ?"
            var arguments: StatementArguments = [since]
            if let kinds {
                let values = kinds.map(\.rawValue).sorted()
                sql += " AND kind IN (\(values.map { _ in "?" }.joined(separator: ",")))"
                arguments += StatementArguments(values)
            }
            sql += " ORDER BY date_added DESC, _id DESC LIMIT ?"
            arguments += [limit]
            return try MediaRecord.fetchAll(db, sql: sql, arguments: arguments)
        }
    }

    /// Library novels and books added since `since` (ms), newest first.
    func recentlyAddedNovels(
        kinds: Set<NovelKind>? = nil,
        since: Millis = 0,
        limit: Int = RecentlyAdded.limit
    ) async throws -> [NovelRecord] {
        try await writer.read { db in
            var sql = "SELECT * FROM novel WHERE favorite = 1 AND date_added > 0 AND date_added >= ?"
            var arguments: StatementArguments = [since]
            if let kinds {
                let values = kinds.map(\.rawValue).sorted()
                sql += " AND kind IN (\(values.map { _ in "?" }.joined(separator: ",")))"
                arguments += StatementArguments(values)
            }
            sql += " ORDER BY date_added DESC, _id DESC LIMIT ?"
            arguments += [limit]
            return try NovelRecord.fetchAll(db, sql: sql, arguments: arguments)
        }
    }
}
