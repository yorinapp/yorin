import Foundation

/// The last places a GitHub repository page is asked before its releases: its `gh-pages` and `plugins/v…` branches.
extension RepoPageResolver {
    private static let branchIndexFiles = [
        "index.min.json", "index.json", "sources.json", "versioning.json", "plugins.min.json", "main.json",
        "marketplace.json",
    ]
    /// `gh-pages` folders that hold assets, never an index.
    private static let assetFolder = #"^(\.|icons?$|assets?$|images?$|sources$|static$|_)"#

    private struct Entry {
        var name: String
        var type: String
    }

    private static func array(_ body: String?) -> [[String: Any]] {
        guard let body else { return [] }
        return (try? JSONSerialization.jsonObject(with: Data(body.utf8))) as? [[String: Any]] ?? []
    }

    /// A GitHub repository whose index sits where no fixed guess looks: in the `gh-pages` branch's root or one folder
    /// down, or in the newest `plugins/v…` branch (LNReader). At most four folders are listed.
    static func publishedBranch(_ forge: Forge, get: @escaping Fetch) async -> PageHit? {
        guard forge.api.contains("github.com") else { return nil }
        let raw = forge.rawBase("gh-pages")
        let root = await entries(forge, at: "", get: get)
        if let top = indexFile(in: root), let hit = await probe(raw + top, get)() {
            return hit
        }
        let folders = root.filter { $0.type == "dir" && !matches(assetFolder, $0.name) }.prefix(4)
        let jobs = folders.map { folder -> Job in
            {
                guard let file = await indexFile(in: entries(forge, at: folder.name, get: get)) else { return nil }
                return await probe("\(raw)\(folder.name)/\(file)", get)()
            }
        }
        if let hit = await first(jobs) {
            return hit
        }
        var names = await array(get("\(forge.api)/branches?per_page=100")).compactMap { $0["name"] as? String }
        if names.isEmpty {
            let page = await get("https://github.com/\(forge.owner)/\(forge.repo)/branches/all?query=plugins%2Fv")
            names = all(#"plugins/v\d+(?:\.\d+)*"#, in: page ?? "")
        }
        let newest = names.filter { matches(#"^plugins/v\d+(\.\d+)*$"#, $0) }
            .max { $0.compare($1, options: .numeric) == .orderedAscending }
        guard let newest else { return nil }
        return await probe(forge.rawBase(newest) + ".dist/plugins.min.json", get)()
    }

    private static func indexFile(in entries: [Entry]) -> String? {
        branchIndexFiles.first { name in entries.contains { $0.type == "file" && $0.name == name } }
    }

    /// A `gh-pages` folder's listing: the API, else GitHub's own tree page (the API allows 60 requests an hour without
    /// a sign-in).
    private static func entries(_ forge: Forge, at path: String, get: Fetch) async -> [Entry] {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-_.!~*'()")
        let suffix = path.isEmpty ? "" : "/" + (path.addingPercentEncoding(withAllowedCharacters: allowed) ?? path)
        let listed = await array(get("\(forge.api)/contents\(suffix)?ref=gh-pages")).compactMap { item -> Entry? in
            guard let name = item["name"] as? String, let type = item["type"] as? String else { return nil }
            return Entry(name: name, type: type)
        }
        if !listed.isEmpty {
            return listed
        }
        let page = await get("https://github.com/\(forge.owner)/\(forge.repo)/tree/gh-pages\(suffix)") ?? ""
        let pattern = #""name":"([^"]+)","path":"[^"]*","contentType":"(file|directory)""#
        return zip(all(pattern, in: page, group: 1), all(pattern, in: page, group: 2))
            .map { Entry(name: $0, type: $1 == "directory" ? "dir" : "file") }
    }
}
