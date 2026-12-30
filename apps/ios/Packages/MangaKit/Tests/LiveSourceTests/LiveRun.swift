import AixRuntime
import ExtensionRuntime
import Foundation
import MangaCore
import MangaData
import MediaRuntime
import NovelRuntime
import SourceRuntime

/// One repository: resolve, pick, install into a temporary store, list, details, chapters, pages, first image.
struct LiveRun: Sendable {
    let format: String
    /// Source ids or names not worth a try (trackers, personal servers), from `YORIN_LIVE_AVOID`.
    static let avoid = Set(
        (ProcessInfo.processInfo.environment["YORIN_LIVE_AVOID"] ?? "").split(separator: ",").map(String.init)
    )
    /// Sources tried before the repository is given up.
    static let attempts = Int(ProcessInfo.processInfo.environment["YORIN_LIVE_ATTEMPTS"] ?? "") ?? 3

    private func temporary() -> URL {
        FileManager.default.temporaryDirectory.appendingPathComponent("live-\(UUID().uuidString)")
    }

    private func environment() -> SourceEnvironment {
        SourceEnvironment(
            cookieStorage: .shared,
            defaults: UserDefaults(suiteName: "live-\(UUID().uuidString)") ?? .standard,
            secrets: MemorySecrets()
        )
    }

    func run(_ link: String) async throws -> String {
        let target = try await step("resolve", seconds: 90) { await LiveResolve.resolve(link) }
        switch target {
        case let .message(message):
            throw StepFailure("resolve", message)
        case let .format(name, address, body):
            if name == "hayase" {
                return try await hayase(address: address, body: body)
            }
            if name == "ireader" {
                throw StepFailure("resolve", "resolved as IReader (runs elsewhere)")
            }
            return try await shim(name, address: address, body: body)
        case let .kind(kind, address):
            guard let address else { throw StepFailure("resolve", "no address for \(kind)") }
            switch kind {
            case .aidokuList: return try await aidoku(address)
            case .novelRepo: return try await novel(address)
            case .mangaRepo: return try await yorinJS(address)
            default: throw StepFailure("resolve", "resolved as \(kind) at \(address.lastPathComponent)")
            }
        }
    }

    // MARK: Picking

    /// English first, then language-neutral; `others` only when there is neither.
    private func pick<T>(_ items: [T], lang: (T) -> String, nsfw: (T) -> Bool, runnable: (T) -> Bool) throws -> [T] {
        let usable = items.filter { runnable($0) && !nsfw($0) }
        let english = usable.filter { lang($0).hasPrefix("en") }
        let neutral = usable.filter { ["all", "multi", ""].contains(lang($0)) }
        let chosen = (english + neutral).isEmpty ? usable : english + neutral
        guard !chosen.isEmpty else {
            throw StepFailure("pick", "no runnable non-NSFW source among \(items.count)")
        }
        // Spread over the list, so three tries are not three siblings of one engine.
        let step = max(chosen.count / Self.attempts, 1)
        return (0 ..< min(Self.attempts, chosen.count)).map { chosen[$0 * step] }
    }

    /// Tries each candidate until one reads; the first failure that is not a site check is the repository's line.
    private func first<T: Sendable>(
        _ candidates: [T], name: (T) -> String, _ body: (T) async throws -> String
    ) async throws -> String {
        var failures: [StepFailure] = []
        for candidate in candidates {
            do {
                let detail = try await body(candidate)
                emit("TRY", format, name(candidate), "OK", detail)
                return "\(name(candidate)): \(detail)"
            } catch let failure as StepFailure {
                emit("TRY", format, name(candidate), "\(failure.step):\(failure.verdict)", failure.message)
                failures.append(failure)
            }
        }
        throw failures.first { $0.verdict == "error" } ?? failures[0]
    }

    // MARK: Manga

    private func read(_ source: any Source) async throws -> String {
        var mangas: [SManga] = []
        var listError: StepFailure?
        var lists: [(String, @Sendable () async throws -> MangaPage)] = [(
            "popular",
            { try await source.popular(page: 1) }
        )]
        if source.supportsLatest {
            lists.append(("latest", { try await source.latest(page: 1) }))
        }
        for query in ["one", "love"] {
            lists.append(("search", { try await source.search(page: 1, query: query, filters: []) }))
        }
        var listedBy = ""
        for (name, call) in lists {
            do {
                mangas = try await step(name) { try await call().mangas }
                if !mangas.isEmpty {
                    listedBy = name; break
                }
            } catch let failure as StepFailure {
                listError = listError ?? failure
                if failure.verdict == "challenge" {
                    break
                }
            }
        }
        if mangas.isEmpty {
            throw listError ?? StepFailure("list", "popular, latest and search are all empty")
        }

        var chapters: [SChapter] = []
        var detailError: StepFailure?
        for manga in mangas.prefix(4) {
            do {
                let update = try await step("chapters") {
                    try await source.mangaUpdate(manga, chapters: [], fetchDetails: true, fetchChapters: true)
                }
                chapters = update.chapters
                if !chapters.isEmpty {
                    break
                }
            } catch let failure as StepFailure {
                detailError = detailError ?? failure
                if failure.verdict == "challenge" {
                    break
                }
            }
        }
        if chapters.isEmpty {
            throw detailError ?? StepFailure("chapters", "no chapters for the first titles of \(listedBy)")
        }

        var pageError: StepFailure?
        var tried: [SChapter] = []
        if let oldest = chapters.last {
            tried.append(oldest)
        }
        if chapters.count > 1 {
            tried.append(chapters[0])
        }
        if chapters.count > 2 {
            tried.append(chapters[chapters.count / 2])
        }
        for chapter in tried {
            do {
                let pages = try await step("pages") { try await source.pages(chapter) }
                guard let page = pages.first else { throw StepFailure("pages", "no pages") }
                let data = try await step("image") { try await source.fetchImage(page) }
                guard let kind = LiveNet.imageKind(data) else {
                    let head = String(decoding: data.prefix(80), as: UTF8.self)
                    throw StepFailure("image", "not an image (\(data.count) bytes: \(head))")
                }
                return "\(listedBy), \(chapters.count) chapters, \(pages.count) pages, \(kind)"
            } catch let failure as StepFailure {
                pageError = pageError ?? failure
                if failure.verdict == "challenge" {
                    break
                }
            }
        }
        throw pageError ?? StepFailure("pages", "no chapter to open")
    }

    private func aidoku(_ address: URL) async throws -> String {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = AixSourceManager(directory: directory, environment: environment())
        let list = try await step("index") { try await manager.fetchList(address, reload: true) }
        let entries = try pick(
            list.sources,
            lang: { $0.languages.contains("en") ? "en" : $0.languages.contains("multi") ? "multi" : $0.lang },
            nsfw: { $0.isNSFW }, runnable: { _ in true }
        )
        return try await first(entries, name: \.name) { entry in
            let installed = try await step("install", seconds: 90) { try await manager.install(entry, from: address) }
            return try await read(installed.source)
        }
    }

    private func yorinJS(_ address: URL) async throws -> String {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = ExtensionManager(directory: directory, environment: environment())
        let index = try await step("index") { try await manager.fetchIndex(from: address, reload: true) }
        let entries = try pick(index, lang: { $0.lang }, nsfw: { $0.nsfw }, runnable: { _ in true })
        return try await first(entries, name: \.name) { entry in
            let installed = try await step("install") { try await manager.install(entry, from: address) }
            guard let source = installed.sources.first(where: { $0.lang == "en" }) ?? installed.sources.first else {
                throw StepFailure("install", "the extension defines no source")
            }
            return try await read(source)
        }
    }

    private func shim(_ name: String, address: URL, body: String) async throws -> String {
        guard let shim = ShimFormat(rawValue: name) else { throw StepFailure("resolve", "unknown shim \(name)") }
        let repository = try await step("index") { try ShimRepositoryReader.parse(shim, body: body, url: address) }
        let manga = repository.entries.filter { $0.seanimeKind == nil || $0.seanimeKind == "manga" }
        if manga.isEmpty, shim == .seanime {
            let kinds = Set(repository.entries.compactMap(\.seanimeKind)).sorted().joined(separator: ",")
            throw StepFailure("pick", "no manga provider (kinds: \(kinds))")
        }
        // Suwatte's "mature" rating covers whole general-manga repositories.
        let onlyMature = shim == .suwatte && manga.allSatisfy { $0.nsfw || !$0.supported }
        let entries = try pick(
            manga, lang: { $0.lang }, nsfw: { $0.nsfw && !onlyMature },
            runnable: { $0.supported && !Self.avoid.contains($0.name) }
        )
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = ExtensionManager(directory: directory, environment: environment())
        return try await first(entries, name: \.name) { entry in
            let installed = try await step("install", seconds: 90) { try await manager.installShimSource(entry) }
            guard let source = installed.sources.first(where: { $0.lang == "en" }) ?? installed.sources.first else {
                throw StepFailure("install", "the source defines nothing")
            }
            return try await read(source)
        }
    }

    // MARK: Novels

    private func novel(_ address: URL) async throws -> String {
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let database = try AppDatabase.inMemory()
        let manager = NovelSourceManager(database: database, store: NovelPluginStore(directory: directory))
        let index = try await step("index") { try await manager.addRepository(address) }
        let entries = try pick(
            index.entries, lang: { $0.lang.lowercased().hasPrefix("en") ? "en" : $0.lang },
            nsfw: { _ in false }, runnable: { _ in true }
        )
        return try await first(entries, name: \.name) { entry in
            let record = try await step("install") { try await manager.install(entry) }
            let plugin = try await step("install") { try await manager.plugin(sourceID: record.id) }
            var novels = try await step("popular") { try await plugin.popularNovels(page: 1) }
            if novels.isEmpty {
                novels = try await step("search") { try await plugin.searchNovels("the", page: 1) }
            }
            guard let item = novels.first else { throw StepFailure("list", "popular and search are empty") }
            let novel = try await step("details") { try await plugin.parseNovel(path: item.path) }
            var chapters = novel.chapters ?? []
            if chapters.isEmpty, (novel.totalPages ?? 0) > 0 {
                chapters = try await step("chapters") { try await plugin.parsePage(path: item.path, page: "1").chapters
                }
            }
            guard let chapter = chapters.first else { throw StepFailure("chapters", "no chapters") }
            let html = try await step("text") { try await plugin.parseChapter(path: chapter.path) }
            let text = html.replacingOccurrences(of: "<[^>]+>", with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.count > 100 else { throw StepFailure("text", "chapter text is \(text.count) characters") }
            return "\(chapters.count) chapters, \(text.count) characters"
        }
    }

    // MARK: Hayase

    private func hayase(address: URL, body: String) async throws -> String {
        let manifest = try await step("index") { try await HayaseManifestReader.parse(body, url: address) }
        if address.path.lowercased().contains("hentai") {
            throw StepFailure("pick", "NSFW manifest")
        }
        let entries = try pick(
            manifest.entries.filter { $0.kind == .torrent }, lang: { _ in "en" }, nsfw: { _ in false },
            runnable: { $0.supported }
        )
        let directory = temporary()
        defer { try? FileManager.default.removeItem(at: directory) }
        let manager = HayaseManager(directory: directory)
        // Frieren: Beyond Journey's End, a finished show every index carries.
        let query = HayaseQuery(
            anilistID: 154_587,
            titles: ["Sousou no Frieren", "Frieren"],
            episode: 1,
            episodeCount: 28
        )
        return try await first(entries, name: \.name) { entry in
            _ = try await step("install", seconds: 90) { try await manager.install(entry, from: address) }
            let result = try await step("offers", seconds: 90) { await manager.offers(for: query) }
            for installed in await manager.installed() {
                try? await manager.uninstall(installed.id)
            }
            let count = result.offers.torrents.count + result.offers.direct.count
            guard count > 0 else {
                throw StepFailure("offers", result.problems.first ?? "no offers")
            }
            return "\(count) offers"
        }
    }
}

private final class MemorySecrets: ShimSecretStore, @unchecked Sendable {
    private let lock = NSLock()
    private var values: [String: String] = [:]

    func value(source: Int64, key: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return values["\(source)|\(key)"]
    }

    func setValue(_ value: String?, source: Int64, key: String) {
        lock.lock()
        defer { lock.unlock() }
        values["\(source)|\(key)"] = value
    }

    func removeAll(source: Int64) {
        lock.lock()
        defer { lock.unlock() }
        values = values.filter { !$0.key.hasPrefix("\(source)|") }
    }
}
