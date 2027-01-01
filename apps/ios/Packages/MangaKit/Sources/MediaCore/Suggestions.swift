import Foundation

/// The pure rules of the series page's Suggestions section (`docs/suggestions.md`; rules in
/// `contracts/fixtures/suggestions/README.md`). Android `Suggestions`, desktop `suggestions.rs` and the Flutter app's
/// `suggestions.dart` are the same, checked against `contracts/fixtures/suggestions/cases.json`.
public enum Suggestions {
    /// Keyword searches per series page.
    public static let maxSearches = 6
    /// Keyword searches in flight at once.
    public static let maxConcurrent = 3
    /// Cards in either row.
    public static let rowCap = 20
    /// Titles in a full list (See all and the series menu's pages).
    public static let fullCap = 300
    /// Result pages a keyword query gives the full list, the first one included.
    public static let fullPages = 5
    /// The lowest AniList match score that counts.
    public static let anilistThreshold = 0.8
    /// Score added per extra provider recommending the same title.
    public static let agreeBonus = 10
    /// The weight of a provider's first recommendation; each next one weighs 1 less, never under 1.
    public static let rankWeightTop = 25

    public static let recommendedTTL: Int64 = 604_800
    public static let sourceTTL: Int64 = 86400
    public static let emptyTTL: Int64 = 86400

    public static let stopwords: [String] = [
        "a", "an", "and", "the", "of", "to", "in", "on", "at", "for", "with", "by", "from", "or", "is", "are", "was",
        "be", "as", "it", "its", "my", "your", "his", "her", "our", "their", "this", "that", "no", "wa", "ga", "wo",
        "ni", "de", "mo", "na", "ka", "ya",
    ]
    private static let stopwordSet = Set(stopwords)

    // MARK: Titles

    /// Lowercase, apostrophes dropped, everything but letters and digits as spaces, spaces collapsed.
    public static func normalise(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.lowercased().unicodeScalars {
            if scalar == "'" || scalar == "\u{2019}" {
                continue
            }
            let keep = CharacterSet.letters.contains(scalar) || CharacterSet.decimalDigits.contains(scalar)
            scalars.append(keep ? scalar : " ")
        }
        return String(scalars).split(separator: " ").joined(separator: " ")
    }

    // MARK: From <source>

    /// The search queries for the From <source> row, at most `maxSearches`.
    public static func keywords(title: String, altTitles: [String]) -> [String] {
        var out: [String] = []
        var seen: Set<String> = []
        func add(_ query: String) -> Bool {
            let query = query.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = normalise(query)
            guard !key.isEmpty, !seen.contains(key), out.count < maxSearches else { return false }
            seen.insert(key)
            out.append(query)
            return true
        }
        _ = add(title)
        for alt in altTitles where add(alt) {
            break
        }
        var words: [String] = []
        for word in normalise(title).split(separator: " ").map(String.init) {
            let isNumber = word.unicodeScalars.allSatisfy { CharacterSet.decimalDigits.contains($0) }
            if stopwordSet.contains(word) || isNumber || word.unicodeScalars.count < 2 || words.contains(word) {
                continue
            }
            words.append(word)
        }
        let ordered = words.enumerated().sorted { lhs, rhs in
            let (left, right) = (lhs.element.unicodeScalars.count, rhs.element.unicodeScalars.count)
            return left != right ? left > right : lhs.offset < rhs.offset
        }
        for word in ordered {
            _ = add(word.element)
        }
        return out
    }

    public struct SourceEntry: Hashable, Sendable {
        public var url: String
        public var title: String

        public init(url: String, title: String) {
            self.url = url
            self.title = title
        }
    }

    public struct SourceSuggestion: Hashable, Sendable {
        public var url: String
        public var title: String
        /// How many searches found it.
        public var hits: Int
        public var inLibrary: Bool

        public init(url: String, title: String, hits: Int, inLibrary: Bool) {
            self.url = url
            self.title = title
            self.hits = hits
            self.inLibrary = inLibrary
        }
    }

    /// One list from the related list (if any, first) and the keyword searches: the series dropped, deduped by URL and
    /// title, ranked by hits then source order.
    public static func mergeSourceResults(
        series: SourceEntry,
        searches: [[SourceEntry]],
        library: Set<String>,
        cap: Int = rowCap
    ) -> [SourceSuggestion] {
        struct Group {
            var entry: SourceEntry
            var hits: Set<Int>
            var order: Int
        }
        let selfKey = normalise(series.title)
        var groups: [Group] = []
        var byURL: [String: Int] = [:]
        var byTitle: [String: Int] = [:]
        for (index, search) in searches.enumerated() {
            for entry in search {
                guard !entry.url.trimmingCharacters(in: .whitespaces).isEmpty else { continue }
                let key = normalise(entry.title)
                if entry.url == series.url || (!key.isEmpty && key == selfKey) {
                    continue
                }
                var found = byURL[entry.url]
                if found == nil, !key.isEmpty {
                    found = byTitle[key]
                }
                let group: Int
                if let found {
                    group = found
                } else {
                    group = groups.count
                    groups.append(Group(entry: entry, hits: [], order: group))
                }
                groups[group].hits.insert(index)
                if byURL[entry.url] == nil {
                    byURL[entry.url] = group
                }
                if !key.isEmpty, byTitle[key] == nil {
                    byTitle[key] = group
                }
            }
        }
        return groups
            .sorted { $0.hits.count != $1.hits.count ? $0.hits.count > $1.hits.count : $0.order < $1.order }
            .prefix(cap)
            .map {
                SourceSuggestion(
                    url: $0.entry.url,
                    title: $0.entry.title,
                    hits: $0.hits.count,
                    inLibrary: library.contains($0.entry.url)
                )
            }
    }

    // MARK: AniList identity

    public struct AniListCandidate: Hashable, Sendable {
        public var id: Int
        public var idMal: Int?
        public var romaji: String?
        public var english: String?
        public var native: String?
        public var synonyms: [String]

        public init(id: Int, idMal: Int?, romaji: String?, english: String?, native: String?, synonyms: [String]) {
            self.id = id
            self.idMal = idMal
            self.romaji = romaji
            self.english = english
            self.native = native
            self.synonyms = synonyms
        }
    }

    public struct AniListMatch: Hashable, Sendable {
        public var id: Int
        public var idMal: Int?
        public var score: Double
    }

    /// Sørensen–Dice over character bigrams of two normalised titles, spaces removed; equal is 1.
    public static func similarity(_ lhs: String, _ rhs: String) -> Double {
        let left = Array(lhs.unicodeScalars.filter { $0 != " " })
        let right = Array(rhs.unicodeScalars.filter { $0 != " " })
        if left == right {
            return left.isEmpty ? 0 : 1
        }
        guard left.count >= 2, right.count >= 2 else { return 0 }
        var rest: [String: Int] = [:]
        for index in 0 ..< right.count - 1 {
            rest["\(right[index])\(right[index + 1])", default: 0] += 1
        }
        var shared = 0
        for index in 0 ..< left.count - 1 {
            let pair = "\(left[index])\(left[index + 1])"
            if let count = rest[pair], count > 0 {
                rest[pair] = count - 1
                shared += 1
            }
        }
        return Double(2 * shared) / Double(left.count - 1 + right.count - 1)
    }

    /// The AniList search result for this series, or nil when none reaches `anilistThreshold`.
    public static func matchAniList(
        _ candidates: [AniListCandidate],
        title: String,
        synonyms: [String]
    ) -> AniListMatch? {
        let names = ([title] + synonyms).map(normalise).filter { !$0.isEmpty }
        var best: (AniListCandidate, Double)?
        for candidate in candidates {
            let theirs = ([candidate.romaji, candidate.english, candidate.native].compactMap(\.self) + candidate
                .synonyms)
                .map(normalise).filter { !$0.isEmpty }
            var score = 0.0
            for name in names {
                for other in theirs {
                    score = max(score, similarity(name, other))
                }
            }
            if best == nil || score > best!.1 {
                best = (candidate, score)
            }
        }
        guard let best, best.1 >= anilistThreshold else { return nil }
        return AniListMatch(id: best.0.id, idMal: best.0.idMal, score: best.1)
    }

    // MARK: Recommended

    public enum Provider: String, CaseIterable, Hashable, Sendable {
        case anilist
        case mangaupdates
        case myanimelist
    }

    public struct Recommendation: Hashable, Sendable {
        /// The provider's own id.
        public var id: Int
        /// AniList's `idMal` (AniList items only).
        public var malID: Int?
        public var title: String
        public var altTitles: [String]
        public var cover: String?
        /// Net votes, when the provider gives them; below 0 is dropped.
        public var rating: Int?

        public init(
            id: Int,
            malID: Int? = nil,
            title: String,
            altTitles: [String] = [],
            cover: String? = nil,
            rating: Int? = nil
        ) {
            self.id = id
            self.malID = malID
            self.title = title
            self.altTitles = altTitles
            self.cover = cover
            self.rating = rating
        }
    }

    public struct MergedRecommendation: Hashable, Sendable {
        public var title: String
        public var cover: String?
        public var ids: [Provider: Int]
        public var malID: Int?
        /// The providers that recommend it, in the fixed order.
        public var providers: [Provider]
        public var score: Int
    }

    /// One Recommended list from the providers' lists.
    public static func mergeRecommendations(
        _ providers: [Provider: [Recommendation]],
        cap: Int = rowCap
    ) -> [MergedRecommendation] {
        struct Group {
            var title: String
            var cover: String?
            var ids: [Provider: Int] = [:]
            var malID: Int?
            var titles: Set<String> = []
            var weight = 0
        }
        var groups: [Group] = []
        for provider in Provider.allCases {
            var position = 0
            for item in providers[provider] ?? [] {
                if let rating = item.rating, rating < 0 {
                    continue
                }
                if groups.contains(where: { $0.ids[provider] == item.id }) {
                    continue
                }
                let mal: Int? = switch provider {
                case .anilist: item.malID
                case .myanimelist: item.id
                case .mangaupdates: nil
                }
                let titles = Set(([item.title] + item.altTitles).map(normalise).filter { !$0.isEmpty })
                var found: Int?
                if let mal {
                    found = groups.firstIndex { $0.ids[provider] == nil && $0.malID == mal }
                }
                if found == nil {
                    found = groups.firstIndex { group in
                        group.ids[provider] == nil && !group.titles.isDisjoint(with: titles)
                            && !(mal != nil && group.malID != nil && group.malID != mal)
                    }
                }
                let weight = max(1, rankWeightTop - position)
                position += 1
                let index = found ?? groups.count
                if found == nil {
                    groups.append(Group(title: item.title))
                }
                groups[index].ids[provider] = item.id
                groups[index].weight += weight
                groups[index].titles.formUnion(titles)
                if groups[index].malID == nil {
                    groups[index].malID = mal
                }
                if groups[index].cover == nil {
                    groups[index].cover = item.cover
                }
            }
        }
        var merged: [(order: Int, row: MergedRecommendation)] = []
        for (order, group) in groups.enumerated() {
            let providers = Provider.allCases.filter { group.ids[$0] != nil }
            let score = group.weight + agreeBonus * (group.ids.count - 1)
            let row = MergedRecommendation(
                title: group.title,
                cover: group.cover,
                ids: group.ids,
                malID: group.malID,
                providers: providers,
                score: score
            )
            merged.append((order, row))
        }
        merged.sort { lhs, rhs in
            lhs.row.score != rhs.row.score ? lhs.row.score > rhs.row.score : lhs.order < rhs.order
        }
        return merged.prefix(cap).map(\.row)
    }

    // MARK: Caches

    public enum Row: String, Sendable {
        case recommended
        case source
    }

    /// The Recommended cache key, or nil when no id is resolved. `kind` is `manga` or `anime`.
    public static func recommendedCacheKey(
        kind: String,
        anilistID: Int?,
        malID: Int?,
        mangaupdatesID: Int?
    ) -> String? {
        if anilistID == nil, malID == nil, mangaupdatesID == nil {
            return nil
        }
        func part(_ value: Int?) -> String {
            value.map(String.init) ?? "-"
        }
        return "suggestions:rec:\(kind):al\(part(anilistID)):mal\(part(malID)):mu\(part(mangaupdatesID))"
    }

    public static func sourceCacheKey(sourceID: String, url: String) -> String {
        "suggestions:src:\(sourceID):\(url)"
    }

    /// Seconds a cached row lives.
    public static func ttl(_ row: Row, empty: Bool) -> Int64 {
        if empty {
            return emptyTTL
        }
        return row == .recommended ? recommendedTTL : sourceTTL
    }

    public static func isFresh(storedAt: Int64, now: Int64, ttl: Int64) -> Bool {
        let age = now - storedAt
        return age >= 0 && age < ttl
    }
}
