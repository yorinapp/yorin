import Foundation
import MangaCore
import SourceRuntime

/// A source that lives in a JavaScript extension. To the rest of the app it is an ordinary
/// `Source`; every call goes to the script through its `ExtensionContext`.
public struct JSSource: ConfigurableSource {
    public let id: Int64
    public let name: String
    public let lang: String
    public let baseURL: String
    public let supportsLatest: Bool
    public let preferenceDefinitions: [SourcePreference]
    /// The script unscrambles this source's images.
    let hasImageTransform: Bool
    /// The shim format this source runs through, or nil for a Yorin JS extension.
    public let shim: ShimFormat?
    /// The source offers a settings form (`getSettingsForm`).
    public let hasSettingsForm: Bool
    /// A Cloudflare error can be passed in a WebView step (`getCloudflareRequest`).
    public let hasCloudflareStep: Bool
    /// The version the source's own repository gave it.
    public let sourceVersion: String?
    public let isNSFW: Bool
    /// Package of the extension this source comes from.
    public let pkg: String
    /// The extension's icon: the copy saved on install, else the repository's, else nil.
    public private(set) var iconURL: URL?

    let context: ExtensionContext
    let index: Int
    /// Title pages the source reported while this app ran (`web_url`), by the title's url.
    private let webLinks = WebLinks()

    init(context: ExtensionContext, source: ExtensionContext.LoadedSource, pkg: String, iconURL: URL? = nil) {
        self.context = context
        index = source.index
        id = source.id
        name = source.info.name
        lang = source.info.lang
        baseURL = source.info.baseUrl
        supportsLatest = source.info.supportsLatest
        preferenceDefinitions = source.info.preferences.compactMap(\.model)
        hasImageTransform = source.info.hasImageTransform ?? false
        shim = source.info.shim.flatMap(ShimFormat.init(rawValue:))
        hasSettingsForm = source.info.settingsForm ?? false
        hasCloudflareStep = source.info.cloudflare ?? false
        sourceVersion = source.info.version
        isNSFW = source.info.nsfw ?? false
        self.pkg = pkg
        self.iconURL = iconURL
    }

    /// Every source an extension context defines.
    public static func sources(in context: ExtensionContext, pkg: String, iconURL: URL? = nil) -> [JSSource] {
        context.sources.map { JSSource(context: context, source: $0, pkg: pkg, iconURL: iconURL) }
    }

    /// The same source with a different icon, after the icon was downloaded.
    func withIcon(_ url: URL?) -> JSSource {
        var copy = self
        copy.iconURL = url
        return copy
    }

    public var preferences: SourcePreferences {
        context.environment.preferences(for: id)
    }

    public func webURL(forMangaURL url: String) -> String? {
        webLinks.get(url)
    }

    // MARK: Shim settings and Cloudflare

    /// The settings form (`getSettingsForm`); empty when the source has none.
    public func settingsForm() async throws -> ShimForm {
        guard hasSettingsForm else { return .empty }
        return try await context.invoke("getSettingsForm", source: index, arguments: [], as: ShimForm.self)
    }

    /// Changes one row and returns the refreshed form (values can change other rows).
    public func setSetting(key: String, value: ShimValue) async throws -> ShimForm {
        try await context.invoke(
            "setSetting", source: index, arguments: [key, value], as: ShimForm.self
        )
    }

    /// The page to open in the visible WebView after a Cloudflare error, or nil.
    public func cloudflareRequest() async throws -> ShimCloudflareRequest? {
        guard hasCloudflareStep else { return nil }
        return try await context.invoke(
            "getCloudflareRequest", source: index, arguments: [], as: ShimCloudflareRequest?.self
        )
    }

    /// Gives the source the cookies the WebView ended with.
    public func saveCloudflareCookies(_ cookies: [ShimCookie]) async throws {
        guard hasCloudflareStep else { return }
        _ = try await context.invoke(
            "saveCloudflareCookies", source: index, arguments: [cookies], as: ShimValue.self
        )
    }

    // MARK: Calling the script

    /// `context.invoke`, with the Cloudflare step of a shim source: a call that failed with a Cloudflare error asks the
    /// source for the page to pass (`getCloudflareRequest`) and fails as a browser check at that address, which the app
    /// shows as its usual "Open in WebView" step. When the page is passed, the next call first hands the WebView's
    /// cookies to the source (`saveCloudflareCookies`).
    private func call<Result: Decodable>(
        _ method: String,
        source index: Int,
        arguments: [any Encodable],
        as type: Result.Type
    ) async throws -> Result {
        await deliverCloudflareCookies()
        do {
            return try await context.invoke(method, source: index, arguments: arguments, as: type)
        } catch let ExtensionError.script(message) where hasCloudflareStep && Self.isCloudflare(message) {
            if let request = try? await cloudflareRequest(), let url = URL(string: request.url) {
                context.setPendingCloudflare(url, source: index)
                throw HTTPError.challenge(url: url)
            }
            throw ExtensionError.script(message)
        }
    }

    private static func isCloudflare(_ message: String) -> Bool {
        let lower = message.lowercased()
        return lower.contains("cloudflare") || lower.contains("just a moment") || lower.contains("cf-chl")
    }

    private func deliverCloudflareCookies() async {
        guard hasCloudflareStep, let url = context.takePendingCloudflare(source: index) else { return }
        let cookies = context.environment.cookieStorage.cookies(for: url) ?? []
        guard !cookies.isEmpty else { return }
        try? await saveCloudflareCookies(cookies.map {
            ShimCookie(name: $0.name, value: $0.value, domain: $0.domain, path: $0.path)
        })
    }

    // MARK: Source

    public func popular(page: Int) async throws -> MangaPage {
        try await call("getPopularManga", source: index, arguments: [page], as: JSMangasPage.self).model
    }

    public func latest(page: Int) async throws -> MangaPage {
        guard supportsLatest else { throw SourceError.unsupported("Latest updates") }
        return try await call("getLatestUpdates", source: index, arguments: [page], as: JSMangasPage.self)
            .model
    }

    public func search(page: Int, query: String, filters: [Filter]) async throws -> MangaPage {
        try await call(
            "getSearchManga",
            source: index,
            arguments: [page, query, filters.map(JSFilter.init)],
            as: JSMangasPage.self
        ).model
    }

    /// Reads the filters synchronously from the script's description of itself would need a
    /// round trip; the browse screen uses `loadFilterList()` instead.
    public func filterList() -> [Filter] {
        []
    }

    /// The source's filters in their default state.
    public func loadFilterList() async throws -> [Filter] {
        try await call("getFilterList", source: index, arguments: [], as: [JSFilter].self).compactMap(\.model)
    }

    public func mangaUpdate(
        _ manga: SManga,
        chapters: [SChapter],
        fetchDetails: Bool,
        fetchChapters: Bool
    ) async throws -> MangaUpdate {
        let update = try await call(
            "getMangaUpdate",
            source: index,
            arguments: [JSManga(manga), chapters.map(JSChapter.init), fetchDetails, fetchChapters],
            as: JSMangaUpdate.self
        )
        if let link = update.manga.webURL {
            webLinks.set(link, for: manga.url)
        }
        return MangaUpdate(manga: update.manga.model, chapters: update.chapters.map(\.model))
    }

    public func pages(_ chapter: SChapter) async throws -> [Page] {
        try await call("getPageList", source: index, arguments: [JSChapter(chapter)], as: [JSPage].self)
            .map(\.model)
    }

    public func imageURL(_ page: Page) async throws -> String {
        try await call("getImageUrl", source: index, arguments: [JSPage(page)], as: String.self)
    }

    public func imageRequest(_ page: Page) async throws -> URLRequest {
        var page = page
        if page.imageURL == nil {
            page.imageURL = try await imageURL(page)
        }
        let spec = try await call(
            "getImageRequest",
            source: index,
            arguments: [JSPage(page)],
            as: JSImageRequest.self
        )
        guard let url = URL.fromSource(spec.url) else { throw SourceError.invalidURL(spec.url) }
        var request = URLRequest(url: url)
        for (name, value) in spec.headers {
            request.setValue(value, forHTTPHeaderField: name)
        }
        return request
    }

    public func fetchImage(_ page: Page) async throws -> Data {
        let request = try await imageRequest(page)
        guard let url = request.url else { throw SourceError.invalidURL("") }
        let source = context.sources[index]
        let rule = await context.rateLimitRule(source: index, url: url)
        let limiter = rule.flatMap { source.rateLimiters.indices.contains($0) ? source.rateLimiters[$0] : nil }
        let cookies = await context.cookies(source: index, url: url).compactMap { $0.count == 2 ? ($0[0], $0[1]) : nil }
        let response = try await source.client.send(request, fetch: .image, cookies: cookies, rateLimit: limiter)
        return try await transformImage(response.data, page: page)
    }

    /// Unscrambles an image when the extension says how: it is asked for tile moves given the
    /// image's size, and the app draws them. Images it leaves alone come back unchanged.
    public func transformImage(_ data: Data, page: Page) async throws -> Data {
        guard hasImageTransform, let size = ImageTools.size(of: data) else { return data }
        let transform = try await call(
            "getImageTransform",
            source: index,
            arguments: [JSPage(page), size.width, size.height],
            as: ImageTransform?.self
        )
        guard let transform else { return data }
        return try ImageTools.apply(transform, to: data)
    }
}

extension JSSource: InstalledSource {
    public var runtimeName: String {
        "JavaScript"
    }
}

private final class WebLinks: @unchecked Sendable {
    private let lock = NSLock()
    private var links: [String: String] = [:]

    func set(_ link: String, for url: String) {
        lock.lock()
        defer { lock.unlock() }
        links[url] = link
    }

    func get(_ url: String) -> String? {
        lock.lock()
        defer { lock.unlock() }
        return links[url]
    }
}
