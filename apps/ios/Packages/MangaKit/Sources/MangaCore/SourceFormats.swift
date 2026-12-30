// swiftlint:disable cyclomatic_complexity line_length
import Foundation

/// What a pasted link or deep link is, across every source format (`contracts/fixtures/sources/format-links.json`,
/// rules 1 to 5; docs/sources-everywhere.md). Pure: no network, so the Add sheet and the tests share it.
public struct DetectedFormat: Equatable, Sendable {
    /// A format id of the table (`sora`, `hayase`, `tsundoku`, `mihon` ...), `server` for a server link, or nil.
    public var format: String?
    public var repoURL: String?
    /// True when `detectLink` answered (informational, as `via` in the fixture).
    public var viaDetectLink: Bool

    public init(format: String?, repoURL: String?, viaDetectLink: Bool = false) {
        self.format = format
        self.repoURL = repoURL
        self.viaDetectLink = viaDetectLink
    }
}

/// What this device does with a format.
public struct SourceFormatInfo: Equatable, Sendable {
    public enum Status: String, Sendable { case works, server, missing, never }

    public var id: String
    public var name: String
    /// On iPhone and iPad.
    public var status: Status
    /// Shown by the Add sheet when the format is not `works`.
    public var message: String
}

public enum SourceFormats {
    private static let formatSchemes: Set<String> = [
        "aidoku", "paperback", "mana", "suwatte", "hayase", "shosetsu", "lnreader", "aniyomi",
    ]
    private static let unwrapSchemes: Set<String> = ["tachiyomi", "mihon", "yorin"]

    /// The iPhone and iPad column of the status table. A test compares it with `format-links.json`; flip an entry to
    /// `works` in the change that lands the format.
    public static let formats: [SourceFormatInfo] = [
        info("mihon", "Mihon extensions", .works), info("aniyomi", "Aniyomi extensions", .works),
        info("cloudstream", "CloudStream repositories", .works), info("yorin-js", "Yorin JS repositories", .works),
        info("stremio", "Stremio add-ons", .works), info("nuvio", "Nuvio providers", .works),
        info("lnreader", "LNReader plugins", .works), info("aidoku", "Aidoku sources", .works),
        // The shared Kotlin extension host runs them (docs/sources-everywhere.md, step 4).
        info("tsundoku", "Tsundoku extensions", .works),
        info("sora", "Sora modules", .works), info("hayase", "Hayase extensions", .works),
        info("paperback", "Paperback repositories", .works), info("mana", "Mana sources", .works),
        info("seanime", "Seanime extensions", .works), info("ireader", "IReader repositories", .works),
        info("kotatsu", "Kotatsu parsers", .works), info("shosetsu", "Shosetsu repositories", .works),
        info("suwatte", "Suwatte runners", .works),
        SourceFormatInfo(id: "echo", name: "Echo extensions", status: .never, message: "Needs a music player, not in Yorin yet"),
    ]

    private static func info(_ id: String, _ name: String, _ status: SourceFormatInfo.Status) -> SourceFormatInfo {
        SourceFormatInfo(id: id, name: name, status: status, message: "\(name) don't run on this device yet")
    }

    public static func info(for format: String) -> SourceFormatInfo? {
        formats.first { $0.id == format }
    }

    /// `detectFormat(url, fetched?)`.
    public static func detectFormat(_ url: String, fetched: String? = nil) -> DetectedFormat {
        let text = url.trimmingCharacters(in: .whitespacesAndNewlines)
        let scheme = scheme(of: text)
        if let scheme, formatSchemes.contains(scheme) {
            return DetectedFormat(format: scheme, repoURL: urlParameter(text))
        }
        var link = text
        if let scheme, unwrapSchemes.contains(scheme) {
            link = urlParameter(text) ?? text
        } else {
            let path = String(text.split(whereSeparator: { $0 == "?" || $0 == "#" }).first ?? "")
            let lower = path.lowercased()
            if lower.hasSuffix(".jar") { return DetectedFormat(format: "kotatsu", repoURL: text) }
            if lower.hasSuffix(".eapk") { return DetectedFormat(format: "echo", repoURL: text) }
            if lower.hasSuffix("/versioning.json") {
                return DetectedFormat(format: "paperback", repoURL: String(path.dropLast("/versioning.json".count)))
            }
            if let fetched, let format = format(body: fetched) {
                return DetectedFormat(format: format, repoURL: text)
            }
        }
        let kind = SourceLinks.detectLink(link, fetched: fetched)
        let format: String? = switch kind {
        case .unsupported: RepositoryLinkCheck.kind(url: link, body: fetched.map { Data($0.utf8) }) == .aniyomi ? "aniyomi" : "mihon"
        case .aidokuList: "aidoku"
        case .novelRepo: "lnreader"
        case .nuvioRepo: "nuvio"
        case .stremioAddon: "stremio"
        case .skystreamRepo: "cloudstream"
        case .mangaRepo, .mediaRepo: "yorin-js"
        case .jellyfinServer, .opdsServer, .suwayomiServer: "server"
        case .unknown: nil
        }
        return DetectedFormat(format: format, repoURL: format == nil ? nil : link, viaDetectLink: true)
    }

    private static func scheme(of text: String) -> String? {
        guard let colon = text.firstIndex(of: ":"), colon != text.startIndex else { return nil }
        let candidate = text[..<colon]
        guard candidate.first?.isLetter == true,
              candidate.allSatisfy({ $0.isLetter || $0.isNumber || "+-.".contains($0) }) else { return nil }
        return candidate.lowercased()
    }

    private static func urlParameter(_ text: String) -> String? {
        guard let question = text.firstIndex(of: "?") else { return nil }
        let query = text[text.index(after: question)...].split(separator: "#", maxSplits: 1).first ?? ""
        for part in query.split(separator: "&") {
            let pair = part.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
            if pair.first == "url" || pair.first == "list" {
                let raw = pair.count > 1 ? String(pair[1]) : ""
                return raw.replacingOccurrences(of: "+", with: " ").removingPercentEncoding ?? raw
            }
        }
        return nil
    }

    /// Rule 4: a JSON body that names a format by its shape.
    private static func format(body: String) -> String? {
        guard let root = try? JSONSerialization.jsonObject(with: Data(body.utf8)) else { return nil }
        if let array = root as? [Any] {
            let entries = array.compactMap { $0 as? [String: Any] }
            if !array.isEmpty, entries.count == array.count, entries.allSatisfy({ $0["type"] != nil && $0["code"] != nil }) {
                return "hayase"
            }
            // A Seanime marketplace: a list of manifests (`id`, `type` and `manifestURI` or `payloadURI`).
            if !entries.isEmpty, entries.count == array.count,
               entries.allSatisfy({ $0["id"] != nil && $0["type"] != nil }),
               entries.contains(where: { $0["manifestURI"] != nil || $0["payloadURI"] != nil }) {
                return "seanime"
            }
            let mihon = entries.filter { $0["pkg"] != nil && $0["apk"] != nil }
            if !mihon.isEmpty {
                if mihon.contains(where: {
                    $0["jar"] != nil || ($0["name"] as? String)?.hasPrefix("IReader:") == true
                        || ($0["pkg"] as? String)?.hasPrefix("ireader.") == true
                }) {
                    return "ireader"
                }
                let tsundoku = mihon.contains { entry in
                    (entry["name"] as? String)?.hasPrefix("Tsundoku:") == true
                        || (entry["sources"] as? [[String: Any]] ?? []).contains { ($0["isNovelSource"] as? Bool) == true }
                }
                if tsundoku { return "tsundoku" }
            }
            return nil
        }
        guard let object = root as? [String: Any] else { return nil }
        if object["sourceName"] != nil, object["scriptUrl"] != nil || object["searchBaseUrl"] != nil { return "sora" }
        if object["extensions"] is [Any], object["manifestVersion"] != nil { return "hayase" }
        if object["builtWith"] != nil, object["sources"] is [Any] { return "paperback" }
        if object["repositoryName"] != nil, object["sources"] is [Any] { return "mana" }
        if object["manifestURI"] != nil, (object["type"] as? String)?.hasSuffix("-provider") == true { return "seanime" }
        if object["runners"] is [Any] { return "suwatte" }
        if object["sources"] is [Any], object["listName"] != nil || object["catalogVersion"] != nil { return "suwatte" }
        if object["scripts"] is [Any], object["libraries"] is [Any] { return "shosetsu" }
        return nil
    }
}
