import Foundation

/// The formats the shared Kotlin host runs besides Mihon and Aniyomi (`hosted.*` calls, docs/sources-everywhere.md
/// step 4): Kotatsu parsers, Shosetsu scripts and IReader APK or JAR extensions.
public enum HostedFormat: String, Sendable, CaseIterable {
    case kotatsu
    case shosetsu
    case ireader
}

/// One extension a Shosetsu or IReader repository lists (`hosted.repo` → `entries`).
public struct HostedRepoEntry: Decodable, Hashable, Sendable, Identifiable {
    public var id: String
    public var pkg: String
    public var name: String
    public var lang: String
    public var version: String
    public var iconUrl: String?
    public var apkUrl: String?
    public var jarUrl: String?
    public var installed: Bool
    public var installedVersion: String?

    /// An IReader entry the JVM runs (it has a JAR or an APK); entries with only a script belong to the JS shim.
    public var hasBinary: Bool {
        apkUrl != nil || jarUrl != nil
    }

    private enum CodingKeys: String, CodingKey {
        case id, pkg, name, lang, version, iconUrl, apkUrl, jarUrl, installed, installedVersion
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        pkg = try container.decode(String.self, forKey: .pkg)
        id = try container.decodeIfPresent(String.self, forKey: .id) ?? pkg
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? pkg
        lang = try container.decodeIfPresent(String.self, forKey: .lang) ?? "all"
        // The version is text in both formats, but a number must not fail the whole repository.
        if let text = try? container.decodeIfPresent(String.self, forKey: .version) {
            version = text
        } else if let number = try? container.decodeIfPresent(Int.self, forKey: .version) {
            version = String(number)
        } else {
            version = ""
        }
        iconUrl = try container.decodeIfPresent(String.self, forKey: .iconUrl)
        apkUrl = try container.decodeIfPresent(String.self, forKey: .apkUrl)
        jarUrl = try container.decodeIfPresent(String.self, forKey: .jarUrl)
        installed = try container.decodeIfPresent(Bool.self, forKey: .installed) ?? false
        installedVersion = try container.decodeIfPresent(String.self, forKey: .installedVersion)
    }
}

/// A repository's answer (`hosted.repo`).
public struct HostedRepo: Decodable, Hashable, Sendable {
    public var name: String
    public var url: String
    public var entries: [HostedRepoEntry]
}

/// A file the host could not load (`hosted.notLoaded`).
public struct HostedNotLoaded: Decodable, Hashable, Sendable {
    public var pkgName: String
    public var name: String
    public var format: String
    public var message: String
}

/// The requests of the `hosted.*` calls and the rules around them, shared by the iPhone's own runtime and a
/// connected Yorin server (both take the same `call(method, json)`).
public enum HostedCalls {
    public static func repoRequest(format: HostedFormat, url: String) -> [String: any Sendable] {
        ["format": format.rawValue, "url": url]
    }

    /// A Kotatsu parsers file by address (`.jar`), named after the file when the person gives no name.
    public static func kotatsuInstall(url: String, name: String? = nil) -> [String: any Sendable] {
        var args: [String: any Sendable] = ["format": HostedFormat.kotatsu.rawValue, "url": url]
        if let name, !name.isEmpty {
            args["name"] = name
        }
        return args
    }

    public static func shosetsuInstall(repoURL: String, id: String) -> [String: any Sendable] {
        ["format": HostedFormat.shosetsu.rawValue, "repoUrl": repoURL, "id": id]
    }

    /// An IReader entry: its JAR when it has one (no conversion), else its APK.
    public static func ireaderInstall(_ entry: HostedRepoEntry) -> [String: any Sendable] {
        var args: [String: any Sendable] = ["format": HostedFormat.ireader.rawValue, "pkg": entry.pkg]
        if let jar = entry.jarUrl {
            args["jarUrl"] = jar
        } else if let apk = entry.apkUrl {
            args["apkUrl"] = apk
        }
        return args
    }

    /// The address a Shosetsu link names: a `shosetsu://add/repo?url=` deep link's `url`, else the link itself.
    public static func repositoryAddress(_ link: String) -> String {
        link.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Words for a host refusal of a hosted extension (`unsupported` and the like).
    public static func message(for error: LocalExtensionError) -> String {
        error.code == "unsupported" ? "This extension can't run on this device: \(error.message)" : error.message
    }
}

public extension LocalExtensionHost {
    func hostedRepo(format: HostedFormat, url: String) async throws -> HostedRepo {
        try await call("hosted.repo", HostedCalls.repoRequest(format: format, url: url), as: HostedRepo.self)
    }

    func hostedInstall(_ args: [String: any Sendable]) async throws -> LocalInstalledExtension {
        try await call("hosted.install", args, as: LocalInstalledExtension.self)
    }

    func hostedNotLoaded() async throws -> [HostedNotLoaded] {
        try await call("hosted.notLoaded", as: [HostedNotLoaded].self)
    }
}

/// A connected Yorin server's Mihon engine as a host: `POST <server>/<token>/mihon/call {"method","args"}`
/// (`YorinServerRules.Urls.mihonCall`). It answers `{"result"}` or `{"error":{code,message}}`, even with an HTTP error
/// status, so the body is read first.
public struct YorinServerMihonHost: LocalExtensionHost {
    public let url: URL
    private let session: URLSession

    public init(url: URL, session: URLSession = .shared) {
        self.url = url
        self.session = session
    }

    public func call(_ method: String, json: Data) async throws -> Data {
        let args = (try? JSONSerialization.jsonObject(with: json)) ?? [String: Any]()
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        // A large library (Kotatsu parsers) takes over a minute to convert and load the first time.
        request.timeoutInterval = ["install", "hosted.install"].contains(method) ? 300 : 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpBody = try JSONSerialization.data(withJSONObject: ["method": method, "args": args])
        let data: Data
        do {
            (data, _) = try await session.data(for: request)
        } catch {
            throw LocalExtensionError(code: "network", message: error.localizedDescription)
        }
        return try LocalExtensionAnswer.result(data)
    }

    /// A passed check's cookies, so the server's own client sends them (`cookies` with `set`: a Cookie header string,
    /// `name=value; …`, which the server stores for the site's host).
    public func passCookies(_ cookies: [HTTPCookie], for site: URL) async {
        guard !cookies.isEmpty,
              let json = try? JSONSerialization.data(withJSONObject: [
                  "url": site.absoluteString, "set": cookies.map { "\($0.name)=\($0.value)" }.joined(separator: "; "),
              ]) else { return }
        _ = try? await call("cookies", json: json)
    }
}

/// Kotatsu parser files and Shosetsu repositories the person added, kept like the other repositories. IReader
/// repositories are kept with the novel repositories (`novel_source_repo`, kind `ireader`) and are not here.
public struct HostedRepositoryStore {
    public struct Item: Codable, Hashable, Sendable, Identifiable {
        public var url: String
        public var name: String
        /// `kotatsu` or `shosetsu` (`BackupMangaSourceRepo.Kind`).
        public var kind: String

        public var id: String {
            url
        }

        public init(url: String, name: String, kind: String) {
            self.url = url
            self.name = name
            self.kind = kind
        }
    }

    public static let key = "hosted.repositories"
    public static let kinds: Set<String> = [HostedFormat.kotatsu.rawValue, HostedFormat.shosetsu.rawValue]

    private let defaults: UserDefaults

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    public var items: [Item] {
        defaults.data(forKey: Self.key).flatMap { try? JSONDecoder().decode([Item].self, from: $0) } ?? []
    }

    /// Adds a row; the same address under the same kind is updated (its name), not listed twice.
    public func add(url: String, name: String, kind: String) {
        guard Self.kinds.contains(kind) else { return }
        let address = url.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !address.isEmpty else { return }
        var list = items
        if let index = list.firstIndex(where: { $0.url == address && $0.kind == kind }) {
            if !name.isEmpty {
                list[index].name = name
            }
        } else {
            list.append(Item(url: address, name: name, kind: kind))
        }
        save(list)
    }

    public func remove(url: String) {
        save(items.filter { $0.url != url })
    }

    private func save(_ list: [Item]) {
        defaults.set(try? JSONEncoder().encode(list), forKey: Self.key)
    }
}

/// A host whose every call goes through the per-site check gate (`LocalHostGate`), for the sources that call the host
/// directly (a hosted novel source): a Cloudflare check is passed in the WebView and the call made once more.
public struct GatedLocalHost: LocalExtensionHost {
    public let base: any LocalExtensionHost
    public let site: URL?

    public init(_ base: any LocalExtensionHost, site: URL?) {
        self.base = base
        self.site = site
    }

    public func call(_ method: String, json: Data) async throws -> Data {
        try await LocalHostGate.call(host: base, site: site, method: method, json: json)
    }

    public func lastFailure(host: String) -> LocalHostFailure? {
        base.lastFailure(host: host)
    }

    public func passCookies(_ cookies: [HTTPCookie], for site: URL) async {
        await base.passCookies(cookies, for: site)
    }
}

/// What a Yorin server's `installed` answer means for the sources list: the hosted extensions (Kotatsu, Shosetsu,
/// IReader), and which have a newer version in a repository the host read (`hosted.repo`).
public enum HostedServerList {
    /// The hosted extensions of an `installed` answer; Mihon ones are listed through Suwayomi, Aniyomi ones are anime.
    public static func hosted(_ list: [LocalInstalledExtension]) -> [LocalInstalledExtension] {
        list.filter { !$0.isAnime && ($0.format != nil || $0.sources.contains { $0.format != nil }) }
    }

    /// Package names with a newer version in `entries`: the repository entry is installed here (`installed`) and its
    /// version differs from the installed one.
    public static func updates(installed: [LocalInstalledExtension], entries: [HostedRepoEntry]) -> Set<String> {
        let names = Set(installed.map(\.pkgName))
        return Set(entries.filter { entry in
            names.contains(entry.pkg) && entry.installed && !entry.version.isEmpty
                && entry.installedVersion.map { $0 != entry.version } ?? false
        }.map(\.pkg))
    }
}
