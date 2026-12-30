import AixRuntime
import CryptoKit
import Foundation
import MangaCore
import SourceRuntime

/// Answers the `yorin/aix` calls with MangaKit's `AixSourceManager`, the same manager the native iOS app uses
/// (`AppModel.aidoku`): its folder (`Application Support/AidokuSources`), its list client, its install checks and its
/// `AixSource` adapter. This file only turns JSON into those calls and their answers back into JSON.
actor AixHost {
    private var manager: AixSourceManager?

    /// The manager, with the installed sources loaded on first use (iOS `AppModel.loadInstalled`).
    private func sources() async throws -> AixSourceManager {
        if let manager { return manager }
        let created = try AixSourceManager(directory: AixSourceManager.defaultDirectory())
        await created.loadInstalled()
        manager = created
        return created
    }

    /// The answer to one call as a JSON string: `{"result": …}` or `{"error": {"code", "message"}}`.
    /// [progress] gets an install's download progress, keyed by the call's `progressId`.
    func answer(
        method: String,
        json: String,
        progress: @escaping @Sendable (String, Double) -> Void = { _, _ in }
    ) async -> String {
        do {
            let args = (try JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any]) ?? [:]
            let result = try await run(method, args, progress: progress)
            return Self.encode(["result": result ?? NSNull()])
        } catch let failure as AixHostFailure {
            return Self.error(failure.code, failure.message)
        } catch let error as URLError {
            return Self.error("network", error.localizedDescription)
        } catch let error as HTTPError {
            return Self.error("http", error.localizedDescription)
        } catch let error as SourceError {
            if case .unsupported = error { return Self.error("unsupported", error.localizedDescription) }
            return Self.error("failed", error.localizedDescription)
        } catch let error as AixSourceList.Failure {
            return Self.error("invalid", error.localizedDescription)
        } catch {
            return Self.error("failed", error.localizedDescription)
        }
    }

    private func run(
        _ method: String,
        _ args: [String: Any],
        progress: @escaping @Sendable (String, Double) -> Void
    ) async throws -> Any? {
        switch method {
        case "fetchList":
            let url = try Self.url(args["url"])
            let list = try await sources().fetchList(url, reload: args["reload"] as? Bool ?? false)
            let json: [String: Any] = [
                "url": list.url.absoluteString,
                "name": list.name,
                "sources": list.sources.map { AixJSON.entry($0, list: list.url) },
            ]
            return json
        case "install":
            guard let entryJSON = args["entry"] as? [String: Any] else { throw AixHostFailure.invalid("entry") }
            let entry = try JSONDecoder().decode(
                AixSourceList.Entry.self,
                from: JSONSerialization.data(withJSONObject: entryJSON)
            )
            let list = try (args["list"] as? String).map { try Self.url($0) } ?? Self.url(entry.downloadURL)
            let report: (@Sendable (Double) -> Void)? = (args["progressId"] as? String).map { id in
                { fraction in progress(id, fraction) }
            }
            let installed = try await sources().install(entry, from: list, progress: report)
            return AixJSON.installed(installed)
        case "uninstall":
            guard let id = args["id"] as? String, !id.isEmpty else { throw AixHostFailure.invalid("id") }
            try await sources().uninstall(id: id)
            return nil
        case "installed":
            let manager = try await sources()
            let installed = await manager.installedSources().map { AixJSON.installed($0) }
            let broken = await manager.brokenSources().map { ["id": $0.id, "reason": $0.reason] }
            let json: [String: Any] = ["installed": installed, "broken": broken]
            return json
        default:
            return try await runSource(method, args)
        }
    }

    private func runSource(_ method: String, _ args: [String: Any]) async throws -> Any? {
        let source = try await source(args["source"])
        let page = (args["page"] as? NSNumber)?.intValue ?? 1
        switch method {
        case "popular":
            return try await AixJSON.mangas(source.popular(page: page))
        case "latest":
            return try await AixJSON.mangas(source.latest(page: page))
        case "search":
            let query = args["query"] as? String ?? ""
            let filters = (args["filters"] as? [Any]).map(AixJSON.filters(from:)) ?? []
            return try await AixJSON.mangas(source.search(page: page, query: query, filters: filters))
        case "filters":
            return try await source.loadFilterList().map { AixJSON.filter($0) }
        case "details":
            let manga = try AixJSON.manga(from: args["manga"])
            return try await AixJSON.manga(source.details(manga))
        case "chapters":
            let manga = try AixJSON.manga(from: args["manga"])
            return try await source.chapters(manga).map { AixJSON.chapter($0) }
        case "pages":
            let chapter = try AixJSON.chapter(from: args["chapter"])
            return try await source.pages(chapter).map { AixJSON.readerPage($0) }
        case "image":
            let page = try AixJSON.page(from: args["page"])
            let data = try await source.fetchImage(page)
            let path = try Self.store(data, source: source, page: page)
            return ["path": path]
        case "imageRequest":
            let page = try AixJSON.page(from: args["page"])
            let request = try await source.imageRequest(page)
            let json: [String: Any] = [
                "url": request.url?.absoluteString ?? NSNull(),
                "headers": request.allHTTPHeaderFields ?? [:],
            ]
            return json
        case "listings":
            // iOS `BrowseSourceModel.loadListings`: the source's own listings ("Hot", "Completed"…).
            return try await source.listings().map { ["id": $0.id, "name": $0.name] }
        case "listing":
            // iOS `BrowseSourceModel.aidokuListing`: one of those listings, a page at a time.
            let id = args["id"] as? String ?? ""
            guard let listing = try await source.listings().first(where: { $0.id == id }) else {
                throw SourceError.unsupported("This listing")
            }
            return try await AixJSON.mangas(source.mangaList(listing, page: page))
        case "preferences":
            // iOS `SourceSettingsView`: the settings the source declares, with their current values, in the JS
            // sources' shape (`type`, `key`, `title`, `summary`, `default`, `entries`) plus `value`.
            return source.preferenceDefinitions.map { Self.preference($0, store: source.preferences) }
        case "setPreference":
            guard let key = args["key"] as? String, !key.isEmpty else { throw AixHostFailure.invalid("key") }
            let raw = args["value"]
            if let number = raw as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() {
                source.preferences.set(number.boolValue, for: key)
            } else if let text = raw as? String {
                source.preferences.set(text, for: key)
            } else if let list = raw as? [Any] {
                source.preferences.set(Set(list.compactMap { $0 as? String }), for: key)
            } else {
                source.preferences.removeValue(for: key)
            }
            return nil
        default:
            throw AixHostFailure(code: "unknownMethod", message: "Unknown Aidoku call \(method)")
        }
    }

    private func source(_ value: Any?) async throws -> AixSource {
        guard let id = (value as? NSNumber)?.int64Value else { throw AixHostFailure.invalid("source") }
        guard let source = try await sources().source(id: id) else {
            throw AixHostFailure(code: "unknownSource", message: "That Aidoku source is not installed")
        }
        return source
    }

    // MARK: Helpers

    private static func preference(_ definition: SourcePreference, store: SourcePreferences) -> [String: Any] {
        func entries(_ list: [SourcePreference.Entry]) -> [[String: String]] {
            list.map { ["title": $0.title, "value": $0.value] }
        }
        let value: Any = switch store.value(of: definition) {
        case let .bool(on): on
        case let .string(text): text
        case let .stringSet(set): set.sorted()
        }
        return switch definition {
        case let .toggle(key, title, summary, defaultValue):
            ["type": "toggle", "key": key, "title": title, "summary": summary, "default": defaultValue, "value": value]
        case let .list(key, title, list, defaultValue):
            ["type": "list", "key": key, "title": title, "entries": entries(list), "default": defaultValue, "value": value]
        case let .multiSelect(key, title, summary, list, defaultValue):
            [
                "type": "multiselect", "key": key, "title": title, "summary": summary, "entries": entries(list),
                "default": defaultValue.sorted(), "value": value,
            ]
        case let .text(key, title, summary, defaultValue):
            ["type": "text", "key": key, "title": title, "summary": summary, "default": defaultValue, "value": value]
        }
    }

    private static func url(_ value: Any?) throws -> URL {
        guard let text = value as? String, let url = URL(string: text), url.scheme != nil else {
            throw AixHostFailure.invalid("url")
        }
        return url
    }

    /// A page image, written to `Caches/yorin-aix-pages/<hash>` so the reader loads it from disk.
    private static func store(_ data: Data, source: AixSource, page: Page) throws -> String {
        let folder = try FileManager.default
            .url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("yorin-aix-pages", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let key = "\(source.id)\n\(page.url)\n\(page.imageURL ?? "")\n\(page.index)"
        let name = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        let file = folder.appendingPathComponent(name)
        try data.write(to: file, options: .atomic)
        return file.path
    }

    private static func encode(_ object: [String: Any]) -> String {
        guard JSONSerialization.isValidJSONObject(object),
              let data = try? JSONSerialization.data(withJSONObject: object),
              let text = String(data: data, encoding: .utf8)
        else { return error("failed", "The Aidoku source gave an answer that is not JSON") }
        return text
    }

    private static func error(_ code: String, _ message: String) -> String {
        encode(["error": ["code": code, "message": message]])
    }
}

struct AixHostFailure: Error {
    let code: String
    let message: String

    static func invalid(_ field: String) -> AixHostFailure {
        AixHostFailure(code: "invalid", message: "Missing or invalid \(field)")
    }
}
