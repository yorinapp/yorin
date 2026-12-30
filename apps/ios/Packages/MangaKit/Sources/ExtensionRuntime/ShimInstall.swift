import CryptoKit
import Foundation
import MangaCore
import SourceRuntime

/// The repositories the user added for the shim formats (Paperback, Mana, Suwatte; a Seanime manifest is installed, not
/// kept as a repository). One list in the preferences, so backups, the Sources page and the Add sheet agree.
public struct ShimRepositoryStore: @unchecked Sendable {
    public static let key = "sources.shimRepositories"
    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public struct Item: Codable, Sendable, Hashable {
        public var format: ShimFormat
        public var url: String

        public init(format: ShimFormat, url: String) {
            self.format = format
            self.url = url
        }
    }

    public var items: [Item] {
        get {
            (defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) }) ?? []
        }
        nonmutating set {
            defaults.set(try? JSONEncoder().encode(newValue), forKey: Self.key)
        }
    }

    public func urls(_ format: ShimFormat) -> [String] {
        items.filter { $0.format == format }.map(\.url)
    }

    @discardableResult
    public func add(_ format: ShimFormat, url: String) -> Bool {
        var all = items
        guard !all.contains(where: { $0.format == format && $0.url == url }) else { return false }
        all.append(Item(format: format, url: url))
        items = all
        return true
    }

    public func remove(_ format: ShimFormat, url: String) {
        items = items.filter { !($0.format == format && $0.url == url) }
    }
}

/// A dotted version as a number, so an installed shim source can be compared with what its repository offers.
public enum ShimVersion {
    public static func code(_ text: String) -> Int {
        let parts = text.split(whereSeparator: { !$0.isNumber }).prefix(3).map { Int($0) ?? 0 }
        var padded = Array(parts)
        while padded.count < 3 {
            padded.append(0)
        }
        return padded[0] * 1_000_000 + padded[1] * 1000 + padded[2]
    }
}

public extension ExtensionManager {
    /// Whether `pkg` is a shim source's package name.
    nonisolated static func shimFormat(ofPackage pkg: String) -> ShimFormat? {
        ShimFormat.allCases.first { pkg.hasPrefix($0.packagePrefix) }
    }

    /// Downloads a shim source's code from its repository and installs it.
    @discardableResult
    func installShimSource(_ entry: ShimRepoEntry, session: URLSession = .shared) async throws -> Installed {
        guard entry.supported else {
            throw ExtensionError.load(entry.reason ?? "\(entry.name) cannot run in Yorin.")
        }
        var entry = entry
        if entry.format == .seanime, entry.inlineCode == nil, entry.codeURL == nil {
            entry = try await ShimRepositoryReader.completeSeanime(entry, session: session)
        }
        var code = entry.inlineCode
        if code == nil, let url = entry.codeURL {
            let (data, response) = try await session.data(for: URLRequest(
                url: url,
                cachePolicy: .reloadIgnoringLocalCacheData
            ))
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                throw HTTPError.status(http.statusCode, url: url)
            }
            code = String(decoding: data, as: UTF8.self)
        }
        guard let code else { throw ExtensionError.load("\(entry.name) has no code to install.") }
        return try installShim(entry, code: code)
    }

    /// Installs a shim source whose code is already downloaded.
    @discardableResult
    func installShim(_ entry: ShimRepoEntry, code: String) throws -> Installed {
        let bundle = ShimBundle(format: entry.format, entryJSON: entry.entryJSON, code: code)
        let data = Data(bundle.script.utf8)
        let info = ExtensionInfo(
            name: entry.name, pkg: entry.pkg, versionCode: ShimVersion.code(entry.version),
            versionName: entry.version, lang: entry.lang, nsfw: entry.nsfw, api: extensionHostAPILevel,
            file: "extension.js", sha256: SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined(),
            icon: entry.iconURL?.absoluteString, sources: []
        )
        return try install(script: data, info: info, repository: entry.repository, icon: nil)
    }
}

/// What the shim repositories the user added offer now, and which installed shim sources have a newer version there.
/// The Sources page reads this on its normal refresh, next to the manga repositories.
public enum ShimCatalog {
    public struct Snapshot: Sendable {
        public var repositories: [ShimRepository] = []
        /// Repository address (as stored) to the reason it could not be read.
        public var failures: [String: String] = [:]

        public init(repositories: [ShimRepository] = [], failures: [String: String] = [:]) {
            self.repositories = repositories
            self.failures = failures
        }
    }

    /// The address a stored repository is fetched from (Paperback keeps its folder, `versioning.json` is inside).
    public static func fetchURL(_ item: ShimRepositoryStore.Item) -> URL? {
        guard let url = URL(string: item.url) else { return nil }
        return item.format == .paperback
            ? ShimRepositoryReader.paperbackIndexURL(ShimRepositoryReader.paperbackBase(url)) : url
    }

    public static func fetch(
        _ items: [ShimRepositoryStore.Item],
        loader: @Sendable (URL) async throws -> String = { url in
            var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 20)
            request.setValue("application/json, */*", forHTTPHeaderField: "Accept")
            let (data, response) = try await URLSession.shared.data(for: request)
            if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
                throw HTTPError.status(http.statusCode, url: url)
            }
            return String(decoding: data, as: UTF8.self)
        }
    ) async -> Snapshot {
        var snapshot = Snapshot()
        for item in items {
            guard let url = fetchURL(item) else {
                snapshot.failures[item.url] = "\(item.url) is not a valid address."
                continue
            }
            do {
                let body = try await loader(url)
                try snapshot.repositories.append(ShimRepositoryReader.parse(item.format, body: body, url: url))
            } catch {
                snapshot.failures[item.url] = error.localizedDescription
            }
        }
        return snapshot
    }

    /// Entries a repository offers for the manga list.
    public static func mangaEntries(_ repository: ShimRepository) -> [ShimRepoEntry] {
        repository.entries.filter { $0.seanimeKind == nil || $0.seanimeKind == "manga" }
    }

    /// Entries a repository offers for the anime list: Seanime streaming and torrent providers.
    public static func animeEntries(_ repository: ShimRepository) -> [ShimRepoEntry] {
        repository.entries.filter(\.isAnimeProvider)
    }

    /// Installed shim sources whose repository now offers a higher version.
    public static func updates(in snapshot: Snapshot, installed: [String: Int]) -> [ShimRepoEntry] {
        updates(of: snapshot.repositories.flatMap(mangaEntries), installed: installed)
    }

    /// The `entries` offering a higher version than what is installed.
    public static func updates(of entries: [ShimRepoEntry], installed: [String: Int]) -> [ShimRepoEntry] {
        entries.filter { entry in
            entry.supported && (installed[entry.pkg].map { ShimVersion.code(entry.version) > $0 } ?? false)
        }
    }
}
