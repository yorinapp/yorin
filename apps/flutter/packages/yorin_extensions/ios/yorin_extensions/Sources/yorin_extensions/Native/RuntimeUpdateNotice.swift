import Foundation

/// When "Extensions on this iPhone updated" is shown: a download replaced an older installed runtime (not the first
/// install), and this version wasn't announced before (native `RuntimeUpdateNotice`, MangaCore).
enum RuntimeUpdateNotice {
    static func shouldAnnounce(old: Int?, new: Int, lastAnnounced: Int?) -> Bool {
        guard let old, old < new else { return false }
        return (lastAnnounced ?? 0) < new
    }
}
