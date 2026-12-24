import Foundation
import GRDB
import MangaCore
import Testing
@testable import MangaData

/// The recently added queries: library titles of the mode's kinds, inside the window, newest first.
struct RecentlyAddedQueryTests {
    private let day: Millis = 86_400_000
    private let now: Millis = 1_800_000_000_000

    @Test func mangaWindow() async throws {
        let database = try AppDatabase.inMemory()
        for (title, age) in [("Old", 45), ("Recent", 3), ("Newest", 0)] as [(String, Int64)] {
            let manga = try await database.networkToLocalManga(SManga(url: "/m/\(title)", title: title), source: 2)
            let id = try #require(manga.id)
            try await database.setFavorite(mangaID: id, true)
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE mangas SET date_added = ? WHERE _id = ?", arguments: [now - age * day, id])
            }
        }
        let recent = try await database.recentlyAdded(since: RecentlyAdded.since(now: now), limit: 20)
        #expect(recent.map(\.title) == ["Newest", "Recent"])
        // No window: every library title, still newest first.
        #expect(try await database.recentlyAdded().map(\.title) == ["Newest", "Recent", "Old"])
    }

    @Test func mediaOfTheModesKindsOnly() async throws {
        let database = try AppDatabase.inMemory()
        for (title, kind, age) in [
            ("Show", MediaKind.anime, 2), ("Film", .movie, 1), ("Series", .tv, 4), ("Stale", .anime, 60),
        ] as [(String, MediaKind, Int64)] {
            let media = try await database.networkToLocalMedia(
                MediaRecord(kind: kind, sourceID: 1, url: "/\(title)", title: title)
            )
            let id = try #require(media.id)
            try await database.setMediaFavorite(mediaID: id, true)
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE media SET date_added = ? WHERE _id = ?", arguments: [now - age * day, id])
            }
        }
        let since = RecentlyAdded.since(now: now)
        #expect(try await database.recentlyAddedMedia(kinds: [.anime], since: since).map(\.title) == ["Show"])
        #expect(
            try await database.recentlyAddedMedia(kinds: [.tv, .movie], since: since).map(\.title) == ["Film", "Series"]
        )
        #expect(try await database.recentlyAddedMedia(since: since).count == 3)
        #expect(try await database.recentlyAddedMedia(kinds: [.anime], since: since, limit: 0).isEmpty)
    }

    @Test func novelsRespectTheWindowAndFavorite() async throws {
        let database = try AppDatabase.inMemory()
        var fresh = NovelRecord(kind: .web, sourceID: 1, url: "/a", title: "Fresh")
        fresh.favorite = true
        fresh.dateAdded = now - day
        var old = NovelRecord(kind: .web, sourceID: 1, url: "/b", title: "Old")
        old.favorite = true
        old.dateAdded = now - 90 * day
        var notInLibrary = NovelRecord(kind: .web, sourceID: 1, url: "/c", title: "Browsed")
        notInLibrary.dateAdded = now
        for record in [fresh, old, notInLibrary] {
            _ = try await database.save(record)
        }
        let result = try await database.recentlyAddedNovels(since: RecentlyAdded.since(now: now))
        #expect(result.map(\.title) == ["Fresh"])
    }
}
