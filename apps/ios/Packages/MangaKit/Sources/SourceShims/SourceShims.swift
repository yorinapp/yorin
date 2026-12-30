import CryptoKit
import Foundation

/// The step 3 and 5 shims (`contracts/source-shims`: Paperback, Mana, Suwatte, Seanime and IReader, and the common
/// bases): plain JS, the same bytes on every platform. A copy that does not match `shims.sha256` is refused, like the
/// media prelude. (Sora and Hayase keep their copies in MediaRuntime.)
public enum SourceShims {
    public enum ShimError: Error, LocalizedError, Equatable {
        case missing(String)
        case integrity(path: String)

        public var errorDescription: String? {
            switch self {
            case let .missing(path): "The \(path) shim is missing from the app"
            case let .integrity(path): "The bundled \(path) shim does not match its pin"
            }
        }
    }

    /// Every shim this target bundles, by the path the pin file names it by.
    public static let paths = [
        "common/shim-base.js", "common/manga-base.js", "paperback/paperback-shim.js", "mana/mana-shim.js",
        "suwatte/suwatte-shim.js", "seanime/seanime-shim.js", "ireader/ireader-shim.js",
    ]

    /// The pins, by path (`paperback/paperback-shim.js`).
    public static let pins: [String: String] = {
        guard let url = Bundle.module.url(forResource: "shims", withExtension: "sha256"),
              let text = try? String(contentsOf: url, encoding: .utf8)
        else { return [:] }
        var result: [String: String] = [:]
        for line in text.split(whereSeparator: \.isNewline) {
            let parts = line.split(whereSeparator: \.isWhitespace).map(String.init)
            if parts.count == 2 {
                result[parts[1]] = parts[0]
            }
        }
        return result
    }()

    /// The shim's text; throws when it is missing or does not match its pin.
    public static func source(_ path: String) throws -> String {
        let name = (path as NSString).lastPathComponent
        guard let url = Bundle.module.url(forResource: (name as NSString).deletingPathExtension, withExtension: "js"),
              let data = try? Data(contentsOf: url), let text = String(data: data, encoding: .utf8)
        else { throw ShimError.missing(path) }
        guard let pin = pins[path], pin == sha256Hex(data) else { throw ShimError.integrity(path: path) }
        return text
    }

    /// SHA-256 of the bundled file, for tests; empty when it is missing.
    public static func sha256(_ path: String) -> String {
        let name = (path as NSString).lastPathComponent
        guard let url = Bundle.module.url(forResource: (name as NSString).deletingPathExtension, withExtension: "js"),
              let data = try? Data(contentsOf: url)
        else { return "" }
        return sha256Hex(data)
    }

    static func sha256Hex(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }
}
