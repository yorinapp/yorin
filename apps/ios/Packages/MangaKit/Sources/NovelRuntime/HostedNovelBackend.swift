import Foundation
import SourceRuntime

/// A novel source of the shared Kotlin host (Shosetsu, IReader and Tsundoku, `"novel": true`): the same Novels
/// calls as a plugin, answered by the host's `popular`, `search`, `details`, `chapters`, `pages` and `pageText`
/// (docs/sources-everywhere.md, step 4). `NovelPlugin(hosted:)` wraps it, so Novels browses, reads and refreshes it
/// like any plugin.
public struct HostedNovelBackend: Sendable {
    public let info: LocalSourceInfo
    public let host: any LocalExtensionHost

    public init(info: LocalSourceInfo, host: any LocalExtensionHost) {
        self.info = info
        self.host = host
    }

    /// The source id Novels keeps (the host's own, which exceeds 2^53 as text).
    public var sourceID: Int64 {
        Int64(info.id) ?? 0
    }

    /// `LocalSourceInfo.legacyIds` as ids.
    public var legacyIDs: [Int64] {
        (info.legacyIds ?? []).compactMap { Int64($0) }
    }

    private struct ListJSON: Decodable {
        var mangas: [MangaJSON]
    }

    private struct MangaJSON: Decodable {
        var url: String?
        var title: String?
        var thumbnailUrl: String?
        var description: String?
        var author: String?
        var artist: String?
        var genre: String?
        var status: Int?
    }

    private struct ChapterJSON: Decodable {
        var url: String
        var name: String?
        var dateUpload: Int64?
        var chapterNumber: Double?
    }

    private struct PageJSON: Decodable {
        var index: Int
        var url: String?
        var imageUrl: String?
    }

    public func popular(page: Int) async throws -> [NovelItem] {
        try await list("popular", ["source": info.id, "page": page])
    }

    public func search(_ term: String, page: Int) async throws -> [NovelItem] {
        try await list("search", ["source": info.id, "page": page, "query": term])
    }

    /// The novel's details (the chapters come with `chapters`).
    public func details(path: String) async throws -> SourceNovel {
        let manga = ["url": path, "title": ""]
        let data = try await host.call("details", json: Self.json(["source": info.id, "manga": manga]))
        let found = try JSONDecoder().decode(MangaJSON.self, from: data)
        let list = try await chapters(path: path)
        return SourceNovel(
            path: path,
            name: found.title ?? "",
            cover: found.thumbnailUrl,
            genres: found.genre,
            summary: found.description,
            author: found.author,
            artist: found.artist,
            status: Self.status(found.status),
            rating: nil,
            chapters: list,
            totalPages: nil
        )
    }

    /// Oldest first: the host lists the newest first.
    public func chapters(path: String) async throws -> [ChapterItem] {
        let data = try await host.call("chapters", json: Self.json(["source": info.id, "manga": ["url": path, "title": ""]]))
        return try JSONDecoder().decode([ChapterJSON].self, from: data).reversed().map { chapter in
            ChapterItem(
                name: chapter.name ?? "",
                path: chapter.url,
                releaseTime: Self.releaseTime(chapter.dateUpload),
                chapterNumber: chapter.chapterNumber.flatMap { $0 >= 0 ? $0 : nil },
                page: nil
            )
        }
    }

    /// The chapter's text: every page's `pageText`, joined.
    public func chapterHTML(path: String) async throws -> String {
        let chapter: [String: Any] = ["url": path, "name": "", "dateUpload": 0, "chapterNumber": -1]
        let data = try await host.call("pages", json: Self.json(["source": info.id, "chapter": chapter]))
        let pages = try JSONDecoder().decode([PageJSON].self, from: data)
        var parts: [String] = []
        for page in pages {
            let request = try LocalPageText.request(
                source: info.id, index: page.index, url: page.url ?? "", imageURL: page.imageUrl
            )
            try parts.append(LocalPageText.text(from: await host.call("pageText", json: request)))
        }
        return parts.joined(separator: "\n")
    }

    private func list(_ method: String, _ args: [String: Any]) async throws -> [NovelItem] {
        let data = try await host.call(method, json: Self.json(args))
        return try JSONDecoder().decode(ListJSON.self, from: data).mangas.map {
            NovelItem(name: $0.title ?? "", path: $0.url ?? "", cover: $0.thumbnailUrl)
        }
    }

    static func json(_ object: [String: Any]) throws -> Data {
        try JSONSerialization.data(withJSONObject: object)
    }

    /// Mihon's numbers as the Novels status words.
    static func status(_ value: Int?) -> String {
        switch value {
        case 1: "Ongoing"
        case 2, 4: "Completed"
        case 3: "Licensed"
        case 5: "Cancelled"
        case 6: "On Hiatus"
        default: "Unknown"
        }
    }

    static func releaseTime(_ millis: Int64?) -> String? {
        guard let millis, millis > 0 else { return nil }
        return ISO8601DateFormatter().string(from: Date(timeIntervalSince1970: Double(millis) / 1000))
    }
}
