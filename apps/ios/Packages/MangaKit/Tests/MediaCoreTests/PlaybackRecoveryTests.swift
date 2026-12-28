import Foundation
import Testing
@testable import MediaCore

/// The player's recovery steps, the user-agent rules, the anime id fallback, subtitle hints and the OpenSubtitles hash
/// (`docs/streaming-reliability.md`).
struct PlaybackRecoveryTests {
    @Test func classifiesEngineText() {
        #expect(PlaybackFailureClassifier.classify(message: "HTTP error 403 Forbidden") == .init(kind: .http, status: 403))
        #expect(PlaybackFailureClassifier.classify(message: "404") == .init(kind: .http, status: 404))
        #expect(PlaybackFailureClassifier.classify(message: "The request timed out.").kind == .timeout)
        #expect(PlaybackFailureClassifier.classify(message: "Connection reset by peer").kind == .reset)
        #expect(PlaybackFailureClassifier.classify(message: "The Internet connection appears to be offline").kind == .network)
        #expect(PlaybackFailureClassifier.classify(message: "mpv could not open the stream: Failed to recognize file format").kind == .unsupported)
        #expect(PlaybackFailureClassifier.classify(message: "Could not initialize the video decoder").kind == .decoder)
        #expect(PlaybackFailureClassifier.classify(domain: "CoreMediaErrorDomain", code: -12660) == .init(kind: .http, status: 403))
        #expect(PlaybackFailureClassifier.classify(domain: NSURLErrorDomain, code: NSURLErrorTimedOut)?.kind == .timeout)
        #expect(PlaybackFailureClassifier.classify(domain: "AVFoundationErrorDomain", code: -11800) == nil)
    }

    @Test func transientRetriesTwiceThenFailsOver() {
        var recovery = PlaybackRecovery()
        let url = "https://example.org/a.mp4"
        let down = EngineFailureClass(kind: .network)
        let first = recovery.decide(down, phase: .playing, engineSwitchPossible: true, url: url)
        #expect(first.action == .retry && first.delayMs == 1500 && !first.recordMirrorFailure)
        let second = recovery.decide(down, phase: .playing, engineSwitchPossible: true, url: url)
        #expect(second.action == .rebuild)
        let third = recovery.decide(down, phase: .playing, engineSwitchPossible: true, url: url)
        #expect(third.action == .failover && third.recordMirrorFailure)
    }

    @Test func permanentSwitchesEngineOnceWhileStarting() {
        var recovery = PlaybackRecovery()
        let url = "https://example.org/a.mkv"
        let bad = EngineFailureClass(kind: .unsupported)
        #expect(recovery.decide(bad, phase: .starting, engineSwitchPossible: true, url: url).action == .switchEngine)
        #expect(recovery.decide(bad, phase: .starting, engineSwitchPossible: true, url: url).action == .failover)
        var fresh = PlaybackRecovery()
        #expect(fresh.decide(bad, phase: .starting, engineSwitchPossible: false, url: url).action == .failover)
        #expect(fresh.decide(.init(kind: .http, status: 404), phase: .starting, engineSwitchPossible: true, url: url)
            .action == .failover)
    }

    @Test func expiringLinkIsRefreshedOnce() {
        var recovery = PlaybackRecovery()
        let url = "https://example.org/a.mp4?token=abc"
        let forbidden = EngineFailureClass(kind: .http, status: 403)
        #expect(recovery.decide(forbidden, phase: .playing, engineSwitchPossible: false, url: url).action == .refreshLink)
        #expect(recovery.decide(forbidden, phase: .playing, engineSwitchPossible: false, url: url).action == .failover)
    }

    @Test func stallsSeekThenRebuildThenFailOver() {
        var recovery = PlaybackRecovery()
        let one = recovery.stall(positionMs: 10000, bufferedEndMs: 12000)
        #expect(one.action == .seekPastBuffer && one.seekToMs == 12500)
        let two = recovery.stall(positionMs: 10000, bufferedEndMs: 12000)
        #expect(two.action == .rebuild && two.seekToMs == 10000)
        #expect(recovery.stall(positionMs: 10000, bufferedEndMs: 12000).action == .failover)
    }

    @Test func refreshFindsTheSameStream() {
        let old = MediaStream(url: "https://example.org/old", quality: "1080p", label: "A", infoHash: "AB12", fileIdx: 2)
        let fresh = [
            MediaStream(url: "https://example.org/x", quality: "1080p", label: "B", infoHash: "ab12", fileIdx: 2),
            MediaStream(url: "https://example.org/y", quality: "1080p", label: "A", infoHash: "ab12", fileIdx: 3),
            MediaStream(url: "https://example.org/new", quality: "1080p", label: "A", infoHash: "ab12", fileIdx: 2),
        ]
        #expect(StreamRefresh.match(old, in: fresh)?.url == "https://example.org/new")
        let plain = MediaStream(url: "https://example.org/p", quality: "720p", label: "A")
        let again = [MediaStream(url: "https://example.org/q", quality: "720p", label: "A")]
        #expect(StreamRefresh.match(plain, in: again)?.url == "https://example.org/q")
        #expect(StreamRefresh.match(plain, in: []) == nil)
    }

    @Test func userAgentRules() {
        #expect(StreamUserAgent.addon(version: "1.2") == "Yorin/1.2")
        #expect(StreamUserAgent.headers(for: [:])["User-Agent"] == StreamUserAgent.browser)
        #expect(StreamUserAgent.headers(for: ["user-agent": "X"]) == ["user-agent": "X"])
        #expect(StreamUserAgent.retriesWithPlainAgent(status: 403) && StreamUserAgent.retriesWithPlainAgent(status: 428))
        #expect(!StreamUserAgent.retriesWithPlainAgent(status: 404))
        let hosts = PlainAgentHosts()
        #expect(hosts.headers(for: [:], host: "cdn.example.org")["User-Agent"] != nil)
        hosts.remember(host: "CDN.example.org")
        #expect(hosts.headers(for: [:], host: "cdn.example.org").isEmpty)
    }

    @Test func addOnCallsCarryTheYorinAgent() async throws {
        let inner = RecordingHTTP()
        let http = UserAgentMediaHTTP(inner: inner, userAgent: "Yorin/1.0")
        _ = try await http.get("https://example.org/a", headers: ["Accept": "x"])
        _ = try await http.get("https://example.org/b", headers: ["user-agent": "Own"])
        #expect(inner.headers[0]["User-Agent"] == "Yorin/1.0")
        #expect(inner.headers[1] == ["user-agent": "Own"])
    }

    @Test func upstreamRetriesOnlyTransientTrouble() {
        #expect(UpstreamRetry.shouldRetry(status: 503, urlErrorCode: nil))
        #expect(!UpstreamRetry.shouldRetry(status: 403, urlErrorCode: nil))
        #expect(UpstreamRetry.shouldRetry(status: nil, urlErrorCode: NSURLErrorTimedOut))
        #expect(UpstreamRetry.shouldRetry(status: nil, urlErrorCode: NSURLErrorNetworkConnectionLost))
        #expect(!UpstreamRetry.shouldRetry(status: nil, urlErrorCode: NSURLErrorCancelled))
    }

    @Test func animeRefsFallBackInOrder() async throws {
        #expect(AnimeRefFallback.order(["tt1:1:2", "mal:5", "kitsu:9", "kitsu:9"]) == ["kitsu:9", "mal:5", "tt1:1:2"])
        let asked = AskLog()
        let answer = try await AnimeRefFallback.firstAnswer(["tt1:1:2", "mal:5", "kitsu:9"], isEmpty: { $0.isEmpty }) {
            asked.add($0)
            return $0.hasPrefix("mal") ? ["stream"] : []
        }
        #expect(answer == ["stream"])
        #expect(asked.refs == ["kitsu:9", "mal:5"])
        let none = try await AnimeRefFallback.firstAnswer(["kitsu:1"], isEmpty: { $0.isEmpty }) { _ in [String]() }
        #expect(none == [])
    }

    @Test func subtitleFilenameAndHash() {
        #expect(SubtitleHints.filename(fromURL: "https://cdn.example.org/a/Show.S01E02.1080p.mkv?x=1") == "Show.S01E02.1080p.mkv")
        #expect(SubtitleHints.filename(fromURL: "https://cdn.example.org/a/My%20Show.mp4") == "My Show.mp4")
        #expect(SubtitleHints.filename(fromURL: "https://cdn.example.org/master.m3u8") == nil)
        #expect(SubtitleHints.filename(fromURL: "yorin-torbox://abc") == nil)
        let hints = SubtitleHints.completing(nil, streamURL: "https://cdn.example.org/Film.2020.mkv")
        #expect(hints?.filename == "Film.2020.mkv")
        #expect(SubtitleHints.completing(StremioFileHints(filename: "own.mkv"), streamURL: "https://cdn.example.org/x.mp4")?
            .filename == "own.mkv")
        // The size plus the little-endian words of both chunks: all zero leaves the size.
        let zeros = Data(count: OpenSubtitlesHash.chunk)
        #expect(OpenSubtitlesHash.compute(size: 1_048_576, head: zeros, tail: zeros) == "0000000000100000")
        var ones = Data(count: OpenSubtitlesHash.chunk)
        ones[0] = 1
        #expect(OpenSubtitlesHash.compute(size: 1_048_576, head: ones, tail: zeros) == "0000000000100001")
        #expect(OpenSubtitlesHash.compute(size: 100, head: zeros, tail: zeros) == nil)
        #expect(OpenSubtitlesHash.ranges(size: 200_000)?.tail == "bytes=134464-199999")
    }

    @Test func timeoutsFollowTheSpec() {
        #expect(StreamTimeouts.addon == .seconds(25))
        #expect(StreamTimeouts.engineAddon == .seconds(60))
        #expect(StreamTimeouts.provider == .seconds(30))
        #expect(StreamTimeouts.animeIDLookup == .seconds(8))
    }
}

private final class RecordingHTTP: MediaHTTP, @unchecked Sendable {
    private let lock = NSLock()
    private var log: [[String: String]] = []
    var headers: [[String: String]] {
        lock.withLock { log }
    }

    func get(_: String, headers: [String: String]) async throws -> MediaHTTPResponse {
        lock.withLock { log.append(headers) }
        return MediaHTTPResponse(status: 200, body: Data())
    }
}

private final class AskLog: @unchecked Sendable {
    private let lock = NSLock()
    private var list: [String] = []
    var refs: [String] {
        lock.withLock { list }
    }

    func add(_ ref: String) {
        lock.withLock { list.append(ref) }
    }
}
