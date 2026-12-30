import Foundation
import zlib

/// Mihon's protobuf store index (`index.pb`, the `index_v2` of a `repo.json`; Mihon 0.20.1 and later): the store's
/// name, signing key and contact, and its extension list inline or at `extensionListUrl`. Many repositories publish
/// only this file now, with no `index.min.json` beside it.
///
/// A small hand-written protobuf reader (varints and length-delimited fields; other fields skipped), so MangaCore takes
/// no dependency. Field numbers: `contracts/fixtures/extension-host/README.md`, "The index_v2 schema"; golden cases in
/// `repo-index-v2.json` there (the same ones Android's `ExtensionIndex` passes). The extensions themselves run in the
/// Kotlin extension host; this is what the app reads to name and count a repository before handing it over.
public struct MihonStoreIndex: Equatable, Sendable {
    public struct Source: Equatable, Sendable {
        public var id: Int64 = 0
        public var name = ""
        public var language = ""
        public var homeUrl = ""
    }

    public struct Extension: Equatable, Sendable {
        public var name = ""
        public var packageName = ""
        public var apkUrl = ""
        public var iconUrl = ""
        /// The extension library, `"1.4"` or `"1.6"`.
        public var extensionLib = ""
        public var versionCode: Int64 = 0
        public var versionName = ""
        /// 0 unspecified, 1 safe, 2 mixed, 3 NSFW.
        public var contentWarning = 0
        public var sources: [Source] = []

        /// The one language of its sources, else `all` (Mihon's `toAvailableExtensions`).
        public var language: String {
            let languages = Set(sources.map(\.language))
            return languages.count == 1 ? languages.first! : "all"
        }

        /// `SAFE`, `MIXED` or `NSFW`; an unspecified warning counts as safe, as in Mihon.
        public var contentWarningName: String {
            switch contentWarning {
            case 2: "MIXED"
            case 3: "NSFW"
            default: "SAFE"
            }
        }
    }

    public enum Failure: Error, Equatable {
        case brokenGzip
        case malformed
    }

    public var name = ""
    public var badgeLabel = ""
    public var signingKey = ""
    public var website = ""
    public var discord: String?
    public var iconUrl: String?
    /// The extensions when the store carries them inline (field 101); nil when they are at [extensionListUrl].
    public var extensions: [Extension]?
    public var extensionListUrl: String?

    public init() {}

    /// A store index from the bytes an address answered: gunzipped when they start `1f 8b`, then protobuf. Throws for a
    /// JSON body (`[` or `{` first; read it as JSON instead), broken gzip or a protobuf body that doesn't decode.
    public static func decode(_ data: Data) throws -> MihonStoreIndex {
        let body = try gunzip(data)
        guard !looksLikeJSON(body) else { throw Failure.malformed }
        var store = MihonStoreIndex()
        var reader = Reader(body)
        while case let (field, wire)? = try reader.key() {
            switch (field, wire) {
            case (1, 2): store.name = try reader.string()
            case (2, 2): store.badgeLabel = try reader.string()
            case (3, 2): store.signingKey = try reader.string()
            case (4, 2):
                var contact = try Reader(reader.bytes())
                while case let (field, wire)? = try contact.key() {
                    switch (field, wire) {
                    case (1, 2): store.website = try contact.string()
                    case (2, 2): store.discord = try contact.string()
                    default: try contact.skip(field: field, wire: wire, known: [1, 2])
                    }
                }
            case (5, 2): store.iconUrl = try reader.string()
            case (101, 2): store.extensions = try extensionList(reader.bytes())
            case (102, 2): store.extensionListUrl = try reader.string()
            default: try reader.skip(field: field, wire: wire, known: [1, 2, 3, 4, 5, 101, 102])
            }
        }
        return store
    }

    /// A store's separate extension list in protobuf (`ExtensionList`), gzipped or not.
    public static func decodeList(_ data: Data) throws -> [Extension] {
        let body = try gunzip(data)
        guard !looksLikeJSON(body) else { throw Failure.malformed }
        return try extensionList(body)
    }

    /// Whether the first bytes of an answer can be a protobuf store index: gzip, or field 1 (the store's name).
    public static func looksLikeStore(prefix: Data) -> Bool {
        let bytes = [UInt8](prefix.prefix(2))
        return bytes.count == 2 && ((bytes[0] == 0x1F && bytes[1] == 0x8B) || bytes[0] == 0x0A)
    }

    // MARK: Messages

    private static func extensionList(_ data: Data) throws -> [Extension] {
        var list: [Extension] = []
        var reader = Reader(data)
        while case let (field, wire)? = try reader.key() {
            if field == 1, wire == 2 {
                list.append(try extensionMessage(reader.bytes()))
            } else {
                try reader.skip(field: field, wire: wire, known: [1])
            }
        }
        return list
    }

    private static func extensionMessage(_ data: Data) throws -> Extension {
        var ext = Extension()
        var reader = Reader(data)
        while case let (field, wire)? = try reader.key() {
            switch (field, wire) {
            case (1, 2): ext.name = try reader.string()
            case (2, 2): ext.packageName = try reader.string()
            case (3, 2):
                var resources = try Reader(reader.bytes())
                while case let (field, wire)? = try resources.key() {
                    switch (field, wire) {
                    case (1, 2): ext.apkUrl = try resources.string()
                    case (2, 2): ext.iconUrl = try resources.string()
                    default: try resources.skip(field: field, wire: wire, known: [1, 2])
                    }
                }
            case (4, 2): ext.extensionLib = try reader.string()
            case (5, 0): ext.versionCode = Int64(bitPattern: try reader.varint())
            case (6, 2): ext.versionName = try reader.string()
            case (7, 0): ext.contentWarning = Int(truncatingIfNeeded: try reader.varint())
            case (8, 2): ext.sources.append(try source(reader.bytes()))
            default: try reader.skip(field: field, wire: wire, known: [1, 2, 3, 4, 5, 6, 7, 8])
            }
        }
        return ext
    }

    private static func source(_ data: Data) throws -> Source {
        var source = Source()
        var reader = Reader(data)
        while case let (field, wire)? = try reader.key() {
            switch (field, wire) {
            case (1, 0): source.id = Int64(bitPattern: try reader.varint())
            case (2, 2): source.name = try reader.string()
            case (3, 2): source.language = try reader.string()
            case (4, 2): source.homeUrl = try reader.string()
            // Mirrors (5) and the message (7) are not part of what the app reads; field 6 is reserved upstream.
            default: try reader.skip(field: field, wire: wire, known: [1, 2, 3, 4])
            }
        }
        return source
    }

    // MARK: Wire format

    private struct Reader {
        let data: [UInt8]
        var index = 0

        init(_ data: Data) {
            self.data = [UInt8](data)
        }

        /// The next field number and wire type; nil at the end.
        mutating func key() throws -> (Int, Int)? {
            guard index < data.count else { return nil }
            let key = try varint()
            let field = Int(truncatingIfNeeded: key >> 3)
            guard field > 0 else { throw Failure.malformed }
            return (field, Int(key & 7))
        }

        mutating func varint() throws -> UInt64 {
            var result: UInt64 = 0
            var shift: UInt64 = 0
            while index < data.count, shift < 64 {
                let byte = data[index]
                index += 1
                result |= UInt64(byte & 0x7F) << shift
                if byte < 0x80 { return result }
                shift += 7
            }
            throw Failure.malformed
        }

        mutating func bytes() throws -> Data {
            let length = try varint()
            guard length <= UInt64(data.count - index) else { throw Failure.malformed }
            let end = index + Int(length)
            defer { index = end }
            return Data(data[index ..< end])
        }

        mutating func string() throws -> String {
            guard let text = String(data: try bytes(), encoding: .utf8) else { throw Failure.malformed }
            return text
        }

        /// Skips a field this reader doesn't read; a known field of the wrong wire type is an error.
        mutating func skip(field: Int, wire: Int, known: Set<Int>) throws {
            guard !known.contains(field) else { throw Failure.malformed }
            switch wire {
            case 0: _ = try varint()
            case 1: try advance(8)
            case 2: _ = try bytes()
            case 5: try advance(4)
            default: throw Failure.malformed
            }
        }

        mutating func advance(_ count: Int) throws {
            guard count <= data.count - index else { throw Failure.malformed }
            index += count
        }
    }

    private static func looksLikeJSON(_ data: Data) -> Bool {
        var bytes = data.prefix(64)[...]
        if bytes.starts(with: [0xEF, 0xBB, 0xBF]) { bytes = bytes.dropFirst(3) }
        let first = bytes.first { !" \t\r\n".utf8.contains($0) }
        return first == UInt8(ascii: "[") || first == UInt8(ascii: "{")
    }

    /// `data` unpacked when it starts with the gzip magic, else as it is.
    static func gunzip(_ data: Data) throws -> Data {
        guard data.count >= 2, data[data.startIndex] == 0x1F, data[data.startIndex + 1] == 0x8B else { return data }
        var stream = z_stream()
        // 15 + 16: a gzip header.
        guard inflateInit2_(&stream, 15 + 16, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw Failure.brokenGzip
        }
        defer { inflateEnd(&stream) }
        var output = Data()
        var input = data
        let chunk = 64 * 1024
        var buffer = [UInt8](repeating: 0, count: chunk)
        var status: Int32 = Z_OK
        try input.withUnsafeMutableBytes { (raw: UnsafeMutableRawBufferPointer) in
            stream.next_in = raw.bindMemory(to: Bytef.self).baseAddress
            stream.avail_in = uInt(raw.count)
            repeat {
                try buffer.withUnsafeMutableBufferPointer { out in
                    stream.next_out = out.baseAddress
                    stream.avail_out = uInt(chunk)
                    status = inflate(&stream, Z_NO_FLUSH)
                    // Z_BUF_ERROR with nothing left to read: the stream ended early.
                    guard status == Z_OK || status == Z_STREAM_END else { throw Failure.brokenGzip }
                    output.append(out.baseAddress!, count: chunk - Int(stream.avail_out))
                }
                if status == Z_OK, stream.avail_in == 0, stream.avail_out != 0 { throw Failure.brokenGzip }
            } while status != Z_STREAM_END
        }
        return output
    }
}
