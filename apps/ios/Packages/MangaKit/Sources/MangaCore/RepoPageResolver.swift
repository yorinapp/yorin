import Foundation

/// What a pasted page (a Pages-site folder, or a GitHub, GitLab or Codeberg repository page) leads to: the index file
/// inside it, a message, or a Kotatsu parsers `.jar` (`contracts/fixtures/sources/format-links.json`, `pages`).
public enum PageHit: Equatable, Sendable {
    case index(format: String, url: String, body: String)
    case notice(String)
}

/// The words the Add sheet shows for what is no source repository (the same on every platform, in the fixture).
public enum SourceNotices {
    public static let noIndex = "That page isn't a source repository: Yorin found no index on it. "
        + "Paste the repository's index link (the .json file) instead."
    public static let kotatsuSites = "That is a list of Kotatsu sites, not a parsers file. "
        + "Paste a Kotatsu parsers link: the .jar file, or the GitHub page of the parsers."
    public static let kotatsuCatalog = "That is a catalog of Kotatsu parser repositories, not one repository. "
        + "Open one of them and paste its link."
    public static let kotatsuNoFile = "That repository publishes no parsers file Yorin can install. "
        + "Paste a link to a Kotatsu parsers .jar file instead."
    public static let kotatsuTsuki = "That repository's parsers are built for Usagi (Tsuki), which Yorin can't run. "
        + "Paste a link to a Kotatsu parsers .jar file instead."
    public static let addonList = "That page lists several add-ons, not one. "
        + "Open the add-on you want and paste its manifest link."

    /// A JSON body that is a Kotatsu list of sites or a catalog of parser repositories.
    public static func notice(forBody body: String?) -> String? {
        guard let body, let root = (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any] else {
            return nil
        }
        if root["repos"] is [Any], root["generatedAt"] != nil {
            return kotatsuCatalog
        }
        if root["sites"] is [Any], root["sources"] == nil {
            return kotatsuSites
        }
        return nil
    }
}

/// Finds the index behind a pasted page. A Pages-site folder is asked for its index files; a repository page asks its
/// raw files and Pages site, the forge API's project site, the README and the latest release (a `.jar` asset is a
/// Kotatsu parsers file). At most `maxRequests` addresses, in parallel; an answer of 403 or 429 only leaves less to go
/// on.
public enum RepoPageResolver {
    public static let maxRequests = 32
    public typealias Fetch = @Sendable (String) async -> String?

    static let folderFiles = [
        "versioning.json", "sources.json", "runners.json", "index.json", "index.min.json", "manifest.json",
        "marketplace.json", "Marketplace/Main.json", "marketplace/main.json", "repo.json", "plugins.min.json",
    ]

    struct Forge {
        var owner: String
        var repo: String
        var head: String
        var rawBase: @Sendable (String) -> String
        var pages: String
        var api: String
        var release: String
        var siteKey: String
    }

    static func forge(of link: String) -> Forge? {
        let pattern = #"^https?://(?:www\.)?(github\.com|gitlab\.com|codeberg\.org|codefloe\.com)/([^/?#]+)/([^/?#]+?)(?:\.git)?/?(?:[?#].*)?$"#
        let text = link.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive),
              let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)),
              match.numberOfRanges == 4 else { return nil }
        func group(_ index: Int) -> String {
            Range(match.range(at: index), in: text).map { String(text[$0]) } ?? ""
        }
        let host = group(1).lowercased(), owner = group(2), repo = group(3), lower = owner.lowercased()
        switch host {
        case "github.com":
            return Forge(
                owner: owner,
                repo: repo,
                head: "HEAD",
                rawBase: { "https://raw.githubusercontent.com/\(owner)/\(repo)/\($0)/" },
                pages: "https://\(lower).github.io/\(repo)",
                api: "https://api.github.com/repos/\(owner)/\(repo)",
                release: "https://api.github.com/repos/\(owner)/\(repo)/releases/latest",
                siteKey: "homepage"
            )
        case "gitlab.com":
            let project = "\(owner)%2F\(repo)"
            return Forge(
                owner: owner,
                repo: repo,
                head: "HEAD",
                rawBase: { "https://gitlab.com/\(owner)/\(repo)/-/raw/\($0)/" },
                pages: "https://\(lower).gitlab.io/\(repo)",
                api: "https://gitlab.com/api/v4/projects/\(project)",
                release: "https://gitlab.com/api/v4/projects/\(project)/releases/permalink/latest",
                siteKey: ""
            )
        default:
            // Codeberg and other Forgejo or Gitea hosts share their addresses; only Codeberg has a Pages domain.
            return Forge(
                owner: owner,
                repo: repo,
                head: "main",
                rawBase: { "https://\(host)/\(owner)/\(repo)/raw/branch/\($0)/" },
                pages: host == "codeberg.org" ? "https://\(lower).codeberg.page/\(repo)" : "",
                api: "https://\(host)/api/v1/repos/\(owner)/\(repo)",
                release: "https://\(host)/api/v1/repos/\(owner)/\(repo)/releases/latest",
                siteKey: "website"
            )
        }
    }

    /// A file's body: a format hit (never Mihon or Aniyomi, whose index files are read elsewhere), a notice, or
    /// nothing.
    static func judge(_ url: String, _ body: String?) -> PageHit? {
        // A template still naming `<your-username>` is not a repository; the built index is elsewhere.
        guard let body, body.range(of: "https://<your", options: .caseInsensitive) == nil else { return nil }
        let found = SourceFormats.detectFormat("https://probe.invalid/index", fetched: body)
        // A Paperback repository's source metadata (`websiteBaseURL`) reads like an Aidoku list; its built index is
        // elsewhere.
        let metadata = found.format == "aidoku" && body.contains("\"websiteBaseURL\"")
        if let format = found.format, !["mihon", "aniyomi", "server"].contains(format), !metadata {
            return .index(format: format, url: url, body: body)
        }
        return SourceNotices.notice(forBody: body).map(PageHit.notice)
    }

    struct DerivedLinks {
        /// Index files to ask.
        var files: [String] = []
        /// Pages sites a text links to.
        var folders: [String] = []
        /// The folders a format deep link names, ahead of the others.
        var deep: [String] = []
        /// Mihon's protobuf indexes (`index.pb`), which are not text: taken as they are.
        var stores: [String] = []
        var jars: [String] = []
        /// Other repositories of the same owner whose releases page is linked (`owner/repo`).
        var releases: [String] = []
    }

    private static let pagesHost = #"\.github\.io$|\.gitlab\.io$|\.codeberg\.page$"#
    private static let deepLink = #"(?:paperback|mana|mihon|tachiyomi|aniyomi|aidoku|cloudstreamrepo)://[^\s"'<>)\]\\`]*?[?&](?:amp;)?(?:url|repo)=(https?[^\s"'<>)\]\\`&]+)"#
    /// A Mihon or Aniyomi extension's own `.jar`: never a parsers file.
    private static let appJar = #"(^|/)(tachiyomi|aniyomi)-[^/]*\.jar$"#

    static func matches(_ pattern: String, _ text: String) -> Bool {
        text.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil
    }

    /// Every match of `pattern`, or of its first group.
    static func all(_ pattern: String, in text: String, group: Int = 0) -> [String] {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return [] }
        return regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).compactMap { match in
            Range(match.range(at: group), in: text).map { String(text[$0]) }
        }
    }

    private static func tidy(_ raw: String) -> String? {
        var url = raw
        while let last = url.last, ".,;:*".contains(last) {
            url.removeLast()
        }
        if url.range(of: "%2F", options: .caseInsensitive) != nil {
            guard let decoded = url.removingPercentEncoding else { return nil }
            url = decoded.split(separator: "&", maxSplits: 1).first.map(String.init) ?? decoded
        }
        if let cut = url.firstIndex(where: { $0 == "?" || $0 == "#" }) {
            url = String(url[..<cut])
        }
        return url
    }

    private static func trimmedSlashes(_ url: String) -> String {
        var url = url
        while url.hasSuffix("/") {
            url.removeLast()
        }
        return url
    }

    private static func owner(of url: String) -> String? {
        let forges = #"^https?://(?:raw\.githubusercontent\.com|github\.com|gitlab\.com|codeberg\.org)/([^/]+)/"#
        return (all(forges, in: url, group: 1).first
            ?? all(#"^https?://([^./]+)\.(?:github|gitlab)\.io/"#, in: url, group: 1).first)?.lowercased()
    }

    /// Links in a README, a homepage or a page that point at an index file or a Pages site. An APK index is only
    /// followed to the page's own `owner` (a fork's README often still links the project it came from).
    static func derivedLinks(_ text: String?, skip: [String] = [], owner: String? = nil) -> DerivedLinks {
        var links = DerivedLinks()
        guard let text else { return links }
        let named = Set(all(deepLink, in: text, group: 1).compactMap { tidy($0).map(trimmedSlashes) })
        var seen = Set(skip)
        // A link inside another link's parameter (`…?r=aniyomi://add-repo?url=https://…`) is a link of its own.
        let spread = text.replacingOccurrences(
            of: #"=(?=https?(?::|%3A))"#,
            with: "= ",
            options: [.regularExpression, .caseInsensitive]
        )
        for raw in all(#"https?(?:://|%3A%2F%2F)[^\s"'<>)\]\\`]+"#, in: spread) {
            guard let url = tidy(raw), !seen.contains(url),
                  !matches(#"shields\.io|badge|\.(svg|png|jpe?g|gif|webp|md|js|ts|css)$"#, url) else { continue }
            seen.insert(url)
            let host = URL(string: url)?.host?.lowercased() ?? ""
            let lower = url.lowercased()
            let own = owner == nil || self.owner(of: url) == nil || self.owner(of: url) == owner?.lowercased()
            let releases = all(#"^https?://github\.com/([^/]+/[^/]+)/releases/?$"#, in: url, group: 1).first
            if let releases {
                if own {
                    links.releases.append(releases)
                }
            } else if lower.hasSuffix(".jar"), matches(#"/(releases/download|raw)/"#, url) {
                if !matches(appJar, url) {
                    links.jars.append(url)
                }
            } else if lower.hasSuffix("/index.pb") {
                if own {
                    links.stores.append(url)
                }
            } else if lower.hasSuffix(".json") {
                if matches(#"(package|tsconfig|composer|lock)\.json$"#, url) {
                    continue
                }
                if lower.hasSuffix("/index.min.json"), !own {
                    continue
                }
                if matches(#"^https?://github\.com/[^/]+/[^/]+/raw/"#, url) || named.contains(url)
                    || matches(
                        #"raw\.githubusercontent\.com|\.github\.io|\.gitlab\.io|\.codeberg\.page|gitlab\.com|codeberg\.org|githubusercontent"#,
                        host
                    ) {
                    links.files.append(url)
                }
            } else if named.contains(trimmedSlashes(url)) {
                links.deep.append(trimmedSlashes(url))
            } else if matches(pagesHost, host) {
                links.folders.append(trimmedSlashes(url))
            }
        }
        func promising(_ url: String) -> Int {
            matches("index|plugins|manifest|sources|versioning|repo|marketplace|runners", url) ? 0 : 1
        }
        links.files = links.files.enumerated().sorted { (promising($0.element), $0.offset) < (
            promising($1.element),
            $1.offset
        ) }
        .map(\.element)
        return links
    }

    private struct Asset {
        var name: String
        var size: Int
        var url: String
    }

    private static func object(_ body: String?) -> [String: Any]? {
        guard let body else { return nil }
        return (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [String: Any]
    }

    private static func assets(_ body: String?) -> [Asset] {
        (object(body)?["assets"] as? [[String: Any]] ?? []).compactMap { item in
            guard let url = item["browser_download_url"] as? String else { return nil }
            let name = item["name"] as? String ?? url.split(separator: "/").last.map(String.init) ?? ""
            return Asset(name: name, size: item["size"] as? Int ?? 0, url: url)
        }
    }

    /// The `.jar` asset a forge's latest-release answer lists: the largest when it has several.
    static func releaseJar(_ body: String?) -> String? {
        let jars = assets(body).filter { $0.name.lowercased().hasSuffix(".jar") && !matches(appJar, $0.name) }
        if let first = jars.first {
            return jars.reduce(first) { $1.size > $0.size ? $1 : $0 }.url
        }
        return all(#"https?:[^"'\s]+?\.jar"#, in: body ?? "")
            .map { $0.replacingOccurrences(of: "\\/", with: "/") }
            .first { !matches(appJar, $0) }
    }

    /// A parsers library published as a zip of `classes.dex` (`parsers-*.zip`, `sources-*.zip`): the newest, by the
    /// numbers in its name. The host loads it like a `.jar`.
    static func releaseBundle(_ body: String?) -> String? {
        assets(body).filter { matches(#"^(parsers|sources)[-_].*\.zip$"#, $0.name) }
            .max { $0.name.compare($1.name, options: .numeric) == .orderedAscending }?.url
    }

    static func folder(of link: String) -> String {
        var folder = String(link.trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: { $0 == "?" || $0 == "#" }).first ?? "")
        let names = [
            "versioning",
            "sources",
            "runners",
            "index",
            "index.min",
            "manifest",
            "marketplace",
            "repo",
            "plugins.min",
        ]
        for name in names where folder.lowercased().hasSuffix("/\(name).json") {
            folder = String(folder.dropLast(name.count + 6))
        }
        while folder.hasSuffix("/") {
            folder.removeLast()
        }
        return folder
    }

    /// The pages of a documentation site that hold its "add the repository" links.
    private static let docPages = [
        "add-repo", "add-anime-repo", "add-manga-repo", "docs/guides/getting-started", "installation",
    ]
    /// Folders Paperback builds publish their `versioning.json` in.
    private static let buildFolders = ["0.9/stable", "0.8/stable"]

    /// The `index_v2` address of a Mihon `repo.json`.
    private static func store(of body: String?) -> String? {
        guard let url = object(body)?["index_v2"] as? String, url.lowercased().hasPrefix("http") else { return nil }
        return url
    }

    /// A Mihon or Aniyomi APK list: the store it names (`repo.json`'s `index_v2`), else the list itself.
    private static func apkIndex(_ url: String, _ body: String?, get: Fetch) async -> PageHit? {
        guard let body, matches(#""apk"\s*:"#, body),
              let family = SourceFormats.detectFormat(url, fetched: body).format,
              family == "mihon" || family == "aniyomi" else { return nil }
        if family == "mihon", url.lowercased().hasSuffix("/index.min.json"),
           let store = await store(of: get(String(url.dropLast("index.min.json".count)) + "repo.json")) {
            return .index(format: family, url: store, body: "")
        }
        return .index(format: family, url: url, body: body)
    }

    private actor Budget {
        private var used = 0
        func take() -> Bool {
            guard used < RepoPageResolver.maxRequests else { return false }
            used += 1
            return true
        }
    }

    typealias Job = @Sendable () async -> PageHit?

    static func first(_ jobs: [Job]) async -> PageHit? {
        let hits = await withTaskGroup(of: (Int, PageHit?).self) { group in
            for (index, job) in jobs.enumerated() {
                group.addTask { await (index, job()) }
            }
            var found: [Int: PageHit] = [:]
            for await (index, hit) in group {
                if let hit {
                    found[index] = hit
                }
            }
            return jobs.indices.compactMap { found[$0] }
        }
        return hits.first {
            if case .index = $0 {
                true
            } else {
                false
            }
        } ?? hits.first
    }

    static func probe(_ url: String, _ get: @escaping Fetch) -> Job {
        { await judge(url, get(url)) }
    }

    private static func probes(_ folder: String, _ files: [String], _ get: @escaping Fetch) -> [Job] {
        files.map { probe("\(folder)/\($0)", get) }
    }

    /// What a text's links lead to: a jar, else the first of the folders and files they name, else a `.pb` index.
    private static func follow(
        _ links: DerivedLinks,
        home: [String],
        extra: [String],
        get: @escaping Fetch
    ) async -> PageHit? {
        if let jar = links.jars.first {
            return .index(format: "kotatsu", url: jar, body: "")
        }
        let quick = ["versioning.json", "index.min.json"]
        var jobs = links.deep.prefix(2)
            .flatMap { probes($0, ["versioning.json", "sources.json", "index.min.json"], get) }
        jobs += home.flatMap { probes($0, quick, get) }
        jobs += links.files.prefix(3).map { url -> Job in
            {
                let body = await get(url)
                if let hit = judge(url, body) {
                    return hit
                }
                return await apkIndex(url, body, get: get)
            }
        }
        jobs += (extra.filter { !home.contains($0) } + links.folders.prefix(2)).flatMap { probes($0, quick, get) }
        if !jobs.isEmpty, let hit = await first(Array(jobs.prefix(8))) {
            return hit
        }
        return links.stores.first.map { .index(format: "mihon", url: $0, body: "") }
    }

    /// `pageBody` is what the link itself already answered; without it a non-forge page is asked.
    public static func resolve(_ link: String, pageBody: String? = nil, fetch: @escaping Fetch) async -> PageHit? {
        let budget = Budget()
        let get: Fetch = { url in await budget.take() ? await fetch(url) : nil }
        if let forge = forge(of: link) {
            return await resolve(repository: forge, get: get)
        }
        return await resolve(site: link.trimmingCharacters(in: .whitespacesAndNewlines), pageBody: pageBody, get: get)
    }

    /// A page that is no forge repository: a Pages folder, a documentation site or any other page.
    private static func resolve(site link: String, pageBody: String?, get: @escaping Fetch) async -> PageHit? {
        let folder = folder(of: link)
        if let hit = await first(probes(folder, folderFiles, get)) {
            return hit
        }
        let url = URL(string: link)
        let host = url?.host?.lowercased() ?? ""
        let isPages = matches(pagesHost, host)
        let owner = isPages ? host.split(separator: ".").first.map(String.init) : nil
        var page = pageBody
        if page == nil {
            page = await get(link)
        }
        let linked = derivedLinks(page, skip: [folder], owner: owner)
        if let hit = await follow(linked, home: [folder], extra: [], get: get) {
            return hit
        }
        if isPages, url?.path == "" || url?.path == "/" {
            let pages = await texts(docPages.map { "\(folder)/\($0)" }, get)
            let found = derivedLinks(pages, skip: [folder], owner: owner)
            if let hit = await follow(found, home: [], extra: [], get: get) {
                return hit
            }
        }
        let manifests = Set(all(#"(https|stremio)://[^\s"'<>]+/manifest\.json"#, in: page ?? ""))
        return manifests.count >= 3 ? .notice(SourceNotices.addonList) : nil
    }

    private static func texts(_ urls: [String], _ get: @escaping Fetch) async -> String {
        await withTaskGroup(of: (Int, String).self) { group in
            for (index, url) in urls.enumerated() {
                group.addTask { await (index, get(url) ?? "") }
            }
            var found: [Int: String] = [:]
            for await (index, body) in group {
                found[index] = body
            }
            return urls.indices.compactMap { found[$0] }.joined(separator: "\n")
        }
    }

    /// The index file addresses a repository itself may publish, and its Pages site's.
    private static func guesses(_ forge: Forge) -> (raw: [String], pages: [String]) {
        var raw = [
            "index.min.json",
            "index.json",
            "manifest.json",
            "marketplace.json",
            "Marketplace/Main.json",
            "marketplace/main.json",
        ].map { forge.rawBase(forge.head) + $0 }
        raw += buildFolders.map { forge.rawBase(forge.head) + "\($0)/versioning.json" }
        raw.append(forge.rawBase("gh-pages") + "0.9/stable/versioning.json")
        let pages = forge.pages.isEmpty ? [] : [
            "index.min.json", "sources.json", "versioning.json", "main/sources.json", "0.9/stable/versioning.json",
        ].map { "\(forge.pages)/\($0)" }
        return (raw, pages)
    }

    /// A source-code repository (`…-source`, `fonte-…`) publishes its index in a sibling's `repo` branch.
    private static func sibling(_ forge: Forge, _ get: @escaping Fetch) -> Job? {
        let name = forge.repo
            .replacingOccurrences(of: "-source$", with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: "^fonte-", with: "", options: [.regularExpression, .caseInsensitive])
        guard name != forge.repo, forge.api.contains("github.com") else { return nil }
        let published = "https://raw.githubusercontent.com/\(forge.owner)/\(name)/repo"
        return storeJob("\(published)/", get)
    }

    /// The Mihon store a published branch's `repo.json` names.
    private static func storeJob(_ base: String, _ get: @escaping Fetch) -> Job {
        { await store(of: get("\(base)repo.json")).map { .index(format: "mihon", url: $0, body: "") } }
    }

    private static func resolve(repository forge: Forge, get: @escaping Fetch) async -> PageHit? {
        let (raw, pages) = guesses(forge)
        // The repository's own published branch: a Mihon or Aniyomi list with no `index.pb` beside it is only there.
        let publishedList = forge.rawBase("repo") + "index.min.json"
        async let publishedBody = get(publishedList)
        let published = await publishedBody
        var jobs = raw.map { probe($0, get) }
        jobs.append { judge(publishedList, published) }
        jobs += pages.map { probe($0, get) }
        // A published branch with `index.json` and `index.pb` but no `index.min.json`: its `repo.json` names the store.
        jobs.append(storeJob(forge.rawBase("repo"), get))
        if let job = sibling(forge, get) {
            jobs.append(job)
        }
        async let apiBody = get(forge.api)
        async let readmeBody = get(forge.rawBase(forge.head) + "README.md")
        if let hit = await first(jobs) {
            return hit
        }
        if let apks = await apkIndex(publishedList, published, get: get) {
            return apks
        }
        let api = await object(apiBody)
        let readme = await readmeBody ?? ""
        var site: String?
        if !forge.siteKey.isEmpty, let value = api?[forge.siteKey] as? String, value.lowercased().hasPrefix("http") {
            site = trimmedSlashes(value)
        }
        // The project's own site: its links lead to an index too.
        let homeBody = if let site {
            await get(site)
        } else {
            nil as String?
        }
        let links = derivedLinks(
            "\(readme)\n\(homeBody ?? "")",
            skip: raw + [publishedList, forge.pages],
            owner: forge.owner
        )
        let words = "\(forge.repo)\n\(api?["description"] as? String ?? "")\n\(readme)"
        let kotatsu = matches(#"(kotatsu|kototoro)[-_ ]?(multi[-_ ])?parsers|manga parsers library"#, words)
        // Usagi's Tsuki parsers have another API: a file that can't load is never offered.
        let tsuki = matches(#"\btsuki\b|\busagi app\b|\bfor usagi\b"#, words)
        let home = site.map { [$0] } ?? []
        if let found = await follow(links, home: home, extra: home, get: get) {
            if tsuki, case .index("kotatsu", _, _) = found {
                return .notice(SourceNotices.kotatsuTsuki)
            }
            return found
        }
        if let hit = await publishedBranch(forge, get: get) {
            return hit
        }
        return await parsersFile(forge, links: links, kotatsu: kotatsu, tsuki: tsuki, get: get)
    }

    /// A source-code repository of Kotatsu parsers ships its parsers as a release asset, or its README points at
    /// the releases of the owner's build repository.
    private static func parsersFile(
        _ forge: Forge, links: DerivedLinks, kotatsu: Bool, tsuki: Bool, get: Fetch
    ) async -> PageHit? {
        func parsers(_ url: String) -> PageHit {
            tsuki ? .notice(SourceNotices.kotatsuTsuki) : .index(format: "kotatsu", url: url, body: "")
        }
        let release = await get(forge.release)
        if let file = releaseJar(release) ?? (kotatsu ? releaseBundle(release) : nil) {
            return parsers(file)
        }
        let other = links.releases.first { $0.lowercased() != "\(forge.owner)/\(forge.repo)".lowercased() }
        if let other, kotatsu || tsuki,
           let jar = await releaseJar(get("https://api.github.com/repos/\(other)/releases/latest")) {
            return parsers(jar)
        }
        if tsuki, kotatsu || other != nil {
            return .notice(SourceNotices.kotatsuTsuki)
        }
        return kotatsu ? .notice(SourceNotices.kotatsuNoFile) : nil
    }
}
