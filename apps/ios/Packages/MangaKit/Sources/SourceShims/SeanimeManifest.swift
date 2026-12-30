import Foundation
import JavaScriptCore

/// `__seanimeShim.parseManifest` run in a bare context: what kind of extension a manifest is, and why one cannot run.
public struct SeanimeManifest: Sendable {
    /// The shim's whole answer as JSON (`kind`, `settings` rows and the rest).
    public let raw: String
    public let id: String
    public let name: String
    public let version: String
    public let kind: String
    public let lang: String
    public let nsfw: Bool
    public let icon: String?
    public let website: String?
    public let supported: Bool
    public let reason: String?
    public let payloadURL: URL?
    public let hasPayload: Bool
    /// The inline payload, when the manifest carries its code.
    public let payload: String?

    /// Nil when the text is not a manifest.
    public static func parse(_ text: String, url: URL) throws -> SeanimeManifest? {
        guard let manifest = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              manifest["id"] != nil, manifest["manifestURI"] != nil || manifest["type"] != nil,
              let context = try makeContext() else { return nil }
        return read(text, url: url, manifest: manifest, in: context)
    }

    /// A Seanime list (a top-level array of manifests): each item read with the same rules, in one shared context.
    /// An item is `(manifest, address it resolves against, its JSON object)`; its own `manifestURI` when absolute, else
    /// the list's.
    public static func parseList(_ text: String, url: URL) throws -> [(
        manifest: SeanimeManifest,
        address: URL,
        item: [String: Any]
    )] {
        guard let items = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [[String: Any]],
              let context = try makeContext() else { return [] }
        return items.compactMap { item in
            // A row with no address (a broken one in a real list) is left out, not the whole list.
            guard item["id"] != nil, item["type"] != nil, hasAddress(item),
                  let data = try? JSONSerialization.data(withJSONObject: item),
                  let itemText = String(data: data, encoding: .utf8) else { return nil }
            let address = (item["manifestURI"] as? String)
                .flatMap { URL(string: $0, relativeTo: url)?.absoluteURL } ?? url
            return read(itemText, url: address, manifest: item, in: context).map { ($0, address, item) }
        }
    }

    /// Whether a JSON array looks like a Seanime list: objects with `id` and `type`, naming manifests or code
    /// (`manifestURI`, `payloadURI`). One entry without an address doesn't spoil the list.
    public static func looksLikeList(_ items: [[String: Any]]) -> Bool {
        !items.isEmpty && items.allSatisfy { $0["id"] != nil && $0["type"] != nil }
            && items.contains { $0["manifestURI"] != nil || $0["payloadURI"] != nil }
    }

    private static func hasAddress(_ item: [String: Any]) -> Bool {
        ["manifestURI", "payloadURI", "payload"].contains { (item[$0] as? String)?.isEmpty == false }
    }

    /// The manifest a summary row has to fetch before it installs, or nil when it carries its code already.
    public static func ownManifest(_ item: [String: Any], address: URL) -> URL? {
        guard (item["payload"] as? String ?? "").isEmpty, item["payloadURI"] == nil,
              let link = item["manifestURI"] as? String,
              let url = URL(string: link, relativeTo: address)?.absoluteURL,
              ["http", "https"].contains(url.scheme ?? "")
        else { return nil }
        return url
    }

    /// A marketplace lists summaries that name the extension's own manifest; installing needs that one (it carries
    /// `payload` or `payloadURI`). A manifest that already has its code comes back as it is.
    public static func complete(
        manifest text: String, address: URL, session: URLSession = .shared
    ) async throws -> (manifest: String, address: URL) {
        guard let object = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) as? [String: Any],
              let url = ownManifest(object, address: address)
        else { return (text, address) }
        let (data, response) = try await session.data(for: URLRequest(
            url: url,
            cachePolicy: .reloadIgnoringLocalCacheData
        ))
        if let http = response as? HTTPURLResponse, !(200 ..< 300).contains(http.statusCode) {
            throw URLError(.badServerResponse, userInfo: [
                NSLocalizedDescriptionKey: "\(url.host() ?? url.absoluteString) answered HTTP \(http.statusCode) for the manifest.",
            ])
        }
        return (String(decoding: data, as: UTF8.self), url)
    }

    private static func makeContext() throws -> JSContext? {
        guard let context = JSContext() else { return nil }
        context.exceptionHandler = { _, _ in }
        for path in ["common/shim-base.js", "seanime/seanime-shim.js"] {
            try context.evaluateScript(SourceShims.source(path))
        }
        return context
    }

    private static func read(
        _ text: String,
        url: URL,
        manifest: [String: Any],
        in context: JSContext
    ) -> SeanimeManifest? {
        context.setObject(text, forKeyedSubscript: "a0" as NSString)
        context.setObject(url.absoluteString, forKeyedSubscript: "a1" as NSString)
        guard let result = context.evaluateScript("JSON.stringify(__seanimeShim.parseManifest(a0, a1))")?.toString(),
              let value = (try? JSONSerialization.jsonObject(with: Data(result.utf8))) as? [String: Any]
        else { return nil }
        return SeanimeManifest(
            raw: result, id: value["id"] as? String ?? "", name: value["name"] as? String ?? "",
            version: value["version"] as? String ?? "",
            kind: value["kind"] as? String ?? "unknown", lang: value["lang"] as? String ?? "all",
            nsfw: value["nsfw"] as? Bool ?? false, icon: value["icon"] as? String, website: value["website"] as? String,
            supported: value["supported"] as? Bool ?? false, reason: value["reason"] as? String,
            payloadURL: (value["payloadUrl"] as? String).flatMap(URL.init(string:)),
            hasPayload: value["hasPayload"] as? Bool ?? false,
            payload: (manifest["payload"] as? String).flatMap { $0.isEmpty ? nil : $0 }
        )
    }
}
