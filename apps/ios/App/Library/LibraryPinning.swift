import MangaCore
import MangaData
import SwiftUI

/// Pin to top for the manga, media and novel libraries (`contracts/fixtures/library/README.md`).
extension LibraryLogic {
    /// Every group with its pinned titles first (most recently pinned first), whatever the sort; unpinned titles
    /// keep the active order. Runs after the sort, the filters and the search.
    static func pinnedFirst(_ groups: [Group]) -> [Group] {
        groups.map { group in
            Group(category: group.category, items: LibraryPins.pinnedFirst(group.items, pinnedAt: \.pinnedAt))
        }
    }
}

extension AppModel {
    /// Pins (or unpins) library titles at the sync clock's time: device time plus the server offset when signed in.
    func setPinned(_ kind: LibraryPinKind, ids: [Int64], pinned: Bool) {
        let at = Int64(Date().timeIntervalSince1970 * 1000) + account.clockOffset
        Task {
            try? await database.setPinned(kind, ids: ids, pinned: pinned, at: at)
            Haptics.play(.success)
            MediaModeStore.shared.libraryChanged()
        }
    }
}

/// The menu and selection-bar wording: "Unpin" only when every title is pinned.
enum PinAction {
    static func title(allPinned: Bool) -> LocalizedStringKey {
        allPinned ? "Unpin" : "Pin to top"
    }

    static func systemImage(allPinned: Bool) -> String {
        allPinned ? "pin.slash" : "pin"
    }

    static func allPinned(_ pins: [Int64]) -> Bool {
        !pins.isEmpty && pins.allSatisfy { $0 > 0 }
    }
}
