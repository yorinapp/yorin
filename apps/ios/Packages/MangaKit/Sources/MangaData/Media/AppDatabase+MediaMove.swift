import Foundation
import GRDB

/// "Watching from" (`docs/anilist-search.md`): an anime moves to another source and keeps its progress per episode
/// number, its tracks, history, categories and library state.
public enum MediaEpisodeRemap {
    public struct Plan: Equatable, Sendable {
        /// Stored rows that take a new episode's address and details, keeping their progress.
        public var updates: [MediaEpisodeRecord]
        public var inserts: [MediaEpisodeRecord]
        /// Rows the new source doesn't have.
        public var deletes: [Int64]
    }

    /// Each new episode takes over the stored row with its number (and season, when both have one); when the numbers
    /// hardly overlap (a source that counts on from the previous season) or one side counts from 0 and the other from 1
    /// they pair up in watching order instead (`contracts/fixtures/episode-remap`).
    public static func plan(stored: [MediaEpisodeRecord], incoming rawIncoming: [MediaEpisodeRecord]) -> Plan {
        // A source may list one link twice (sub and dub, or the same link per season): the first one stays, as
        // `syncEpisodes` keeps it. Two rows with one url would break the (media, url) key.
        var seenURLs = Set<String>()
        let incoming = rawIncoming.filter { seenURLs.insert($0.url).inserted }
        var pairs: [(MediaEpisodeRecord, MediaEpisodeRecord?)] = []
        for (index, own) in pairing(stored: stored.map(Self.key), incoming: incoming.map(Self.key)).enumerated() {
            pairs.append((incoming[index], own.map { stored[$0] }))
        }
        var used: Set<Int64> = []
        var updates: [MediaEpisodeRecord] = []
        var inserts: [MediaEpisodeRecord] = []
        for (order, (episode, own)) in pairs.enumerated() {
            if var own, let id = own.id, used.insert(id).inserted {
                own.url = episode.url
                own.name = episode.name
                own.episodeNumber = episode.episodeNumber
                own.seasonNumber = episode.seasonNumber
                own.sourceOrder = order
                own.filler = episode.filler
                own.previewURL = episode.previewURL ?? own.previewURL
                updates.append(own)
            } else {
                var fresh = episode
                fresh.id = nil
                fresh.sourceOrder = order
                inserts.append(fresh)
            }
        }
        let deletes = stored.compactMap(\.id).filter { !used.contains($0) }
        return Plan(updates: updates, inserts: inserts, deletes: deletes)
    }

    /// What the pairing looks at: number, season (below 0 = none) and progress.
    public struct Key: Equatable, Sendable {
        public var number: Double
        public var season: Double
        public var seen: Bool
        public var positionMs: Int64

        public init(number: Double, season: Double, seen: Bool = false, positionMs: Int64 = 0) {
            self.number = number
            self.season = season
            self.seen = seen
            self.positionMs = positionMs
        }
    }

    private static func key(_ row: MediaEpisodeRecord) -> Key {
        Key(number: row.episodeNumber, season: row.seasonNumber, seen: row.seen, positionMs: row.positionMs)
    }

    /// The index of the stored row each incoming episode takes over (nil: a new row), the rule of
    /// `contracts/fixtures/episode-remap` (desktop `remap_episodes`, Android `MediaSync.remap`).
    public static func pairing(stored: [Key], incoming: [Key]) -> [Int?] {
        let sameSeason = { (a: Double, b: Double) in a < 0 || b < 0 || a == b }
        let matches = { (s: Key, e: Key) in s.number == e.number && sameSeason(s.season, e.season) }
        let overlap = incoming.filter { e in stored.contains { matches($0, e) } }.count
        let mine = stored.indices.sorted {
            (stored[$0].season, stored[$0].number) < (stored[$1].season, stored[$1].number)
        }
        let order = incoming.indices.sorted {
            (incoming[$0].season, incoming[$0].number) < (incoming[$1].season, incoming[$1].number)
        }
        // One side counts from 0, the other from 1 (in every season): the same episodes, one number apart. Any
        // other shift is a different window of episodes and pairs by number.
        var shifted = false
        if mine.count == order.count, mine.count >= 2 {
            let offset = incoming[order[0]].number - stored[mine[0]].number
            shifted = (offset == 1 || offset == -1) && mine.indices.allSatisfy { k in
                let s = stored[mine[k]]
                let e = incoming[order[k]]
                let starts = k == 0 || s.season != stored[mine[k - 1]].season
                    || e.season != incoming[order[k - 1]].season
                let lower = offset > 0 ? s.number : e.number
                return sameSeason(s.season, e.season) && e.number - s.number == offset && (!starts || lower == 0)
            }
        }
        var pairs = [Int?](repeating: nil, count: incoming.count)
        if shifted || overlap * 2 < min(stored.count, incoming.count) {
            for (rank, index) in order.enumerated() where rank < mine.count {
                pairs[index] = mine[rank]
            }
            return pairs
        }
        var used = Set<Int>()
        for (index, episode) in incoming.enumerated() {
            // The most progress (seen, then position); on a tie the earlier row.
            var best: Int?
            for (row, own) in stored.enumerated() where matches(own, episode) && !used.contains(row) {
                if let current = best,
                   (stored[current].seen ? 1 : 0, stored[current].positionMs) >= (own.seen ? 1 : 0, own.positionMs) {
                    continue
                }
                best = row
            }
            if let best {
                used.insert(best)
                pairs[index] = best
            }
        }
        return pairs
    }
}

public extension AppDatabase {
    /// Moves the entry to `url` on `sourceID` with that source's `episodes` (`MediaEpisodeRemap`). An entry already
    /// stored there (a browsed one) hands over its progress by number and makes way.
    @discardableResult
    func moveMedia(
        mediaID: Int64,
        toSource sourceID: Int64,
        url: String,
        episodes incoming: [MediaEpisodeRecord]
    ) async throws -> MediaRecord? {
        try await moveMedia(mediaID: mediaID, toSource: sourceID, url: url, episodes: incoming, beforeCommit: nil)
    }

    /// One transaction: when anything throws (or `beforeCommit` does) the entry stays on its old source with its
    /// old rows.
    @discardableResult
    internal func moveMedia(
        mediaID: Int64,
        toSource sourceID: Int64,
        url: String,
        episodes incoming: [MediaEpisodeRecord],
        beforeCommit: (@Sendable (Database) throws -> Void)?
    ) async throws -> MediaRecord? {
        try await writer.write { db in
            guard var media = try MediaRecord.fetchOne(db, key: mediaID) else { return nil }
            let byNumber = { (rows: [MediaEpisodeRecord]) in
                Dictionary(rows.map { ($0.episodeNumber, $0) }, uniquingKeysWith: { first, _ in first })
            }
            if let other = try Self.media(sourceID: sourceID, url: url, db: db), let otherID = other.id,
               otherID != mediaID {
                let theirs = try MediaEpisodeRecord.filter(MediaEpisodeRecord.CodingKeys.mediaID == otherID)
                    .fetchAll(db)
                let mine = try byNumber(MediaEpisodeRecord.filter(MediaEpisodeRecord.CodingKeys.mediaID == mediaID)
                    .fetchAll(db))
                for episode in theirs where episode.seen || episode.positionMs > 0 {
                    guard var own = mine[episode.episodeNumber], !own.seen,
                          episode.seen || episode.positionMs > own.positionMs else { continue }
                    own.seen = episode.seen
                    own.positionMs = episode.positionMs
                    own.durationMs = episode.durationMs
                    try own.update(db)
                }
                _ = try MediaRecord.deleteOne(db, key: otherID)
            }
            media.sourceID = sourceID
            media.url = url
            try media.update(db)
            let stored = try MediaEpisodeRecord.filter(MediaEpisodeRecord.CodingKeys.mediaID == mediaID).fetchAll(db)
            let plan = MediaEpisodeRemap.plan(stored: stored, incoming: incoming)
            for id in plan.deletes {
                _ = try MediaEpisodeRecord.deleteOne(db, key: id)
            }
            // Rows take each other's addresses (a source whose urls overlap the stored ones): park them first, so
            // the (media, url) key is never held twice while the updates run.
            for row in plan.updates {
                guard let id = row.id else { continue }
                try db.execute(
                    sql: "UPDATE media_episode SET url = ? WHERE _id = ?",
                    arguments: ["\u{1}move:\(id)", id]
                )
            }
            for row in plan.updates {
                try row.update(db)
            }
            for var row in plan.inserts {
                row.mediaID = mediaID
                row.dateFetch = 0
                try row.insert(db)
            }
            try beforeCommit?(db)
            return media
        }
    }
}
