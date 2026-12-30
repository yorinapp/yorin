import Foundation

/// Sends one request and returns the body and the HTTP status. Tests pass recorded answers.
public typealias SuggestionsFetch = @Sendable (URLRequest) async throws -> (Data, Int)

/// The three public APIs behind the Recommended row (no login): AniList (GraphQL), MangaUpdates v1 and Jikan v4.
/// Requests and parsers are pure, so tests run on recorded JSON.
public enum RecommendationClients {
    public enum Kind: String, Codable, Sendable {
        case manga
        case anime

        var anilistType: String {
            self == .manga ? "MANGA" : "ANIME"
        }
    }

    public struct HTTPFailure: Error, Equatable {
        public var status: Int
    }

    /// The default transport: `URLSession`, 15 s per request.
    public static let liveFetch: SuggestionsFetch = { request in
        var request = request
        request.timeoutInterval = 15
        let (data, response) = try await URLSession.shared.data(for: request)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    static func checked(_ result: (Data, Int)) throws -> Data {
        guard (200 ..< 300).contains(result.1) else { throw HTTPFailure(status: result.1) }
        return result.0
    }

    // MARK: AniList

    public struct AniListEntry: Hashable, Sendable {
        public var id: Int
        public var idMal: Int?
        public var recommendations: [Suggestions.Recommendation]
    }

    private static let anilistURL = URL(string: "https://graphql.anilist.co")!

    private static func graphQL(_ query: String, _ variables: [String: Any]) -> URLRequest {
        var request = URLRequest(url: anilistURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        request.httpBody = try? JSONSerialization.data(withJSONObject: ["query": query, "variables": variables])
        return request
    }

    private static let fields = "id idMal title { romaji english native } synonyms coverImage { large }"

    /// The best matches for a title; `matchAniList` picks one.
    public static func anilistSearchRequest(title: String, kind: Kind) -> URLRequest {
        graphQL(
            """
            query ($search: String, $type: MediaType) {
              Page(perPage: 8) { media(search: $search, type: $type, format_not_in: [NOVEL]) { \(fields) } }
            }
            """,
            ["search": title, "type": kind.anilistType]
        )
    }

    /// An entry with its recommendations, by AniList id or by MyAnimeList id.
    public static func anilistRecommendationsRequest(anilistID: Int?, malID: Int?, kind: Kind) -> URLRequest {
        var variables: [String: Any] = ["type": kind.anilistType]
        if let anilistID {
            variables["id"] = anilistID
        } else if let malID {
            variables["idMal"] = malID
        }
        return graphQL(
            """
            query ($id: Int, $idMal: Int, $type: MediaType) {
              Media(id: $id, idMal: $idMal, type: $type) {
                id idMal
                recommendations(sort: [RATING_DESC], perPage: 25) {
                  nodes { rating mediaRecommendation { \(fields) } }
                }
              }
            }
            """,
            variables
        )
    }

    private struct ALTitle: Decodable { var romaji: String?, english: String?, native: String? }
    private struct ALCover: Decodable { var large: String? }
    private struct ALMedia: Decodable {
        var id: Int
        var idMal: Int?
        var title: ALTitle?
        var synonyms: [String]?
        var coverImage: ALCover?
    }

    private struct ALSearch: Decodable {
        struct Page: Decodable { var media: [ALMedia] }
        struct Payload: Decodable { var Page: Page? }
        var data: Payload?
    }

    private struct ALRecs: Decodable {
        struct Node: Decodable {
            var rating: Int?
            var mediaRecommendation: ALMedia?
        }

        struct Connection: Decodable { var nodes: [Node] }
        struct Media: Decodable {
            var id: Int
            var idMal: Int?
            var recommendations: Connection?
        }

        struct Payload: Decodable { var Media: Media? }
        var data: Payload?
    }

    public static func parseAniListCandidates(_ data: Data) throws -> [Suggestions.AniListCandidate] {
        let page = try JSONDecoder().decode(ALSearch.self, from: data).data?.Page
        return (page?.media ?? []).map {
            .init(
                id: $0.id,
                idMal: $0.idMal,
                romaji: $0.title?.romaji,
                english: $0.title?.english,
                native: $0.title?.native,
                synonyms: $0.synonyms ?? []
            )
        }
    }

    /// nil when AniList has no such entry.
    public static func parseAniListRecommendations(_ data: Data) throws -> AniListEntry? {
        guard let media = try JSONDecoder().decode(ALRecs.self, from: data).data?.Media else { return nil }
        let items: [Suggestions.Recommendation] = (media.recommendations?.nodes ?? []).compactMap { node in
            guard let entry = node.mediaRecommendation, entry.id != media.id else { return nil }
            let title = (entry.title?.romaji ?? entry.title?.english ?? entry.title?.native ?? "")
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            let alts = [entry.title?.english, entry.title?.native].compactMap(\.self) + (entry.synonyms ?? [])
            return .init(
                id: entry.id,
                malID: entry.idMal,
                title: title,
                altTitles: alts,
                cover: entry.coverImage?.large,
                rating: node.rating ?? 0
            )
        }
        return AniListEntry(id: media.id, idMal: media.idMal, recommendations: items)
    }

    // MARK: MangaUpdates

    public struct MangaUpdatesHit: Hashable, Sendable {
        public var id: Int
        public var title: String
    }

    public static func mangaUpdatesSearchRequest(title: String) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.mangaupdates.com/v1/series/search")!)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = ["search": title, "perpage": 5, "filter_types": ["drama cd", "novel"]]
        request.httpBody = try? JSONSerialization.data(withJSONObject: body)
        return request
    }

    public static func mangaUpdatesSeriesRequest(id: Int) -> URLRequest {
        var request = URLRequest(url: URL(string: "https://api.mangaupdates.com/v1/series/\(id)")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private struct MUSearch: Decodable {
        struct Hit: Decodable {
            struct Record: Decodable {
                var series_id: Int
                var title: String
            }

            var record: Record
        }

        var results: [Hit]?
    }

    private struct MUSeries: Decodable {
        struct Image: Decodable {
            struct URLs: Decodable { var original: String?, thumb: String? }
            var url: URLs?
        }

        struct Rec: Decodable {
            var series_name: String?
            var series_id: Int
            var series_image: Image?
        }

        var recommendations: [Rec]?
        var category_recommendations: [Rec]?
    }

    public static func parseMangaUpdatesSearch(_ data: Data) throws -> [MangaUpdatesHit] {
        try (JSONDecoder().decode(MUSearch.self, from: data).results ?? [])
            .map { MangaUpdatesHit(id: $0.record.series_id, title: $0.record.title) }
    }

    /// `recommendations` first, then `category_recommendations`, each in the site's own order, no repeats.
    public static func parseMangaUpdatesRecommendations(_ data: Data) throws -> [Suggestions.Recommendation] {
        let series = try JSONDecoder().decode(MUSeries.self, from: data)
        var seen: Set<Int> = []
        var items: [Suggestions.Recommendation] = []
        for rec in (series.recommendations ?? []) + (series.category_recommendations ?? []) {
            let title = (rec.series_name ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty, seen.insert(rec.series_id).inserted else { continue }
            items.append(.init(
                id: rec.series_id,
                title: title,
                cover: rec.series_image?.url?.thumb ?? rec.series_image?.url?.original
            ))
        }
        return items
    }

    // MARK: Jikan (MyAnimeList)

    public static func jikanRequest(malID: Int, kind: Kind) -> URLRequest {
        var request =
            URLRequest(url: URL(string: "https://api.jikan.moe/v4/\(kind.rawValue)/\(malID)/recommendations")!)
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private struct JikanList: Decodable {
        struct Entry: Decodable {
            struct Images: Decodable {
                struct Jpg: Decodable { var image_url: String?, large_image_url: String? }
                var jpg: Jpg?
            }

            var mal_id: Int
            var title: String?
            var images: Images?
        }

        struct Item: Decodable {
            var entry: Entry
            var votes: Int?
        }

        var data: [Item]?
    }

    public static func parseJikan(_ data: Data) throws -> [Suggestions.Recommendation] {
        try (JSONDecoder().decode(JikanList.self, from: data).data ?? []).compactMap { item in
            let title = (item.entry.title ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !title.isEmpty else { return nil }
            return .init(
                id: item.entry.mal_id,
                title: title,
                cover: item.entry.images?.jpg?.large_image_url ?? item.entry.images?.jpg?.image_url,
                rating: item.votes
            )
        }
    }
}
