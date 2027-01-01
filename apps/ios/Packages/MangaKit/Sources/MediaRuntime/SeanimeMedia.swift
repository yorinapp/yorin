import Foundation
import MediaCore

/// The AniList entry as Seanime providers read it (`contracts/source-shims/README.md`): many find a title by
/// `media.id`, `idMal` and `episodeCount`, not by its words.
public extension AnimeMatch.Identity {
    /// The `options.media` of a search for this entry.
    func seanimeMedia(status: String? = nil) -> JSONValue {
        func number(_ value: Int?) -> JSONValue {
            value.map { .number(Double($0)) } ?? .null
        }
        func text(_ value: String?) -> JSONValue {
            value.map { .string($0) } ?? .null
        }
        return .object([
            "id": number(anilistID),
            "idMal": number(malID),
            "romajiTitle": text(romaji),
            "englishTitle": text(english),
            "synonyms": .array(synonyms.map { .string($0) }),
            "format": text(format),
            "status": text(status),
            "episodeCount": number(episodes),
            "startDate": .object(["year": number(year)]),
        ])
    }

    /// Whether `query` is one of the entry's titles. Other words typed into an entry's search box may name another
    /// title, which is then looked up.
    func isNamed(_ query: String) -> Bool {
        let wanted = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        return titles.contains { $0.lowercased() == wanted }
    }

    /// Which of AniList's answers to `query` a typed search is for: the best one whose title the words name, else the
    /// first.
    static func searched(_ query: String, among found: [AnimeMatch.Identity]) -> Int? {
        let candidate = AnimeMatch.Candidate(url: "", title: query)
        var best: (index: Int, score: Int)?
        for (index, identity) in found.enumerated() {
            let score = AnimeMatch.score(identity, candidate)
            if best.map({ score > $0.score }) ?? true {
                best = (index, score)
            }
        }
        if let best, best.score >= AnimeMatch.accept {
            return best.index
        }
        return found.isEmpty ? nil : 0
    }
}

/// A title's web page, for "Open in browser" and Share.
public enum MediaPageURL {
    /// - Parameters:
    ///   - baseURL: the source's site; nil until the source is loaded.
    ///   - opaqueIDs: `MediaSourceHost.opaqueIDs`: only a link then has a page.
    public static func url(item: String, baseURL: String?, opaqueIDs: Bool) -> URL? {
        let direct = URL(string: item)
        if let direct, ["http", "https"].contains(direct.scheme?.lowercased() ?? "") {
            return direct
        }
        guard !opaqueIDs, var base = baseURL else { return nil }
        if let direct, direct.scheme != nil {
            return direct
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        guard !base.isEmpty else { return nil }
        return URL(string: base + (item.hasPrefix("/") ? "" : "/") + item)
    }
}
