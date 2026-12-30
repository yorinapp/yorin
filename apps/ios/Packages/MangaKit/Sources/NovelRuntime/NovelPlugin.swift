import Foundation
import NovelCore

/// A loaded LNReader plugin: one JavaScriptCore context, typed calls, 60 s per call.
public final class NovelPlugin: Sendable {
    /// The limit of one call (host contract: "the 60 s limit per call is the host's").
    public static let callTimeout: Duration = .seconds(60)

    public let description: NovelPluginDescription
    private let context: NovelJSContext?
    private let hosted: HostedNovelBackend?
    private let timeout: Duration
    public let sourceID: Int64

    /// Loads `source` (a compiled plugin bundle) into a new context and reads `describe()`.
    public init(
        source: String,
        pluginID: String,
        transport: any NovelHTTPTransport = HTTPClientNovelTransport(),
        storage: any NovelPluginStorage = UserDefaultsNovelPluginStorage(),
        timeout: Duration = NovelPlugin.callTimeout
    ) throws {
        let context = try NovelJSContext(source: source, pluginID: pluginID, transport: transport, storage: storage)
        self.context = context
        hosted = nil
        self.timeout = timeout
        let json = try context.describe()
        if let error = NovelJSContext.error(in: json) {
            throw NovelRuntimeError.load((error as? NovelRuntimeError)?.errorDescription ?? "\(error)")
        }
        do {
            description = try JSONDecoder().decode(NovelPluginDescription.self, from: Data(json.utf8))
        } catch {
            throw NovelRuntimeError.load("describe() returned unexpected data")
        }
        sourceID = NovelIDs.lnreaderSourceID(pluginID: description.id)
    }

    /// A novel source of the shared extension host (Shosetsu, IReader, Tsundoku): Novels calls the host instead of a
    /// script. Filters, paged chapter lists and book files are not offered.
    public init(hosted: HostedNovelBackend, timeout: Duration = NovelPlugin.callTimeout) throws {
        context = nil
        self.hosted = hosted
        self.timeout = timeout
        sourceID = hosted.sourceID
        let json = try JSONSerialization.data(withJSONObject: [
            "id": hosted.info.id, "name": hosted.info.name, "site": hosted.info.baseUrl ?? "",
        ])
        description = try JSONDecoder().decode(NovelPluginDescription.self, from: json)
    }

    deinit {
        context?.dispose()
    }

    // MARK: Typed calls

    /// `showLatestNovels` and `filters` (`{key: {type, value}}`) are left out when default.
    public func popularNovels(
        page: Int,
        showLatest: Bool = false,
        filters: [String: NovelFilterValue] = [:]
    ) async throws -> [NovelItem] {
        if let hosted {
            return try await hosted.popular(page: page)
        }
        var options: [String: NovelJSON] = [:]
        if showLatest {
            options["showLatestNovels"] = .bool(true)
        }
        if !filters.isEmpty {
            options["filters"] = try JSONDecoder().decode(NovelJSON.self, from: JSONEncoder().encode(filters))
        }
        return try await call("popularNovels", [.number(Double(page)), .object(options)])
    }

    public func searchNovels(_ term: String, page: Int) async throws -> [NovelItem] {
        if let hosted {
            return try await hosted.search(term, page: page)
        }
        return try await call("searchNovels", [.string(term), .number(Double(page))])
    }

    public func parseNovel(path: String) async throws -> SourceNovel {
        if let hosted {
            return try await hosted.details(path: path)
        }
        return try await call("parseNovel", [.string(path)])
    }

    /// One page of chapters of a paged plugin (`pages` start at "1").
    public func parsePage(path: String, page: String) async throws -> SourcePage {
        if hosted != nil {
            return SourcePage(chapters: [])
        }
        return try await call("parsePage", [.string(path), .string(page)])
    }

    /// The chapter's HTML.
    public func parseChapter(path: String) async throws -> String {
        if let hosted {
            return try await hosted.chapterHTML(path: path)
        }
        return try await call("parseChapter", [.string(path)])
    }

    public func filterSuggestions(filterKey: String, query: String) async throws -> [NovelFilterOption] {
        return try await call("getFilterSuggestions", [.string(filterKey), .string(query)])
    }

    /// The plugin's own `resolveUrl`, else `site/path`.
    public func resolveURL(path: String, isNovel: Bool = false) async throws -> String {
        if hosted != nil {
            return path
        }
        return try await call("resolveUrl", [.string(path), .bool(isNovel)])
    }

    /// The whole-novel files the plugin offers for `path` (a plugin without `getBookFiles` throws a `plugin` error).
    public func bookFiles(path: String) async throws -> [NovelBookFile] {
        return try await call("getBookFiles", [.string(path)])
    }

    /// Turns a listed candidate into the file's own address, right before a download, never cached (a plugin without
    /// `resolveBookFile` throws a `plugin` error).
    /// `progress` receives the plugin's `reportProgress` updates while this call runs; cancelling the calling task
    /// stops the call, its timers and its updates.
    public func resolveBookFile(
        _ candidate: NovelBookFile,
        novelPath: String,
        progress: (@Sendable (NovelResolveProgress) -> Void)? = nil
    ) async throws -> NovelBookFile {
        let entry = try JSONDecoder().decode(NovelJSON.self, from: JSONEncoder().encode(candidate))
        return try await call("resolveBookFile", [entry, .string(novelPath)], progress: progress)
    }

    // MARK: Raw calls

    /// `invoke(method, argsJSON)`: the reply JSON as the runtime wrote it. A failure reply is returned as is.
    public func invokeRaw(
        _ method: String,
        argumentsJSON: String,
        progress: (@Sendable (NovelResolveProgress) -> Void)? = nil
    ) async throws -> String {
        guard let context else {
            throw NovelRuntimeError.plugin("This source of the extension host has no script to call")
        }
        let timeout = timeout
        return try await withThrowingTaskGroup(of: String.self) { group in
            group.addTask { try await context.invoke(method, argumentsJSON: argumentsJSON, progress: progress) }
            group.addTask {
                try await Task.sleep(for: timeout)
                throw NovelRuntimeError.timeout(method: method, seconds: Double(timeout.components.seconds))
            }
            defer { group.cancelAll() }
            guard let first = try await group.next() else {
                throw NovelRuntimeError.timeout(method: method, seconds: Double(timeout.components.seconds))
            }
            return first
        }
    }

    private func call<Value: Decodable>(
        _ method: String,
        _ arguments: [NovelJSON],
        progress: (@Sendable (NovelResolveProgress) -> Void)? = nil
    ) async throws -> Value {
        let argumentsJSON = try String(bytes: JSONEncoder().encode(arguments), encoding: .utf8) ?? "[]"
        let reply = try await invokeRaw(method, argumentsJSON: argumentsJSON, progress: progress)
        if let error = NovelJSContext.error(in: reply) {
            throw error
        }
        do {
            // Fragments (a bare string) are valid replies; wrap them so one decoder handles every shape.
            return try JSONDecoder().decode(Value.self, from: Data(reply.utf8))
        } catch {
            throw NovelRuntimeError.invalidResult(method: method, reason: "\(error)")
        }
    }
}
