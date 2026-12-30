import Foundation
import SourceShims

/// A Seanime online-streaming provider read for install (`contracts/source-shims/seanime`). Stored as
/// `globalThis.__seanimeEntry = <{manifest, manifestUrl}>; globalThis.__seanimeCode = <the payload>;` and run by the
/// bundled shim, which sets `__mediaExtension` so the source is an ordinary media source.
public struct SeanimeStream: Sendable, Hashable {
    public let entry: MediaRepoEntry
    public let payloadURL: URL?
    public let inlinePayload: String?
    let entryJSON: String

    public init(manifest text: String, address: URL) throws {
        guard let parsed = try SeanimeManifest.parse(text, url: address)
        else { throw MediaRuntimeError.repository("This is not a Seanime extension: the file is not a manifest.") }
        guard parsed.kind == "stream" else {
            throw MediaRuntimeError.repository("This Seanime extension is not an online-streaming provider.")
        }
        if !parsed.supported {
            throw MediaRuntimeError.repository(parsed.reason ?? "This Seanime extension is not supported in Yorin.")
        }
        let manifestObject = (try? JSONSerialization.jsonObject(with: Data(text.utf8))) ?? [:]
        let entryObject: [String: Any] = ["manifest": manifestObject, "manifestUrl": address.absoluteString]
        entryJSON = (try? JSONSerialization.data(withJSONObject: entryObject, options: [.sortedKeys]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "{}"
        payloadURL = parsed.payloadURL
        inlinePayload = parsed.payload
        let settings = ((try? JSONSerialization.jsonObject(with: Data(parsed.raw.utf8)) as? [String: Any])?["settings"] as? [Any]) ?? []
        entry = MediaRepoEntry(
            repository: address, format: .seanime, scriptID: "seanime.\(parsed.id)", name: parsed.name,
            lang: parsed.lang, types: ["anime"], pkg: nil, version: parsed.version, versionCode: nil,
            scriptURL: parsed.payloadURL ?? address, sha256: nil,
            iconURL: parsed.icon.flatMap { URL(string: $0, relativeTo: address)?.absoluteURL }, nsfw: parsed.nsfw,
            mediaApi: 1, baseUrl: parsed.website, hasSettings: !settings.isEmpty
        )
    }

    /// What is stored as the source's script.
    public func bundle(code: String) -> Data {
        let literal = (try? JSONSerialization.data(withJSONObject: [code], options: [.fragmentsAllowed]))
            .map { String(decoding: $0, as: UTF8.self) } ?? "[\"\"]"
        // `[code]` as a JSON array; the global is its first element.
        return Data("globalThis.__seanimeEntry = \(entryJSON);\nglobalThis.__seanimeCode = \(literal)[0];\n".utf8)
    }
}
