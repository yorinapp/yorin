import Foundation
import MangaData
import Testing
@testable import Tachiyomi

struct RecentlyAddedRowTests {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC") ?? .current
        return calendar
    }

    private func entry(addedAt: Millis) -> RecentlyAddedEntry {
        RecentlyAddedEntry(
            id: "manga-1", title: "T", addedAt: addedAt, route: .manga(id: 1), cover: .manga(url: nil, referer: nil)
        )
    }

    @Test func captionsCountCalendarDays() {
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        let ms = { (days: Double) in Millis((now.timeIntervalSince1970 - days * 86400) * 1000) }
        #expect(entry(addedAt: ms(0)).caption(now: now, calendar: calendar) == "Added today")
        #expect(entry(addedAt: ms(2)).caption(now: now, calendar: calendar) == "Added 2 days ago")
    }

    @MainActor @Test func seeAllSortsTheModesLibraryByDateAddedNewestFirst() throws {
        let suite = try #require(UserDefaults(suiteName: "recently-added-\(UUID().uuidString)"))
        RecentlyAddedSeeAll.media(.anime, defaults: suite)
        #expect(suite.string(forKey: "pref_media_library_sort_anime") == "dateAdded")
        #expect(suite.bool(forKey: "pref_media_library_reversed_anime") == false)
        RecentlyAddedSeeAll.novels(defaults: suite)
        #expect(suite.string(forKey: "novel_library_sort") == "dateAdded")
    }
}
