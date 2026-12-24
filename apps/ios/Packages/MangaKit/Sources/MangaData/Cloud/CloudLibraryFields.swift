import Foundation
import GRDB
import MangaCore

/// The library row's `pinned_at` and the media category row's `section` (`contracts/fixtures/library/README.md`,
/// "Sync"; cases `syncPinnedAt`, `syncSection`, `rowFields`).
public enum CloudLibraryFields {
    public static let pinnedAt = "pinned_at"
    public static let section = "section"

    /// What a library row says about the pin: `pinned_at` for a favorite, else 0.
    public static func pinnedAtValue(_ pinnedAt: Int64, favorite: Bool) -> CloudJSON {
        .number(Double(favorite ? LibraryPins.pinnedAt(pinnedAt) : 0))
    }

    /// What a media category row says about its library: `anime`, `movies` or `""` (shared).
    public static func sectionValue(_ section: String?) -> CloudJSON {
        .string(MediaCategorySection(raw: section)?.rawValue ?? "")
    }

    /// The pin after applying a winning library row: the row's value when it has the field (a JSON number; anything
    /// else or a negative is 0), the local one when it doesn't; never pinned when the row is out of the library.
    public static func pinnedAt(_ data: [String: CloudJSON], local: Int64?, favorite: Bool) -> Int64 {
        guard favorite else { return 0 }
        guard let value = data[pinnedAt] else { return LibraryPins.pinnedAt(local ?? 0) }
        if case let .number(number) = value, number.isFinite, number > 0, number < 9.2e18 {
            return Int64(number)
        }
        return 0
    }

    /// A media category's section after applying a winning category row: the row's when it has the field, else the
    /// local one.
    public static func section(_ data: [String: CloudJSON], local: String?) -> MediaCategorySection? {
        guard let value = data[section] else { return MediaCategorySection(raw: local) }
        return MediaCategorySection(raw: value.string)
    }
}

extension CloudApplier {
    /// Applies a winning library row's pin to a title it just wrote (`favorite` as written).
    func applyPin(
        _ row: CloudRow,
        kind: LibraryPinKind,
        id: Int64,
        favorite: Bool,
        changes: String,
        entity: String,
        key: String,
        time: Millis
    ) throws {
        let local = try LibraryPinStore.pinnedAt(kind, id: id, db: db)
        let pin = CloudLibraryFields.pinnedAt(row.data, local: local, favorite: favorite)
        if pin != local {
            try LibraryPinStore.set(kind, id: id, pinnedAt: pin, db: db)
        }
        if row.data[CloudLibraryFields.pinnedAt] != nil {
            try stamp(changes, entity, key, LibraryPinSchema.pinnedField, time)
        }
    }
}
