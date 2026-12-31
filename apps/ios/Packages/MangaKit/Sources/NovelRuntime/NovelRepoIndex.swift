import Foundation
import NovelCore

/// One plugin a repository offers: an entry of LNReader's `plugins.json`
/// (`{id, name, site, lang, version, url, iconUrl}`).
public struct NovelRepoEntry: Sendable, Hashable, Codable, Identifiable {
    public var repository: URL
    public var pluginID: String
    public var name: String
    public var site: String
    public var lang: String
    public var version: String
    public var scriptURL: URL
    public var iconURL: URL?
    /// IReader JS sources only: the shared runtime next to the source, and the index entry the shim loads with.
    public var runtimeURL: URL?
    public var ireaderEntryJSON: String?
    /// Mana book sources only: the `sources.json` entry as `{source, repoUrl}`, which the shim loads with.
    public var manaEntryJSON: String?

    public init(
        repository: URL,
        pluginID: String,
        name: String,
        site: String,
        lang: String,
        version: String,
        scriptURL: URL,
        iconURL: URL?,
        runtimeURL: URL? = nil,
        ireaderEntryJSON: String? = nil,
        manaEntryJSON: String? = nil
    ) {
        self.runtimeURL = runtimeURL
        self.ireaderEntryJSON = ireaderEntryJSON
        self.manaEntryJSON = manaEntryJSON
        self.repository = repository
        self.pluginID = pluginID
        self.name = name
        self.site = site
        self.lang = lang
        self.version = version
        self.scriptURL = scriptURL
        self.iconURL = iconURL
    }

    /// `md5("lnreader|" + pluginId)`: library entries are keyed by this, whichever repository the plugin came from.
    public var id: Int64 {
        NovelIDs.lnreaderSourceID(pluginID: pluginID)
    }

    /// Whether this entry is a newer version than `installed`.
    public func isNewer(than installed: String) -> Bool {
        NovelVersion(version) > NovelVersion(installed)
    }
}

/// A fetched repository index.
public struct NovelRepoIndex: Sendable, Hashable {
    public var repository: URL
    public var name: String
    public var entries: [NovelRepoEntry]
}

/// Reads an LNReader `plugins.json` (a JSON array).
public enum NovelRepoParser {
    public static func parse(_ data: Data, repository: URL) throws -> NovelRepoIndex {
        guard let array = try? JSONSerialization.jsonObject(with: data) as? [[String: Any]] else {
            throw NovelRuntimeError.repository("The repository index is not a plugins.json array.")
        }
        var seen: Set<String> = []
        var entries: [NovelRepoEntry] = []
        for item in array {
            guard let id = (item["id"] as? String)?.nilIfBlank, !seen.contains(id),
                  let file = (item["url"] as? String)?.nilIfBlank,
                  let scriptURL = URL(string: file, relativeTo: repository)?.absoluteURL
            else { continue }
            seen.insert(id)
            entries.append(NovelRepoEntry(
                repository: repository,
                pluginID: id,
                name: (item["name"] as? String)?.nilIfBlank ?? id,
                site: item["site"] as? String ?? "",
                lang: NovelLanguages.code(item["lang"] as? String ?? ""),
                version: stringValue(item["version"]),
                scriptURL: scriptURL,
                iconURL: (item["iconUrl"] as? String)?.nilIfBlank
                    .flatMap { URL(string: $0, relativeTo: repository)?.absoluteURL }
            ))
        }
        if !array.isEmpty, entries.isEmpty {
            throw NovelRuntimeError.repository("This is not a plugin repository: no entry has an id and a url.")
        }
        return NovelRepoIndex(repository: repository, name: displayName(for: repository), entries: entries)
    }

    private static func stringValue(_ value: Any?) -> String {
        if let text = value as? String {
            return text
        }
        if let number = value as? NSNumber {
            return number.stringValue
        }
        return ""
    }

    /// `owner/repo` for GitHub raw URLs, else the host.
    static func displayName(for url: URL) -> String {
        let host = url.host(percentEncoded: false) ?? url.absoluteString
        let parts = url.pathComponents.filter { $0 != "/" }
        if host == "raw.githubusercontent.com", parts.count >= 2 {
            return "\(parts[0])/\(parts[1])"
        }
        return host
    }
}

/// A lenient semantic version: dot-separated numbers (missing ones are 0), then an optional pre-release, which sorts
/// before the release. A leading `v` is ignored.
public struct NovelVersion: Comparable, Sendable, Hashable {
    public let numbers: [Int]
    public let prerelease: String?

    public init(_ text: String) {
        var core = text.trimmingCharacters(in: .whitespaces)
        if core.lowercased().hasPrefix("v") {
            core.removeFirst()
        }
        core = String(core.split(separator: "+", maxSplits: 1).first ?? "")
        let pieces = core.split(separator: "-", maxSplits: 1).map(String.init)
        var numbers = (pieces.first ?? "").split(separator: ".").map { Int($0.prefix { $0.isNumber }) ?? 0 }
        while numbers.last == 0 {
            numbers.removeLast()
        }
        self.numbers = numbers
        prerelease = pieces.count > 1 ? pieces[1] : nil
    }

    public static func < (lhs: NovelVersion, rhs: NovelVersion) -> Bool {
        for index in 0 ..< max(lhs.numbers.count, rhs.numbers.count) {
            let left = index < lhs.numbers.count ? lhs.numbers[index] : 0
            let right = index < rhs.numbers.count ? rhs.numbers[index] : 0
            if left != right {
                return left < right
            }
        }
        switch (lhs.prerelease, rhs.prerelease) {
        case let (left?, right?): return left.compare(right, options: .numeric) == .orderedAscending
        case (.some, nil): return true
        default: return false
        }
    }
}

extension String {
    var nilIfBlank: String? {
        let text = trimmingCharacters(in: .whitespacesAndNewlines)
        return text.isEmpty ? nil : text
    }
}


/// LNReader's `plugins.json` names languages in words ("English", "Português", "中文"), not codes. A name becomes
/// the ISO code of the language it names; a code stays one, and anything unknown stays as it was (as on Android).
public enum NovelLanguages {
    private static let extra: [String: String] = [
        "multi": "all",
        "bahasa indonesia": "id",
        "bahasa melayu": "ms",
        "chinese": "zh",
        "中文": "zh",
        "简体中文": "zh",
        "繁體中文": "zh",
        "português (brasil)": "pt",
        "brazilian portuguese": "pt",
        "filipino": "fil",
        "tagalog": "fil",
    ]

    private static let byName: [String: String] = {
        var map: [String: String] = [:]
        let english = Locale(identifier: "en")
        for code in Locale.LanguageCode.isoLanguageCodes.map(\.identifier) where code.count == 2 {
            let native = Locale(identifier: code)
            for name in [english.localizedString(forLanguageCode: code), native.localizedString(forLanguageCode: code)] {
                if let key = name.map(normalize), map[key] == nil { map[key] = code }
            }
        }
        return map.merging(extra) { _, new in new }
    }()

    private static func normalize(_ name: String) -> String {
        let marks: Set<Character> = ["\u{200E}", "\u{200F}", "\u{202A}", "\u{202B}", "\u{202C}", "\u{FEFF}"]
        return String(name.filter { !marks.contains($0) })
            .trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
    }

    public static func code(_ name: String) -> String {
        let trimmed = String(name.filter { $0 != "\u{200E}" && $0 != "\u{200F}" })
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.range(of: "^[a-z]{2,3}(-[A-Za-z]{2,4})?$", options: .regularExpression) != nil { return trimmed }
        return byName[normalize(trimmed)] ?? trimmed
    }
}

extension NovelRepoParser {
    /// An IReader `index.min.json`: its JavaScript sources as entries (ids start `ireader.`, so they never meet an
    /// LNReader plugin's); the APK and JAR only ones are counted in `skipped`.
    public static func parseIReader(_ text: String, repository: URL) throws -> (index: NovelRepoIndex, skipped: Int) {
        let entries = try IReaderIndexReader.parse(text, url: repository)
        let runnable = entries.compactMap { entry -> NovelRepoEntry? in
            guard entry.supported, let script = entry.jsURL, !entry.id.isEmpty else { return nil }
            return NovelRepoEntry(
                repository: repository, pluginID: "ireader.\(entry.id)", name: entry.name, site: "", lang: entry.lang,
                version: entry.version, scriptURL: script, iconURL: nil, runtimeURL: entry.runtimeURL,
                ireaderEntryJSON: entry.json
            )
        }
        return (NovelRepoIndex(repository: repository, name: displayName(for: repository), entries: runnable), entries.count - runnable.count)
    }
}
