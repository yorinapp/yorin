import Foundation
import GRDB
import MangaCore
import Testing
@testable import MangaData

/// Pinned titles and media category sections (`contracts/fixtures/library/README.md`): the golden backup
/// `library_pins_small.tachibk` (rewrite with `WRITE_MEDIA_FIXTURES=1`), the database columns and triggers, backup
/// restore and cloud sync, with the `syncPinnedAt`, `syncSection` and `rowFields` cases.
struct LibraryPinsBackupTests {
    static let mangaPin: Int64 = 1_700_000_300_000
    static let animePin: Int64 = 1_700_000_400_000
    static let novelPin: Int64 = 1_700_000_500_000

    static func fixture() -> Backup {
        var backup = MangaGolden.backup()
        backup.manga[0].pinnedAt = mangaPin
        var second = BackupManga(source: 42, url: "/m/2")
        second.title = "Second Manga"
        second.dateAdded = 1_700_000_000_000
        second.categories = [0]
        backup.manga.append(second)

        var anime = BackupAnime(source: 7, url: "/a/1")
        anime.title = "Pinned Anime"
        anime.dateAdded = 1_700_000_000_000
        anime.categories = [0, 2]
        anime.pinnedAt = animePin
        var movie = BackupAnime(source: 7, url: "/v/1")
        movie.title = "Plain Movie"
        movie.kind = MediaKind.movie.rawValue
        movie.dateAdded = 1_700_000_000_000
        movie.categories = [1]
        backup.anime = [anime, movie]
        backup.animeCategories = [
            BackupCategory(name: "Seasonal", order: 0, id: 1, section: "anime"),
            BackupCategory(name: "Films", order: 1, id: 2, section: "movies"),
            BackupCategory(name: "Favourites", order: 2, id: 3),
        ]
        backup.animeSources = [BackupAnimeSource(name: "Synthetic Media", sourceID: 7)]

        var novel = BackupNovel(source: 9, url: "/n/1")
        novel.title = "Pinned Novel"
        novel.dateAdded = 1_700_000_000_000
        novel.favorite = true
        novel.categories = [0]
        novel.pinnedAt = novelPin
        backup.novels = [novel]
        backup.novelCategories = [BackupCategory(name: "Reading now", order: 0, id: 1)]
        backup.novelSources = [BackupSource(name: "Synthetic Novels", sourceID: 9)]
        return backup
    }

    @Test func goldenFixtureMatchesTheModel() throws {
        let directory = MediaFixtureExportTests.directory
        let url = directory.appendingPathComponent("library_pins_small.tachibk")
        let backup = Self.fixture()
        if MediaFixtureExportTests.write {
            try backup.encoded().write(to: url)
        }
        let raw = try Gzip.decompress(Data(contentsOf: url))
        #expect(raw == backup.protobuf(), "library_pins_small is stale; rerun with WRITE_MEDIA_FIXTURES=1")
        let decoded = try Backup(protobuf: raw)
        #expect(decoded == backup)

        let mihon = try StockMihonShape(raw)
        let summary: [String: Any] = try [
            "library_pins_small": [
                "protobufSha256": MediaFixtureExportTests.sha256(raw),
                "mangaOnlySha256": MediaFixtureExportTests.sha256(mihon.reencoded()),
                "topLevelFields": MediaFixtureExportTests.topLevelFields(raw),
                "manga": decoded.manga.map { ["title": $0.title, "url": $0.url, "pinnedAt": $0.pinnedAt] },
                "media": decoded.anime.map {
                    ["title": $0.title, "url": $0.url, "kind": $0.kind, "pinnedAt": $0.pinnedAt]
                },
                "mediaCategories": decoded.animeCategories.map {
                    ["name": $0.name, "order": $0.order, "section": $0.section ?? NSNull()] as [String: Any]
                },
                "mangaCategories": decoded.categories.map {
                    ["name": $0.name, "section": $0.section ?? NSNull()] as [String: Any]
                },
                "novels": decoded.novels.map { ["title": $0.title, "url": $0.url, "pinnedAt": $0.pinnedAt] },
                "novelCategories": decoded.novelCategories.map {
                    ["name": $0.name, "section": $0.section ?? NSNull()] as [String: Any]
                },
            ],
        ]
        let json = try JSONSerialization.data(withJSONObject: summary, options: [.prettyPrinted, .sortedKeys])
        let summaryURL = directory.appendingPathComponent("library_pins_expected.json")
        if MediaFixtureExportTests.write {
            try json.write(to: summaryURL)
        }
        let committed = try JSONSerialization.jsonObject(with: Data(contentsOf: summaryURL)) as? NSDictionary
        #expect(try committed == (JSONSerialization.jsonObject(with: json) as? NSDictionary))
    }

    /// The new fields' exact bytes, which every app writes the same way.
    @Test func fieldBytes() {
        var manga = BackupManga(source: 1, url: "u")
        manga.pinnedAt = 1
        // Tag 7700 varint = 61600 = A0 E1 03.
        #expect(Array(manga.protobuf().suffix(4)) == [0xA0, 0xE1, 0x03, 0x01])
        manga.pinnedAt = 0
        #expect(!manga.protobuf().contains(0xE1))

        var anime = BackupAnime(source: 1, url: "u")
        anime.pinnedAt = 1
        // Tag 7704 varint = 61632 = C0 E1 03.
        #expect(Array(anime.protobuf().suffix(4)) == [0xC0, 0xE1, 0x03, 0x01])

        var novel = BackupNovel(source: 1, url: "u")
        novel.pinnedAt = 1
        #expect(Array(novel.protobuf().suffix(4)) == [0xA0, 0xE1, 0x03, 0x01])

        let category = BackupCategory(name: "c", order: 0, section: "anime")
        // Tag 7700 length-delimited = 61602 = A2 E1 03, then "anime".
        #expect(Array(category.protobuf(includeID: true, includeSection: true).suffix(9))
            == [0xA2, 0xE1, 0x03, 0x05] + Array("anime".utf8))
        // Manga and novel categories never carry it; unknown sections aren't written.
        #expect(category.protobuf(includeID: true) == BackupCategory(name: "c", order: 0).protobuf(includeID: true))
        let odd = BackupCategory(name: "c", order: 0, section: "books")
        #expect(odd.protobuf(includeID: true, includeSection: true) == odd.protobuf(includeID: true))
    }

    /// An unpinned library keeps the bytes stock Mihon reads.
    @Test func unpinnedMangaKeepsItsBytes() {
        #expect(MangaGolden.backup().protobuf().starts(with: MangaGolden.preChangeBytes.prefix(10)))
        var pinned = MangaGolden.backup()
        pinned.manga[0].pinnedAt = 0
        #expect(pinned.protobuf() == MangaGolden.backup().protobuf())
    }

    @Test func restoreAndBackUpAgain() async throws {
        let database = try AppDatabase.inMemory()
        try await database.restore(Self.fixture())
        let mangaPins = try await database.libraryPins(.manga)
        #expect(Array(mangaPins.values) == [Self.mangaPin])
        #expect(try await Array(database.libraryPins(.media).values) == [Self.animePin])
        #expect(try await Array(database.libraryPins(.novel).values) == [Self.novelPin])
        let categories = try await database.mediaCategories()
        #expect(categories.map(\.section) == ["anime", "movies", nil])
        #expect(try await database.mediaCategories(in: .anime).map(\.name) == ["Seasonal", "Favourites"])
        #expect(try await database.mediaCategories(in: .movies).map(\.name) == ["Films", "Favourites"])

        let again = try await database.createBackup()
        #expect(again.manga.map(\.pinnedAt).sorted() == [0, Self.mangaPin])
        #expect(again.anime.map(\.pinnedAt).sorted() == [0, Self.animePin])
        #expect(again.novels.map(\.pinnedAt) == [Self.novelPin])
        #expect(again.animeCategories.map(\.section) == ["anime", "movies", nil])
        #expect(again.categories.allSatisfy { $0.section == nil })
        let raw = again.protobuf()
        #expect(try Backup(protobuf: raw).animeCategories.map(\.section) == ["anime", "movies", nil])
    }

    /// Restore merges: the later pin wins, a local section stays, a shared one takes the backup's.
    @Test func restoreMerges() async throws {
        let database = try AppDatabase.inMemory()
        try await database.restore(Self.fixture())
        let mangaID = try #require(try await database.libraryPins(.manga).keys.first)
        try await database.setPinned(.manga, ids: [mangaID], pinned: true, at: Self.mangaPin + 10)
        let films = try #require(try await database.mediaCategories().first { $0.name == "Films" }?.id)
        try await database.setMediaCategorySection(id: films, .anime)
        let shared = try #require(try await database.mediaCategories().first { $0.name == "Favourites" }?.id)

        var backup = Self.fixture()
        backup.animeCategories[2].section = "movies"
        try await database.restore(backup)
        #expect(try await database.libraryPins(.manga)[mangaID] == Self.mangaPin + 10)
        let after = try await database.mediaCategories()
        #expect(after.first { $0.id == films }?.section == "anime")
        #expect(after.first { $0.id == shared }?.section == "movies")
    }

    @Test func pinsFollowTheLibrary() async throws {
        let database = try AppDatabase.inMemory()
        try await database.restore(Self.fixture())
        let ids = try await database.writer.read { db in
            try Int64.fetchAll(db, sql: "SELECT _id FROM mangas ORDER BY _id")
        }
        try await database.setPinned(.manga, ids: ids, pinned: true, at: 5)
        #expect(try await database.libraryPins(.manga).count == 2)
        try await database.setPinned(.manga, ids: [ids[1]], pinned: false)
        #expect(try await database.libraryPins(.manga) == [ids[0]: 5])
        // Leaving the library clears the pin, whichever path writes it.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE mangas SET favorite = 0 WHERE _id = ?", arguments: [ids[0]])
        }
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE mangas SET favorite = 1 WHERE _id = ?", arguments: [ids[0]])
        }
        #expect(try await database.libraryPins(.manga).isEmpty)
        // Titles out of the library are never pinned.
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE mangas SET favorite = 0 WHERE _id = ?", arguments: [ids[1]])
        }
        try await database.setPinned(.manga, ids: [ids[1]], pinned: true)
        let stored = try await database.writer.read { db in
            try Int64.fetchOne(db, sql: "SELECT pinned_at FROM mangas WHERE _id = ?", arguments: [ids[1]])
        }
        #expect(stored == 0)
        for kind in LibraryPinKind.allCases where kind != .manga {
            let first = try await database.writer.read { db in
                try Int64.fetchOne(db, sql: "SELECT _id FROM \(kind.table) WHERE pinned_at > 0")
            }
            let id = try #require(first)
            try await database.writer.write { db in
                try db.execute(sql: "UPDATE \(kind.table) SET favorite = 0 WHERE _id = ?", arguments: [id])
            }
            #expect(try await database.libraryPins(kind)[id] == nil)
        }
    }

    // MARK: Cloud sync

    struct SyncPinCase: Decodable {
        var name: String; var local: Int64?; var favorite: Bool; var data: [String: CloudJSON]; var expect: Int64
    }

    struct SyncSectionCase: Decodable {
        var name: String; var local: String?; var data: [String: CloudJSON]; var expect: String?
    }

    struct RowFieldCase: Decodable {
        var name: String; var pinnedAt: Int64?; var favorite: Bool?; var section: String?
        var expect: [String: CloudJSON]
    }

    struct Cases: Decodable {
        var syncPinnedAt: [SyncPinCase]; var syncSection: [SyncSectionCase]; var rowFields: [RowFieldCase]
    }

    static func cases() throws -> Cases {
        let url = MediaFixtureExportTests.directory.deletingLastPathComponent()
            .appendingPathComponent("library/cases.json")
        return try JSONDecoder().decode(Cases.self, from: Data(contentsOf: url))
    }

    @Test func syncCases() throws {
        let cases = try Self.cases()
        for item in cases.syncPinnedAt {
            #expect(
                CloudLibraryFields.pinnedAt(item.data, local: item.local, favorite: item.favorite) == item.expect,
                "\(item.name)"
            )
        }
        for item in cases.syncSection {
            #expect(CloudLibraryFields.section(item.data, local: item.local)?.rawValue == item.expect, "\(item.name)")
        }
        for item in cases.rowFields {
            if let pinnedAt = item.pinnedAt {
                let value = CloudLibraryFields.pinnedAtValue(pinnedAt, favorite: item.favorite ?? true)
                #expect([CloudLibraryFields.pinnedAt: value] == item.expect, "\(item.name)")
            } else {
                #expect(
                    [CloudLibraryFields.section: CloudLibraryFields.sectionValue(item.section)] == item.expect,
                    "\(item.name)"
                )
            }
        }
    }

    @Test func cloudRowsCarryPinsAndSections() async throws {
        let database = try AppDatabase.inMemory()
        try await database.restore(Self.fixture())
        let rows = try await database.cloudChangedRows(since: nil, offset: 0)
        func library(_ key: String) -> CloudRow? {
            rows.first { $0.table == .library && $0.itemKey == key }
        }
        #expect(library("manga:42:/m/1")?.data["pinned_at"] == .number(Double(Self.mangaPin)))
        #expect(library("manga:42:/m/2")?.data["pinned_at"] == .number(0))
        #expect(library("media:7:/a/1")?.data["pinned_at"] == .number(Double(Self.animePin)))
        #expect(library("novel:9:/n/1")?.data["pinned_at"] == .number(Double(Self.novelPin)))
        func category(_ key: String) -> CloudRow? {
            rows.first { $0.table == .categories && $0.categoryKey == key }
        }
        #expect(category("anime:seasonal")?.data["section"] == .string("anime"))
        #expect(category("anime:films")?.data["section"] == .string("movies"))
        #expect(category("anime:favourites")?.data["section"] == .string(""))
        #expect(category("manga:reading")?.data["section"] == nil)
        #expect(category("novel:reading now")?.data["section"] == nil)

        // A pin is a change of the row: it is newer than the last sync afterwards.
        let since = rows.map(\.updatedAt).max() ?? 0
        try await database.writer.write { db in
            try db.execute(sql: "UPDATE sync_flags SET clock = ? WHERE id = 1", arguments: [since + 1000])
        }
        let movieID = try await database.writer.read { db in
            try Int64.fetchOne(db, sql: "SELECT _id FROM media WHERE url = '/v/1'")
        }
        try await database.setPinned(.media, ids: [#require(movieID)], pinned: true, at: since + 1000)
        let films = try #require(try await database.mediaCategories().first { $0.name == "Films" }?.id)
        try await database.setMediaCategorySection(id: films, nil)
        let changed = try await database.cloudChangedRows(since: since, offset: 0)
        #expect(changed
            .contains { $0.itemKey == "media:7:/v/1" && $0.data["pinned_at"] == .number(Double(since + 1000)) })
        #expect(changed.contains { $0.categoryKey == "anime:films" && $0.data["section"] == .string("") })
    }

    @Test func cloudApplyTakesPinsAndSections() async throws {
        let database = try AppDatabase.inMemory()
        try await database.restore(Self.fixture())
        let time: Millis = 1_900_000_000_000
        try await database.cloudApply([
            CloudRow(
                table: .categories,
                categoryKey: "anime:seasonal",
                data: [
                    "name": .string("Seasonal"),
                    "order": .number(0),
                    "kind": .string("anime"),
                    "section": .string("movies"),
                ],
                updatedAt: time
            ),
            // An older build's row: no section, so the local one stays.
            CloudRow(
                table: .categories,
                categoryKey: "anime:films",
                data: ["name": .string("Films"), "order": .number(1), "kind": .string("anime")],
                updatedAt: time
            ),
            CloudRow(
                table: .categories,
                categoryKey: "anime:new one",
                data: [
                    "name": .string("New one"),
                    "order": .number(5),
                    "kind": .string("anime"),
                    "section": .string("anime"),
                ],
                updatedAt: time
            ),
            CloudRow(
                table: .library,
                itemKey: "manga:42:/m/2",
                kind: "manga",
                data: ["title": .string("Second Manga"), "favorite": .bool(true), "pinned_at": .number(123)],
                updatedAt: time
            ),
            CloudRow(
                table: .library,
                itemKey: "manga:42:/m/1",
                kind: "manga",
                data: ["title": .string("Synthetic Manga"), "favorite": .bool(true)],
                updatedAt: time
            ),
            CloudRow(
                table: .library,
                itemKey: "media:7:/a/1",
                kind: "anime",
                data: ["title": .string("Pinned Anime"), "favorite": .bool(true), "pinned_at": .number(0)],
                updatedAt: time
            ),
            CloudRow(
                table: .library,
                itemKey: "novel:9:/n/2",
                kind: "novel",
                data: ["title": .string("New Novel"), "favorite": .bool(true), "pinned_at": .number(77)],
                updatedAt: time
            ),
        ], offset: 0)
        let manga = try await database.libraryPins(.manga)
        #expect(manga.values.sorted() == [123, Self.mangaPin])
        #expect(try await database.libraryPins(.media).isEmpty)
        #expect(try await database.libraryPins(.novel).values.sorted() == [77, Self.novelPin])
        let categories = try await database.mediaCategories()
        #expect(categories.first { $0.name == "Seasonal" }?.section == "movies")
        #expect(categories.first { $0.name == "Films" }?.section == "movies")
        #expect(categories.first { $0.name == "New one" }?.section == "anime")
        // Applied rows aren't pushed straight back.
        let pushed = try await database.cloudChangedRows(since: time, offset: 0)
        #expect(!pushed.contains { $0.itemKey == "manga:42:/m/2" })
    }

    @Test func migrationAddsTheColumns() async throws {
        let database = try AppDatabase.inMemory()
        try await database.writer.read { db in
            for table in ["mangas", "media", "novel"] {
                let columns = try db.columns(in: table).map(\.name)
                #expect(columns.contains("pinned_at"), "\(table)")
            }
            #expect(try db.columns(in: "media_category").map(\.name).contains("section"))
        }
    }
}
