import Foundation
import MangaCore
import MangaData
import Testing
@testable import Tachiyomi

/// Anime and Movies & TV: one category list, each category in a library or in both.
@MainActor
struct MediaCategorySectionsTests {
    private func category(_ id: Int64, _ name: String, _ section: String?) -> MediaCategoryRecord {
        var record = MediaCategoryRecord(name: name, order: Int(id), section: section)
        record.id = id
        return record
    }

    private var list: [MediaCategoryRecord] {
        [
            category(1, "Watching", nil),
            category(2, "Seasonal", "anime"),
            category(3, "Films", "movies"),
            category(4, "Favourites", "bogus"),
        ]
    }

    @Test func eachLibraryShowsItsOwnAndTheSharedOnes() {
        #expect(MediaCategorySections.shown(list, in: .anime).map(\.name) == ["Watching", "Seasonal", "Favourites"])
        #expect(MediaCategorySections.shown(list, in: .movies).map(\.name) == ["Watching", "Films", "Favourites"])
        #expect(MediaCategorySections.shown(list, in: nil).count == 4)
    }

    @Test func modesAndKindsPickTheirSection() {
        #expect(MediaMode.anime.categorySection == .anime)
        #expect(MediaMode.moviesTV.categorySection == .movies)
        #expect(MediaMode.manga.categorySection == nil)
        #expect(MediaMode.categorySection(for: .anime) == .anime)
        #expect(MediaMode.categorySection(for: .movie) == .movies)
        #expect(MediaMode.categorySection(for: .tv) == .movies)
    }

    @Test func labels() {
        #expect(MediaCategorySections.label("anime") == "Anime")
        #expect(MediaCategorySections.label("movies") == "Movies & TV")
        #expect(MediaCategorySections.label(nil) == "Both")
        #expect(MediaCategorySections.label("") == "Both")
    }

    @Test func reorderingTheShownKeepsTheOthersInPlace() {
        // Shown: 1, 2, 4 (3 belongs to the other library); 4 moves to the front.
        let merged = MediaCategorySections.mergedOrder(all: [1, 2, 3, 4], shown: [1, 2, 4], reorderedShown: [4, 1, 2])
        #expect(merged == [4, 1, 3, 2])
    }

    @Test func tabsOnlyForTheLibrarysCategories() {
        let items = [
            MediaLibraryItem(id: 1, title: "A", categoryIDs: [2]),
            MediaLibraryItem(id: 2, title: "B", categoryIDs: [3]),
        ]
        let anime = MediaCategorySections.shown(list, in: .anime)
        let tabs = MediaLibraryGrouping.tabs(categories: anime, items: items)
        #expect(tabs.map(\.name) == ["Watching", "Seasonal", "Favourites"])
        #expect(tabs.first { $0.name == "Seasonal" }?.items.map(\.id) == [1])
    }

    @Test func creatingAndMovingCategoriesRoundTrips() async throws {
        let database = try AppDatabase.inMemory()
        let made = try await database.createMediaCategory(named: "Seasonal", section: .anime)
        let id = try #require(made.id)
        #expect(try await database.mediaCategories(in: .movies).isEmpty)
        try await database.setMediaCategorySection(id: id, nil)
        #expect(try await database.mediaCategories(in: .movies).map(\.name) == ["Seasonal"])
        try await database.setMediaCategorySection(id: id, .movies)
        #expect(try await database.mediaCategories(in: .anime).isEmpty)
    }
}
