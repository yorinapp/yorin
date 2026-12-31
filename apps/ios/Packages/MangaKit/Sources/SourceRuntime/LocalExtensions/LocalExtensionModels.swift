import Foundation
import MangaCore

/// A source of an installed extension, as the host lists it (`sources`, `install`). Ids are strings: they exceed
/// 2^53. Remembered by the app, so the sources exist before the runtime starts.
public struct LocalSourceInfo: Codable, Hashable, Sendable {
    public var id: String
    public var name: String
    public var lang: String
    public var supportsLatest: Bool
    public var pkgName: String?
    public var baseUrl: String?
    /// The source has a settings screen (`preferences`).
    public var configurable: Bool?
    /// `manga` (Mihon) or `anime` (Aniyomi); nil from hosts before anime, meaning manga.
    public var family: String?
    /// A Tsundoku novel source (`isNovelSource` and `fetchPageText`): the host's `sources` answer says `"novel": true`,
    /// and its chapters' text comes from `pageText`. nil from hosts that do not report it, meaning not a novel.
    public var novel: Bool?
    /// `kotatsu`, `shosetsu` or `ireader` for a source of the hosted formats (`hosted.install`); nil for Mihon and Aniyomi.
    public var format: String?
    /// Ids the host listed the source under before (an IReader source's own id): what is saved under one moves to
    /// `id` (`LegacySourceIDs`). nil from hosts that report none.
    public var legacyIds: [String]?

    public var isAnime: Bool {
        family == LocalExtensionFamily.anime
    }

    /// Listed under Novels, not under Manga (contracts/fixtures/sources/tsundoku, `loaderCases`).
    public var isNovel: Bool {
        novel == true
    }

    public init(id: String, name: String, lang: String, supportsLatest: Bool, pkgName: String?, baseUrl: String?) {
        self.id = id
        self.name = name
        self.lang = lang
        self.supportsLatest = supportsLatest
        self.pkgName = pkgName
        self.baseUrl = baseUrl
    }
}

/// Sources that changed their id (`LocalSourceInfo.legacyIds`).
public enum LegacySourceIDs {
    /// Legacy id to current id, without the legacy ids a loaded source has now (`owned`, and `sources` themselves):
    /// what is saved under those is that source's.
    public static func moves(_ sources: [LocalSourceInfo], owned: Set<Int64>) -> [Int64: Int64] {
        let taken = owned.union(sources.compactMap { Int64($0.id) })
        var moves: [Int64: Int64] = [:]
        for source in sources {
            guard let to = Int64(source.id) else { continue }
            for from in (source.legacyIds ?? []).compactMap({ Int64($0) })
                where !taken.contains(from) && moves[from] == nil {
                moves[from] = to
            }
        }
        return moves
    }
}

/// An installed extension (`install`, `installed`).
public struct LocalInstalledExtension: Codable, Hashable, Sendable, Identifiable {
    public var pkgName: String
    public var name: String
    public var versionName: String
    public var versionCode: Int
    public var libVersion: Double
    public var lang: String
    public var sources: [LocalSourceInfo]
    public var family: String?
    /// `kotatsu`, `shosetsu` or `ireader` for a hosted extension; nil for Mihon and Aniyomi.
    public var format: String?

    public var id: String {
        pkgName
    }

    public var isAnime: Bool {
        family == LocalExtensionFamily.anime
    }

    /// The name without the "Tachiyomi: " or "Aniyomi: " prefix.
    public var displayName: String {
        LocalExtensionFamily.strippingPrefix(name)
    }
}

/// An extension's kind, as the host says it (`family`): Mihon manga or Aniyomi anime extensions.
public enum LocalExtensionFamily {
    public static let manga = "manga"
    public static let anime = "anime"

    static func strippingPrefix(_ name: String) -> String {
        for prefix in ["Tachiyomi: ", "Aniyomi: "] where name.hasPrefix(prefix) {
            return String(name.dropFirst(prefix.count))
        }
        return name
    }
}

/// A repository's description (`repo` → `store`).
public struct LocalRepositoryStore: Codable, Hashable, Sendable {
    public var indexUrl: String
    public var name: String
    public var badgeLabel: String?
    public var signingKey: String?
    public var website: String?
}

/// An extension a repository offers (`repo` → `extensions`).
public struct LocalAvailableExtension: Codable, Hashable, Sendable, Identifiable {
    public struct SourceEntry: Codable, Hashable, Sendable {
        public var id: String
        public var name: String
        public var lang: String
        public var baseUrl: String?
    }

    public var name: String
    public var pkg: String
    public var apkUrl: String
    public var iconUrl: String?
    public var libVersion: Double
    public var versionCode: Int
    public var versionName: String
    public var lang: String
    public var contentWarning: String?
    public var sources: [SourceEntry]
    public var family: String?

    public var isAnime: Bool {
        family == LocalExtensionFamily.anime
    }

    public var id: String {
        pkg
    }

    /// The name without the "Tachiyomi: " or "Aniyomi: " prefix.
    public var displayName: String {
        LocalExtensionFamily.strippingPrefix(name)
    }

    /// Extension lib versions the host runs (contracts/fixtures/extension-host/support-check.json): Mihon's, and
    /// Aniyomi's for anime extensions.
    public static let supportedLibVersions: Set<Double> = [1.4, 1.6]
    public static let supportedAnimeLibVersions: Set<Double> = [14, 16, 17]

    public var isSupportedLib: Bool {
        (isAnime ? Self.supportedAnimeLibVersions : Self.supportedLibVersions).contains(libVersion)
    }
}

/// A repository's answer (`repo`).
public struct LocalRepository: Codable, Hashable, Sendable {
    public var store: LocalRepositoryStore
    public var extensions: [LocalAvailableExtension]
}

/// A manga as the host writes it.
struct LocalMangaJSON: Codable {
    var url: String?
    var title: String?
    var artist: String?
    var author: String?
    var description: String?
    var genre: String?
    var status: Int?
    var thumbnailUrl: String?
    var updateStrategy: String?
    var initialized: Bool?

    init(_ manga: SManga) {
        url = manga.url
        title = manga.title
        artist = manga.artist
        author = manga.author
        description = manga.description
        genre = manga.genre
        status = manga.status.rawValue
        thumbnailUrl = manga.thumbnailURL
        updateStrategy = manga.updateStrategy == .onlyFetchOnce ? "ONLY_FETCH_ONCE" : "ALWAYS_UPDATE"
        initialized = manga.initialized
    }

    func manga(fallback: SManga? = nil) -> SManga {
        SManga(
            url: url ?? fallback?.url ?? "",
            title: title ?? fallback?.title ?? "",
            artist: artist,
            author: author,
            description: description,
            genre: genre,
            status: MangaStatus(rawValue: status ?? 0) ?? .unknown,
            thumbnailURL: thumbnailUrl,
            updateStrategy: updateStrategy == "ONLY_FETCH_ONCE" ? .onlyFetchOnce : .alwaysUpdate,
            initialized: initialized ?? false
        )
    }

    var object: [String: Any] {
        var o: [String: Any] = ["url": url ?? "", "title": title ?? ""]
        if let artist { o["artist"] = artist }
        if let author { o["author"] = author }
        if let description { o["description"] = description }
        if let genre { o["genre"] = genre }
        if let status { o["status"] = status }
        if let thumbnailUrl { o["thumbnailUrl"] = thumbnailUrl }
        if let updateStrategy { o["updateStrategy"] = updateStrategy }
        if let initialized { o["initialized"] = initialized }
        return o
    }
}

struct LocalMangasPageJSON: Codable {
    var mangas: [LocalMangaJSON]
    var hasNextPage: Bool
}

struct LocalChapterJSON: Codable {
    var url: String
    var name: String?
    var dateUpload: Int64?
    var chapterNumber: Float?
    var scanlator: String?

    var chapter: SChapter {
        SChapter(url: url, name: name ?? "", dateUpload: dateUpload ?? 0, chapterNumber: chapterNumber ?? -1, scanlator: scanlator)
    }

    static func object(_ chapter: SChapter) -> [String: Any] {
        var o: [String: Any] = [
            "url": chapter.url, "name": chapter.name, "dateUpload": chapter.dateUpload,
            "chapterNumber": Double(chapter.chapterNumber),
        ]
        if let scanlator = chapter.scanlator { o["scanlator"] = scanlator }
        return o
    }
}

struct LocalPageJSON: Codable {
    var index: Int
    var url: String?
    var imageUrl: String?
}

struct LocalImageJSON: Codable {
    var imageUrl: String?
    var contentType: String?
    var data: String
}

/// The shared extension host's `pageText` call for a novel source (Shosetsu, IReader, Tsundoku;
/// `contracts/source-shims/README.md`): `{source, page: {index, url, imageUrl}}` in, `{text}` out. HTML text goes
/// through the novel block rules, plain text becomes one `p` per blank-line block.
public enum LocalPageText {
    public static func request(source: String, index: Int, url: String = "", imageURL: String? = nil) throws -> Data {
        var page: [String: Any] = ["index": index, "url": url]
        if let imageURL, !imageURL.isEmpty {
            page["imageUrl"] = imageURL
        }
        return try JSONSerialization.data(withJSONObject: ["source": source, "page": page])
    }

    public static func text(from answer: Data) throws -> String {
        guard let object = try JSONSerialization.jsonObject(with: answer) as? [String: Any], let text = object["text"] as? String
        else { throw LocalExtensionError(code: "failed", message: "The extension host sent no text for this page") }
        return text
    }
}
