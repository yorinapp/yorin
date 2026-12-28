import Foundation
import MediaCore

/// What subtitle add-ons are told about the file being played: its name (from the stream URL when the add-on gave
/// none), size and OpenSubtitles hash (two 64 KB range reads, for local and debrid files).
enum SubtitleFileHints {
    private static let cache = HintCache()

    static func hints(for stream: MediaStream) async -> StremioFileHints? {
        if let cached = await cache.hints[stream.url] {
            return cached
        }
        var hints = StremioFileHints(filename: SubtitleHints.filename(fromURL: stream.url), videoSize: stream.sizeBytes)
        let isTorrent = await TorrentStreaming.shared.isTorrent(stream.url)
        if stream.container != .hls, !isTorrent, let url = URL(string: stream.url),
           let hashed = await openSubtitlesHash(url: url, headers: stream.headers) {
            hints.videoSize = hashed.size
            hints.videoHash = hashed.hash
        }
        let result = hints.isEmpty ? nil : hints
        await cache.set(stream.url, result)
        return result
    }

    private static func openSubtitlesHash(url: URL, headers: [String: String]) async -> (size: Int64, hash: String)? {
        if url.isFileURL {
            return fileHash(url)
        }
        guard ["http", "https"].contains(url.scheme?.lowercased() ?? "") else { return nil }
        let chunk = OpenSubtitlesHash.chunk
        guard let head = await range(url, headers, "bytes=0-\(chunk - 1)"), let total = head.total,
              let ranges = OpenSubtitlesHash.ranges(size: total),
              let tail = await range(url, headers, ranges.tail),
              let hash = OpenSubtitlesHash.compute(size: total, head: head.data, tail: tail.data) else { return nil }
        return (total, hash)
    }

    private static func range(_ url: URL, _ headers: [String: String], _ value: String) async
        -> (data: Data, total: Int64?)? {
        var request = URLRequest(url: url, timeoutInterval: 8)
        for (name, header) in PlainAgentHosts.shared.headers(for: headers, host: url.host()) {
            request.setValue(header, forHTTPHeaderField: name)
        }
        request.setValue(value, forHTTPHeaderField: "Range")
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        guard let (data, response) = try? await URLSession.shared.data(for: request),
              let http = response as? HTTPURLResponse, http.statusCode == 206, data.count == OpenSubtitlesHash.chunk
        else { return nil }
        // "bytes 0-65535/1234567"
        let total = http.value(forHTTPHeaderField: "Content-Range")?.split(separator: "/").last.flatMap { Int64($0) }
        return (data, total)
    }

    private static func fileHash(_ url: URL) -> (size: Int64, hash: String)? {
        guard let handle = try? FileHandle(forReadingFrom: url),
              let size = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? Int64) ?? nil,
              size >= Int64(OpenSubtitlesHash.chunk) else { return nil }
        defer { try? handle.close() }
        guard let head = try? handle.read(upToCount: OpenSubtitlesHash.chunk),
              (try? handle.seek(toOffset: UInt64(size) - UInt64(OpenSubtitlesHash.chunk))) != nil,
              let tail = try? handle.read(upToCount: OpenSubtitlesHash.chunk),
              let hash = OpenSubtitlesHash.compute(size: size, head: head, tail: tail) else { return nil }
        return (size, hash)
    }

    private actor HintCache {
        var hints: [String: StremioFileHints?] = [:]

        func set(_ url: String, _ value: StremioFileHints?) {
            hints[url] = value
            if hints.count > 32, let first = hints.keys.first {
                hints[first] = nil
            }
        }
    }
}
