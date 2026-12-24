import Foundation
import GRDB
import MangaCore
import Testing
@testable import MangaData

/// The library queries carry each title's pin time, so the screens can run `LibraryPins.pinnedFirst`.
struct LibraryPinRowsTests {
    @Test func libraryRowsCarryPinnedAt() async throws {
        let database = try AppDatabase.inMemory()
        var ids: [Int64] = []
        for title in ["Alpha", "Beta", "Gamma"] {
            let manga = try await database.networkToLocalManga(SManga(url: "/m/\(title)", title: title), source: 2)
            let id = try #require(manga.id)
            try await database.setFavorite(mangaID: id, true)
            ids.append(id)
        }
        try await database.setPinned(.manga, ids: [ids[2]], pinned: true, at: 100)
        try await database.setPinned(.manga, ids: [ids[0]], pinned: true, at: 200)

        let library = try await database.library()
        #expect(library.map(\.pinnedAt) == [200, 0, 100])
        let ordered = LibraryPins.pinnedFirst(library, pinnedAt: \.pinnedAt)
        #expect(ordered.map(\.manga.title) == ["Alpha", "Gamma", "Beta"])

        try await database.setPinned(.manga, ids: [ids[0]], pinned: false)
        #expect(try await database.library().map(\.pinnedAt) == [0, 0, 100])
    }

    @Test func mediaAndNovelRowsCarryPinnedAt() async throws {
        let database = try AppDatabase.inMemory()
        let media = try await database.networkToLocalMedia(
            MediaRecord(kind: .anime, sourceID: 1, url: "/a", title: "Anime")
        )
        let mediaID = try #require(media.id)
        try await database.setMediaFavorite(mediaID: mediaID, true)
        try await database.setPinned(.media, ids: [mediaID], pinned: true, at: 50)
        #expect(try await database.mediaLibrary().map(\.pinnedAt) == [50])
        // Leaving the library clears it.
        try await database.setMediaFavorite(mediaID: mediaID, false)
        try await database.setMediaFavorite(mediaID: mediaID, true)
        #expect(try await database.mediaLibrary().map(\.pinnedAt) == [0])
    }
}
