import Foundation

/// What subtitle add-ons are asked about the file (Plan 7): a file name from the stream URL when the add-on gave
/// none, and the OpenSubtitles hash.
public enum SubtitleHints {
    /// The last path component of a stream URL when it looks like a video file ("Show.S01E02.1080p.mkv"), decoded;
    /// nil for playlists, extensionless paths and placeholder schemes.
    public static func filename(fromURL url: String) -> String? {
        guard let parsed = URL(string: url), ["http", "https"].contains(parsed.scheme?.lowercased() ?? "") else {
            return nil
        }
        let last = parsed.lastPathComponent.removingPercentEncoding ?? parsed.lastPathComponent
        let ext = (last as NSString).pathExtension.lowercased()
        guard ["mkv", "mp4", "m4v", "avi", "webm", "mov", "ts", "wmv", "flv"].contains(ext), last.count > ext.count + 1
        else { return nil }
        return last
    }

    /// `hints` with a file name from the stream's URL when it has none.
    public static func completing(_ hints: StremioFileHints?, streamURL: String) -> StremioFileHints? {
        var out = hints ?? StremioFileHints()
        if out.filename == nil {
            out.filename = filename(fromURL: streamURL)
        }
        return out.isEmpty ? nil : out
    }
}

/// The OpenSubtitles file hash: the file's size plus the 64-bit little-endian words of its first and last 64 KiB,
/// modulo 2^64, as 16 lower-case hex digits.
public enum OpenSubtitlesHash {
    public static let chunk = 65536

    /// Nil when the file is smaller than one chunk or a chunk has the wrong length.
    public static func compute(size: Int64, head: Data, tail: Data) -> String? {
        guard size >= Int64(chunk), head.count == chunk, tail.count == chunk else { return nil }
        var hash = UInt64(size)
        for part in [head, tail] {
            part.withUnsafeBytes { raw in
                for index in 0 ..< chunk / 8 {
                    hash = hash &+ UInt64(littleEndian: raw.loadUnaligned(fromByteOffset: index * 8, as: UInt64.self))
                }
            }
        }
        let hex = String(hash, radix: 16)
        return String(repeating: "0", count: 16 - hex.count) + hex
    }

    /// The two byte ranges to read: `bytes=0-65535` and the last chunk, for a file of `size` bytes.
    public static func ranges(size: Int64) -> (head: String, tail: String)? {
        guard size >= Int64(chunk) else { return nil }
        return ("bytes=0-\(chunk - 1)", "bytes=\(size - Int64(chunk))-\(size - 1)")
    }
}
