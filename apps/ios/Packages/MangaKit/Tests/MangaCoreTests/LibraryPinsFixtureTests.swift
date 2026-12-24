import Foundation
import Testing
@testable import MangaCore

/// `contracts/fixtures/library/cases.json`: the pinned-first sort, media category sections and the restore rules.
struct LibraryPinsFixtureTests {
    struct Item: Decodable { var id: String; var pinnedAt: Int64 }
    struct SortCase: Decodable { var name: String; var items: [Item]; var expect: [String] }
    struct Category: Decodable { var name: String; var section: String? }
    struct InExpect: Decodable { var anime: [String]; var movies: [String] }
    struct InCase: Decodable { var name: String; var categories: [Category]; var expect: InExpect }
    struct PinRestore: Decodable { var name: String; var local: Int64?; var backup: Int64; var expect: Int64 }
    struct SectionRestore: Decodable {
        var name: String; var local: String?; var isNew: Bool; var backup: String?; var expect: String?
    }

    struct SectionPair: Decodable {
        var raw: String?; var expect: String?
        init(from decoder: Decoder) throws {
            var container = try decoder.unkeyedContainer()
            raw = try container.decodeNil() ? nil : container.decode(String.self)
            expect = try container.decodeNil() ? nil : container.decode(String.self)
        }
    }

    struct File: Decodable {
        var pinnedFirst: [SortCase]
        var section: [SectionPair]
        var categoriesIn: [InCase]
        var restorePinnedAt: [PinRestore]
        var restoreSection: [SectionRestore]
    }

    static func file() throws -> File {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0 ..< 7 {
            url.deleteLastPathComponent()
        }
        let data = try Data(contentsOf: url.appendingPathComponent("contracts/fixtures/library/cases.json"))
        return try JSONDecoder().decode(File.self, from: data)
    }

    @Test func pinnedFirst() throws {
        for item in try Self.file().pinnedFirst {
            #expect(LibraryPins.pinnedFirst(item.items, pinnedAt: \.pinnedAt).map(\.id) == item.expect, "\(item.name)")
        }
    }

    @Test func section() throws {
        for pair in try Self.file().section {
            #expect(MediaCategorySection(raw: pair.raw)?.rawValue == pair.expect, "\(pair.raw ?? "nil")")
        }
    }

    @Test func categoriesIn() throws {
        for item in try Self.file().categoriesIn {
            let anime = MediaCategorySection.categories(item.categories, in: .anime, section: \.section).map(\.name)
            let movies = MediaCategorySection.categories(item.categories, in: .movies, section: \.section).map(\.name)
            #expect(anime == item.expect.anime, "\(item.name)")
            #expect(movies == item.expect.movies, "\(item.name)")
        }
    }

    @Test func restore() throws {
        let file = try Self.file()
        for item in file.restorePinnedAt {
            #expect(LibraryPins.restored(local: item.local, backup: item.backup) == item.expect, "\(item.name)")
        }
        for item in file.restoreSection {
            let out = MediaCategorySection.restored(local: item.local, isNew: item.isNew, backup: item.backup)
            #expect(out?.rawValue == item.expect, "\(item.name)")
        }
    }
}
