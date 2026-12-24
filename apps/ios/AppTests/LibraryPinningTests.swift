import Foundation
import GRDB
import MangaData
import Testing
@testable import Tachiyomi

/// Pin to top in the three libraries (`contracts/fixtures/library/README.md`).
struct LibraryPinningTests {
    private func manga(_ id: Int64, pinned: Int64 = 0) throws -> LibraryManga {
        let row: Row = [
            "_id": id, "source": 2, "url": "/m/\(id)", "title": "Manga \(id)", "status": 1,
            "favorite": true, "initialized": true, "viewer": 0, "hideTitle": false, "chapter_flags": 0,
            "date_added": 0, "last_update": 0, "update_strategy": 0, "memo": "{}", "genre": nil,
            "unread": 0, "read_count": 0, "bookmarks": 0, "total": 0,
            "last_read": 0, "latest_fetch": 0, "category_ids": "", "pinned_at": pinned,
        ]
        return try LibraryManga(row: row)
    }

    @Test func groupsPutPinnedFirstMostRecentFirst() throws {
        let items = try [manga(1), manga(2, pinned: 100), manga(3), manga(4, pinned: 300), manga(5, pinned: 100)]
        let group = LibraryLogic.Group(category: LibraryLogic.defaultCategory, items: items)
        let other = try LibraryLogic.Group(category: LibraryLogic.defaultCategory, items: [manga(9)])
        let result = LibraryLogic.pinnedFirst([group, other])
        // Newest pin first, equal pin times in the active order, then the rest unchanged.
        #expect(result[0].items.map(\.id) == [4, 2, 5, 1, 3])
        #expect(result[1].items.map(\.id) == [9])
    }

    @Test func noPinsKeepTheOrder() throws {
        let items = try [manga(3), manga(1), manga(2)]
        let group = LibraryLogic.Group(category: LibraryLogic.defaultCategory, items: items)
        #expect(LibraryLogic.pinnedFirst([group])[0].items.map(\.id) == [3, 1, 2])
    }

    @Test func mediaCardsAndPinIDs() {
        var single = MediaLibraryItem(id: 7, title: "A", pinnedAt: 50)
        #expect(single.pinIDs == [7])
        single.groupedIDs = [7, 8]
        #expect(single.pinIDs == [7, 8])
    }

    @Test func franchiseCardIsPinnedWhenAMemberIs() {
        let items = [
            MediaLibraryItem(id: 1, title: "S1", seen: 1, total: 1, lastSeen: 10, pinnedAt: 0),
            MediaLibraryItem(id: 2, title: "S2", seen: 1, total: 2, lastSeen: 20, pinnedAt: 99),
        ]
        let memberships: [Int64: AnimeSeasonGrouping.Membership] = [
            1: .init(franchise: 10, label: "S1"), 2: .init(franchise: 10, label: "S2"),
        ]
        let grouped = AnimeSeasonGrouping.group(items, memberships: memberships)
        #expect(grouped.count == 1)
        #expect(grouped[0].pinnedAt == 99)
    }

    @Test func pinActionWording() {
        #expect(PinAction.allPinned([5, 6]))
        #expect(!PinAction.allPinned([5, 0]))
        #expect(!PinAction.allPinned([]))
        #expect(PinAction.systemImage(allPinned: true) == "pin.slash")
        #expect(PinAction.systemImage(allPinned: false) == "pin")
    }
}
