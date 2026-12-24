import Foundation
import Testing
@testable import MangaCore

struct RecentlyAddedTests {
    private let day: Int64 = 86_400_000
    private let now: Int64 = 1_800_000_000_000

    private func titles(_ agesInDays: [Int64]) -> [(id: Int, added: Int64)] {
        agesInDays.enumerated().map { ($0.offset, now - $0.element * day) }
    }

    @Test func keepsTheLast30DaysNewestFirst() {
        let items = titles([5, 1, 31, 30, 0])
        let result = RecentlyAdded.select(items, now: now, dateAdded: \.added)
        // 31 days is out, exactly 30 days is in.
        #expect(result.map(\.id) == [4, 1, 0, 3])
    }

    @Test func capsAtTwentyAndHidesWhenEmpty() {
        let many = titles(Array(repeating: 2, count: 25))
        let result = RecentlyAdded.select(many, now: now, dateAdded: \.added)
        #expect(result.count == 20)
        // Equal times keep their order.
        #expect(result.map(\.id) == Array(0 ..< 20))
        #expect(RecentlyAdded.select(titles([40, 90]), now: now, dateAdded: \.added).isEmpty)
    }

    @Test func titlesWithoutAnAddTimeAreNeverRecent() {
        let items: [(id: Int, added: Int64)] = [(1, 0), (2, now)]
        #expect(RecentlyAdded.select(items, now: now, dateAdded: \.added).map(\.id) == [2])
    }

    @Test func daysAgoCountsCalendarDays() throws {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = try #require(TimeZone(identifier: "UTC"))
        let noon = Date(timeIntervalSince1970: 1_800_000_000)
        let ms = { (date: Date) in Int64(date.timeIntervalSince1970 * 1000) }
        #expect(RecentlyAdded.daysAgo(addedAt: ms(noon), now: noon, calendar: calendar) == 0)
        #expect(RecentlyAdded
            .daysAgo(addedAt: ms(noon.addingTimeInterval(-2 * 86400)), now: noon, calendar: calendar) == 2)
        // Just after midnight the day before is yesterday, however few hours ago.
        let midnight = calendar.startOfDay(for: noon)
        #expect(RecentlyAdded.daysAgo(
            addedAt: ms(midnight.addingTimeInterval(-60)),
            now: midnight.addingTimeInterval(60),
            calendar: calendar
        ) == 1)
        // A time in the future reads as today.
        #expect(RecentlyAdded.daysAgo(addedAt: ms(noon.addingTimeInterval(3600)), now: noon, calendar: calendar) == 0)
    }

    @Test func captions() {
        #expect(RecentlyAdded.caption(daysAgo: 0) == "Added today")
        #expect(RecentlyAdded.caption(daysAgo: 1) == "Added 1 day ago")
        #expect(RecentlyAdded.caption(daysAgo: 5) == "Added 5 days ago")
    }
}
