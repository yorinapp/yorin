import AixRuntime
import Foundation
import MangaCore

/// MangaKit's models as the Dart side's JSON (`SourceManga.fromJson`, `SourceChapter.fromJson`, `ReaderPage.fromJson`
/// and the filter sheet's `{type, name, values, state}`), and back.
enum AixJSON {
    // MARK: Lists and installed sources

    /// A list entry as `index.min.json` has it, plus its package and icon addresses resolved against the list.
    static func entry(_ entry: AixSourceList.Entry, list: URL) -> [String: Any] {
        var json = ((try? JSONEncoder().encode(entry))
            .flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }) ?? [:]
        json["packageUrl"] = entry.packageURL(in: list)?.absoluteString ?? NSNull()
        json["iconUrl"] = entry.iconURL(in: list)?.absoluteString ?? NSNull()
        json["lang"] = entry.lang
        json["nsfw"] = entry.isNSFW
        return json
    }

    static func installed(_ installed: AixSourceManager.Installed) -> [String: Any] {
        let source = installed.source
        return [
            "id": installed.entry.id,
            "appId": NSNumber(value: source.id),
            "name": source.name,
            "lang": source.lang,
            "languages": source.languages,
            "version": source.version,
            "iconUrl": source.iconURL?.absoluteString ?? NSNull(),
            "nsfw": source.isNSFW,
            "baseUrl": source.baseURL.isEmpty ? NSNull() : source.baseURL,
            "supportsLatest": source.supportsLatest,
            "list": installed.list?.absoluteString ?? NSNull(),
        ]
    }

    // MARK: Manga, chapters, pages

    static func mangas(_ page: MangaPage) -> [String: Any] {
        ["mangas": page.mangas.map { manga($0) }, "hasNextPage": page.hasNextPage]
    }

    static func manga(_ manga: SManga) -> [String: Any] {
        [
            "url": manga.url,
            "title": manga.title,
            "thumbnailUrl": manga.thumbnailURL ?? NSNull(),
            "author": manga.author ?? NSNull(),
            "artist": manga.artist ?? NSNull(),
            "description": manga.description ?? NSNull(),
            "genres": manga.genres,
            "status": manga.status.rawValue,
            "initialized": manga.initialized,
        ]
    }

    static func manga(from value: Any?) throws -> SManga {
        guard let json = value as? [String: Any], let url = json["url"] as? String else {
            throw AixHostFailure.invalid("manga")
        }
        let genres: String? = switch json["genres"] ?? json["genre"] {
        case let list as [String]: list.isEmpty ? nil : list.joined(separator: ", ")
        case let text as String: text
        default: nil
        }
        return SManga(
            url: url,
            title: json["title"] as? String ?? "",
            artist: json["artist"] as? String,
            author: json["author"] as? String,
            description: json["description"] as? String,
            genre: genres,
            status: MangaStatus(rawValue: (json["status"] as? NSNumber)?.intValue ?? 0) ?? .unknown,
            thumbnailURL: json["thumbnailUrl"] as? String,
            initialized: json["initialized"] as? Bool ?? false
        )
    }

    static func chapter(_ chapter: SChapter) -> [String: Any] {
        [
            "url": chapter.url,
            "name": chapter.name,
            "dateUpload": NSNumber(value: chapter.dateUpload),
            "chapterNumber": Double(chapter.chapterNumber),
            "scanlator": chapter.scanlator ?? NSNull(),
        ]
    }

    static func chapter(from value: Any?) throws -> SChapter {
        guard let json = value as? [String: Any], let url = json["url"] as? String else {
            throw AixHostFailure.invalid("chapter")
        }
        return SChapter(
            url: url,
            name: json["name"] as? String ?? "",
            dateUpload: (json["dateUpload"] as? NSNumber)?.int64Value ?? 0,
            chapterNumber: (json["chapterNumber"] as? NSNumber)?.floatValue ?? -1,
            scanlator: json["scanlator"] as? String
        )
    }

    static func readerPage(_ page: Page) -> [String: Any] {
        ["index": page.index, "url": page.url, "imageUrl": page.imageURL ?? NSNull()]
    }

    static func page(from value: Any?) throws -> Page {
        guard let json = value as? [String: Any] else { throw AixHostFailure.invalid("page") }
        return Page(
            index: (json["index"] as? NSNumber)?.intValue ?? 0,
            url: json["url"] as? String ?? "",
            imageURL: json["imageUrl"] as? String
        )
    }

    // MARK: Filters

    static func filter(_ filter: Filter) -> [String: Any] {
        switch filter {
        case let .header(name):
            return ["type": "Header", "name": name]
        case let .separator(name):
            return ["type": "Separator", "name": name]
        case let .select(name, options, state):
            return ["type": "Select", "name": name, "values": options, "state": state]
        case let .text(name, state):
            return ["type": "Text", "name": name, "state": state]
        case let .checkBox(name, state):
            return ["type": "CheckBox", "name": name, "state": state]
        case let .triState(name, state):
            return ["type": "TriState", "name": name, "state": state.rawValue]
        case let .group(name, filters):
            return ["type": "Group", "name": name, "state": filters.map { Self.filter($0) }]
        case let .sort(name, options, selection):
            let state: Any = selection.map { ["index": $0.index, "ascending": $0.ascending] } ?? NSNull()
            return ["type": "Sort", "name": name, "values": options, "state": state]
        }
    }

    /// The edited filters, in the order `loadFilterList` gave them (`AixFilters.values(for:)` pairs by position).
    static func filters(from list: [Any]) -> [Filter] {
        list.compactMap { $0 as? [String: Any] }.map { filter(from: $0) }
    }

    static func filter(from json: [String: Any]) -> Filter {
        let name = json["name"] as? String ?? ""
        let values = (json["values"] as? [Any])?.map { "\($0)" } ?? []
        let state = json["state"]
        switch (json["type"] as? String ?? "").lowercased() {
        case "header":
            return .header(name)
        case "separator":
            return .separator(name)
        case "select":
            return .select(name: name, options: values, state: (state as? NSNumber)?.intValue ?? 0)
        case "text":
            return .text(name: name, state: state as? String ?? "")
        case "checkbox":
            return .checkBox(name: name, state: state as? Bool ?? false)
        case "tristate":
            let raw = (state as? NSNumber)?.intValue ?? 0
            return .triState(name: name, state: Filter.TriState(rawValue: raw) ?? .ignore)
        case "group":
            return .group(name: name, filters: filters(from: state as? [Any] ?? []))
        case "sort":
            let selection = (state as? [String: Any]).flatMap { sort -> Filter.SortSelection? in
                guard let index = (sort["index"] as? NSNumber)?.intValue else { return nil }
                return Filter.SortSelection(index: index, ascending: sort["ascending"] as? Bool ?? false)
            }
            return .sort(name: name, options: values, selection: selection)
        default:
            return .header(name)
        }
    }
}
