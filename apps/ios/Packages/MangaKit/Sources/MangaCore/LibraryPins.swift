// Pinned library titles and media category sections (`contracts/fixtures/library/README.md`). Pure rules, shared by
// the database (backup restore, cloud sync) and the library screens; the golden cases are
// `contracts/fixtures/library/cases.json`.

/// Pinned titles: `pinned_at` in ms, 0 = not pinned.
public enum LibraryPins {
    /// A stored or received pin time: negatives count as not pinned (0).
    public static func pinnedAt(_ raw: Int64) -> Int64 {
        max(0, raw)
    }

    /// `items` in the order the library's active sort and filters produced, with pinned titles moved to the front:
    /// most recently pinned first, equal pin times in their active order. Unpinned titles keep their order.
    public static func pinnedFirst<T>(_ items: [T], pinnedAt: (T) -> Int64) -> [T] {
        var pinned: [(index: Int, at: Int64, item: T)] = []
        var rest: [T] = []
        rest.reserveCapacity(items.count)
        for (index, item) in items.enumerated() {
            let at = Self.pinnedAt(pinnedAt(item))
            if at > 0 {
                pinned.append((index, at, item))
            } else {
                rest.append(item)
            }
        }
        guard !pinned.isEmpty else { return items }
        pinned.sort { $0.at != $1.at ? $0.at > $1.at : $0.index < $1.index }
        return pinned.map(\.item) + rest
    }

    /// A restore's pin: the later of the device's (nil for a title the restore creates) and the backup's.
    public static func restored(local: Int64?, backup: Int64) -> Int64 {
        max(pinnedAt(local ?? 0), pinnedAt(backup))
    }
}

/// The library a media category belongs to. A category without one (nil) is shared by both.
public enum MediaCategorySection: String, CaseIterable, Sendable, Hashable, Codable {
    case anime
    case movies

    /// Exactly `anime` or `movies`; anything else (nil, empty, unknown) is shared (nil).
    public init?(raw: String?) {
        guard let raw, let section = Self(rawValue: raw) else { return nil }
        self = section
    }

    /// The stored value: the raw string, or nil for shared.
    public static func stored(_ section: Self?) -> String? {
        section?.rawValue
    }

    /// Whether a category with this stored section shows in `library`.
    public static func shows(_ raw: String?, in library: Self) -> Bool {
        let own = Self(raw: raw)
        return own == nil || own == library
    }

    /// The categories one library shows, in their order: its own and the shared ones.
    public static func categories<T>(_ categories: [T], in library: Self, section: (T) -> String?) -> [T] {
        categories.filter { shows(section($0), in: library) }
    }

    /// A restore's section: a new or shared category takes the backup's; one with a section keeps it.
    public static func restored(local: String?, isNew: Bool, backup: String?) -> Self? {
        if !isNew, let own = Self(raw: local) {
            return own
        }
        return Self(raw: backup)
    }
}
