
import Foundation
import MangaCore
import MangaData
import MediaCore

extension MediaLibraryItem {
    /// What the Display sheet's sorts read.
    var sortFields: MediaLibrarySort.Fields {
        .init(title: title, lastSeen: lastSeen, dateAdded: dateAdded, newEpisodes: newEpisodes, unseen: unseen)
    }
}

/// The Display sheet's per-mode settings live in `MediaLibraryDisplaySettings` (MediaCore); this one is the library's
/// Source filter.
enum MediaLibraryDisplayKeys {
    /// Library's Source filter (`LibrarySourceFilter.rawValue`), one per mode.
    static func source(_ mode: MediaMode) -> String {
        "pref_media_library_source_\(mode.rawValue)"
    }
}

/// A category's check in the categories sheet for the selected titles.
enum MediaCategoryCheck: Hashable {
    case on
    case off
    /// Some of the titles have it; left alone unless tapped.
    case mixed

    /// A tap sets a dash or off on, and on off.
    var tapped: MediaCategoryCheck {
        self == .on ? .off : .on
    }
}

/// The three-state categories sheet: what each category shows for the selected titles, and the titles' new
/// categories once it closes.
enum MediaCategorySelection {
    static func checks(categories: [Int64], items: [MediaLibraryItem]) -> [Int64: MediaCategoryCheck] {
        var result: [Int64: MediaCategoryCheck] = [:]
        for category in categories {
            let having = items.count { $0.categoryIDs.contains(category) }
            result[category] = having == 0 ? .off : having == items.count ? .on : .mixed
        }
        return result
    }

    /// Each title's categories after the sheet: checked ones added, unchecked removed, dashes left as they were. Only
    /// titles whose categories change are returned.
    static func apply(_ checks: [Int64: MediaCategoryCheck], to items: [MediaLibraryItem]) -> [Int64: [Int64]] {
        var result: [Int64: [Int64]] = [:]
        for item in items {
            var categories = item.categoryIDs
            for (category, check) in checks.sorted(by: { $0.key < $1.key }) {
                switch check {
                case .on where !categories.contains(category): categories.append(category)
                case .off: categories.removeAll { $0 == category }
                default: break
                }
            }
            if Set(categories) != Set(item.categoryIDs) {
                result[item.id] = categories
            }
        }
        return result
    }
}

enum MediaCategoryNames {
    /// The trimmed name, or nil when it's empty or another category already has it (ignoring case).
    static func validated(_ name: String, existing: [MediaCategoryRecord], excluding id: Int64? = nil) -> String? {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let taken = existing.contains { category in
            category.id != id && category.name.compare(trimmed, options: .caseInsensitive) == .orderedSame
        }
        return taken ? nil : trimmed
    }
}

extension AppDatabase {
    /// Marks every episode of these titles watched or unwatched.
    func setAllSeen(mediaIDs: [Int64], _ seen: Bool) async throws {
        for id in mediaIDs {
            let episodes = try await episodes(mediaID: id).filter { $0.seen != seen }.compactMap(\.id)
            if !episodes.isEmpty {
                try await setSeen(episodeIDs: episodes, seen)
            }
        }
    }
}

/// Anime and Movies & TV share one category list; each category shows in Anime, in Movies & TV or in both
/// (`MediaCategorySection`).
enum MediaCategorySections {
    /// "Anime", "Movies & TV" or "Both" for a stored section.
    static func label(_ raw: String?) -> String {
        switch MediaCategorySection(raw: raw) {
        case .anime: String(localized: "Anime")
        case .movies: String(localized: "Movies & TV")
        case nil: String(localized: "Both")
        }
    }

    /// The categories one library lists, in order; nil lists them all.
    static func shown(_ categories: [MediaCategoryRecord], in section: MediaCategorySection?) -> [MediaCategoryRecord] {
        guard let section else { return categories }
        return MediaCategorySection.categories(categories, in: section, section: \.section)
    }

    /// The whole list's order after the shown categories were reordered: the other library's categories keep their
    /// places, and the shown ones fill the places the shown ones had, in their new order.
    static func mergedOrder(all: [Int64], shown: [Int64], reorderedShown: [Int64]) -> [Int64] {
        let shownSet = Set(shown)
        var replacements = reorderedShown.makeIterator()
        return all.map { shownSet.contains($0) ? (replacements.next() ?? $0) : $0 }
    }
}
