import Foundation
import GRDB
import Testing
@testable import MangaData

struct NovelSourceMoveTests {
    private func add(_ db: AppDatabase, source: Int64, favorite: Bool) async throws -> Int64 {
        let stored = try await db.networkToLocalNovel(NovelRecord(sourceID: source, url: "/n/a", title: "Alpha"))
        let id = try #require(stored.id)
        if favorite {
            try await db.setNovelFavorite(novelID: id, true, now: 5)
        }
        return id
    }

    private func keys(_ db: AppDatabase) async throws -> Set<String> {
        try await db.writer.read {
            try Set(String.fetchAll($0, sql: "SELECT key FROM novel_sync_changes WHERE entity != 'category'"))
        }
    }

    @Test func novelsAndStampsFollowTheSource() async throws {
        let db = try AppDatabase.inMemory()
        let id = try await add(db, source: 5, favorite: true)
        try await db.syncNovelChapters(
            [NovelChapterRecord(novelID: id, url: "/c/1", name: "C1", number: 1)],
            novelID: id
        )
        let chapter = try #require(try await db.novelChapters(novelID: id).first?.id)
        try await db.setNovelChaptersRead(chapterIDs: [chapter], true)
        // An untouched row browsed under the new id gives way.
        _ = try await add(db, source: 9, favorite: false)

        try await db.moveNovelSource(from: 5, to: 9)
        try await db.moveNovelSource(from: 5, to: 9)

        #expect(try await db.novel(sourceID: 9, url: "/n/a")?.id == id)
        #expect(try await db.novel(sourceID: 5, url: "/n/a") == nil)
        #expect(try await keys(db) == ["9\n/n/a", "9\n/n/a\n/c/1"])
        let suppress = try await db.writer.read {
            try Int.fetchOne($0, sql: "SELECT suppress FROM sync_flags WHERE id = 1")
        }
        #expect(suppress == 0)
    }

    @Test func aNovelTheUserHasUnderBothIdsStaysTwice() async throws {
        let db = try AppDatabase.inMemory()
        _ = try await add(db, source: 5, favorite: true)
        _ = try await add(db, source: 9, favorite: true)
        try await db.moveNovelSource(from: 5, to: 9)
        #expect(try await db.novel(sourceID: 5, url: "/n/a") != nil)
        #expect(try await db.novel(sourceID: 9, url: "/n/a") != nil)
    }
}
