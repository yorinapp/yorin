import Foundation

/// A catalog or subtitles extra (`search`, `genre`, `skip`, `videoHash`, ...).
public typealias StremioExtraValue = (name: String, value: String)

/// Add-on URLs and request paths: `<base>/<resource>/<type>/<id>[/<extra>].json?<query>`
/// (`docs/streaming-reliability.md`, "Routes").
public enum StremioRoutes {
    static let manifestSuffix = "/manifest.json"

    /// The base every resource hangs off: the manifest URL without its fragment, query, `/manifest.json` (any case)
    /// and trailing slashes, with `stremio://` read as `https://`. Idempotent, so a base passed in comes back
    /// unchanged.
    public static func transportBase(manifestURL: String) -> String {
        var base = split(manifestURL).path
        if base.lowercased().hasSuffix(manifestSuffix) {
            base = String(base.dropLast(manifestSuffix.count))
        }
        while base.hasSuffix("/") {
            base.removeLast()
        }
        return base
    }

    /// The manifest URL's query with its `?` ("?key=x"), empty when it has none. Every resource URL keeps it: add-ons
    /// keep the user's key there.
    public static func query(manifestURL: String) -> String {
        split(manifestURL).query
    }

    /// (`stremio://` read as `https://`, fragment dropped) → the part before `?` and the query with its `?` (empty for
    /// none or a bare `?`).
    private static func split(_ url: String) -> (path: String, query: String) {
        var text = url
        if text.lowercased().hasPrefix("stremio://") {
            text = "https://" + text.dropFirst("stremio://".count)
        }
        if let hash = text.firstIndex(of: "#") {
            text = String(text[..<hash])
        }
        guard let mark = text.firstIndex(of: "?") else { return (text, "") }
        let query = String(text[mark...])
        return (String(text[..<mark]), query == "?" ? "" : query)
    }

    /// `<base>/configure`, the add-on's own settings page.
    public static func configureURL(manifestURL: String) -> String {
        transportBase(manifestURL: manifestURL) + "/configure"
    }

    /// A resource request, `<base>/<resource>/<type>/<id>[/<extras>].json?<query>`. `base` may be the manifest URL
    /// (its query is kept) or its transport base. `id` and every extra are encoded (`:` stays, as Stremio ids use it);
    /// extras with an empty value are dropped, the rest go in one path segment as `name=value&name=value`.
    public static func url(
        base: String,
        resource: String,
        type: String,
        id: String,
        extras: [StremioExtraValue] = []
    ) -> String {
        let segment = extras.filter { !$0.value.isEmpty }
            .map { encode($0.name) + "=" + encode($0.value) }
            .joined(separator: "&")
        let tail = segment.isEmpty ? "" : "/" + segment
        let path = "\(transportBase(manifestURL: base))/\(resource)/\(encode(type))/\(encode(id))\(tail).json"
        return path + query(manifestURL: base)
    }

    public static func catalog(
        manifestURL: String,
        catalog: StremioCatalog,
        extras: [StremioExtraValue] = []
    ) -> String {
        url(base: manifestURL, resource: "catalog", type: catalog.type, id: catalog.id, extras: extras)
    }

    public static func meta(manifestURL: String, type: String, id: String) -> String {
        url(base: manifestURL, resource: "meta", type: type, id: id)
    }

    public static func stream(manifestURL: String, type: String, videoId: String) -> String {
        url(base: manifestURL, resource: "stream", type: type, id: videoId)
    }

    /// Subtitles for a video, with the file hints add-ons use to match a release when they're known.
    public static func subtitles(
        manifestURL: String,
        type: String,
        videoId: String,
        hints: StremioFileHints? = nil
    ) -> String {
        var extras: [StremioExtraValue] = []
        if let hash = hints?.videoHash {
            extras.append(("videoHash", hash))
        }
        if let size = hints?.videoSize {
            extras.append(("videoSize", String(size)))
        }
        if let filename = hints?.filename {
            extras.append(("filename", filename))
        }
        return url(base: manifestURL, resource: "subtitles", type: type, id: videoId, extras: extras)
    }

    private static let unreserved: CharacterSet = {
        var set = CharacterSet()
        set.insert(charactersIn: "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_.*~:")
        return set
    }()

    /// Like `encodeURIComponent` (as Java's URLEncoder with `%20`), keeping `:` readable.
    public static func encode(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: unreserved) ?? value
    }

    /// The manifest URL for what the user pasted: trimmed, `stremio://` becomes `https://`, a missing scheme gets
    /// `https://`, and `/manifest.json` is added when it isn't there (a query string is kept after it). Nil for
    /// anything else (another scheme, no host, empty).
    public static func normalizeInstallLink(_ input: String) -> String? {
        var text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let lower = text.lowercased()
        if lower.hasPrefix("stremio://") {
            text = "https://" + text.dropFirst("stremio://".count)
        } else if lower.hasPrefix("http://") || lower.hasPrefix("https://") {
            // Already a web URL.
        } else if text.contains("://") {
            return nil
        } else {
            text = "https://" + text
        }
        guard let host = URLComponents(string: text)?.host, !host.isEmpty else { return nil }
        if let hash = text.firstIndex(of: "#") {
            text = String(text[..<hash])
        }
        var path = text
        var query = ""
        if let mark = text.firstIndex(of: "?") {
            path = String(text[..<mark])
            query = String(text[mark...])
            if query == "?" {
                query = ""
            }
        }
        while path.hasSuffix("/") {
            path.removeLast()
        }
        if !path.lowercased().hasSuffix(manifestSuffix) {
            path += manifestSuffix
        }
        return path + query
    }
}

/// The file a stream plays, as its add-on described it; sent to subtitle add-ons to match a release.
public struct StremioFileHints: Sendable, Hashable, Codable {
    public var filename: String?
    public var videoSize: Int64?
    public var videoHash: String?

    public init(filename: String? = nil, videoSize: Int64? = nil, videoHash: String? = nil) {
        self.filename = filename
        self.videoSize = videoSize
        self.videoHash = videoHash
    }

    public var isEmpty: Bool {
        filename == nil && videoSize == nil && videoHash == nil
    }
}
