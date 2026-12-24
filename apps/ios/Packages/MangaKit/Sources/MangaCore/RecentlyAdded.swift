import Foundation

// "Recently added": titles added to the library in the last 30 days, newest first, at most 20, hidden when none.
// The rule every app shares (docs/PARITY.md); the apps differ only in where the row sits.

public enum RecentlyAdded {
    public static let windowDays = 30
    public static let limit = 20

    private static let day: Int64 = 86_400_000

    /// The oldest `date_added` (ms) still inside the window.
    public static func since(now: Int64) -> Int64 {
        now - Int64(windowDays) * day
    }

    /// The titles added inside the window, newest first, at most `limit`. A title with no add time (0) is never
    /// recent; equal times keep their given order.
    public static func select<T>(_ items: [T], now: Int64, dateAdded: (T) -> Int64) -> [T] {
        let floor = since(now: now)
        let recent = items.enumerated().filter { dateAdded($0.element) > 0 && dateAdded($0.element) >= floor }
        let ordered = recent.sorted { lhs, rhs in
            let left = dateAdded(lhs.element), right = dateAdded(rhs.element)
            return left != right ? left > right : lhs.offset < rhs.offset
        }
        return ordered.prefix(limit).map(\.element)
    }

    /// Whole calendar days between the day it was added and today: 0 = today.
    public static func daysAgo(addedAt: Int64, now: Date, calendar: Calendar = .current) -> Int {
        let added = Date(timeIntervalSince1970: Double(addedAt) / 1000)
        let days = calendar.dateComponents(
            [.day],
            from: calendar.startOfDay(for: added),
            to: calendar.startOfDay(for: now)
        ).day ?? 0
        return max(0, days)
    }

    /// "Added today", "Added 1 day ago", "Added 2 days ago".
    public static func caption(daysAgo: Int) -> String {
        switch daysAgo {
        case ...0: "Added today"
        case 1: "Added 1 day ago"
        default: "Added \(daysAgo) days ago"
        }
    }
}
