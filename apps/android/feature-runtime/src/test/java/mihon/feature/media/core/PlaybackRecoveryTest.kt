package mihon.feature.media.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class PlaybackRecoveryTest {
    private fun stream(
        url: String,
        label: String = "A",
        quality: String? = "1080p",
        detail: String? = null,
        torrent: TorrentRef? = null,
        extension: Boolean = false,
    ) = MediaStream(
        url = url,
        label = label,
        quality = quality,
        detail = detail,
        torrent = torrent,
        fromExtension = extension,
    )

    @Test
    fun `the start watchdog waits while the buffer grows and fails after 20 s without growth`() {
        val dog = StartWatchdog(startedAt = 0, capMs = 60_000)
        assertFalse(dog.timedOut(10_000, 500))
        assertFalse(dog.timedOut(25_000, 900))
        assertFalse(dog.timedOut(44_000, 900))
        assertTrue(dog.timedOut(45_000, 900))
    }

    @Test
    fun `the start watchdog stops at the cap, 90 s for a large file`() {
        assertTrue(StartWatchdog(0, 60_000).timedOut(60_000, 10))
        val big = stream("https://cdn.example.org/v").copy(sizeBytes = 16L * 1_073_741_824L)
        assertEquals(90_000, StartWatchdog.capFor(big))
        assertEquals(90_000, StartWatchdog.capFor(stream("https://cdn.example.org/live.ts")))
        assertEquals(60_000, StartWatchdog.capFor(stream("https://cdn.example.org/v.mp4")))
    }

    @Test
    fun `an engine error without a kind is read from its message`() {
        assertEquals(PlaybackPolicy.FailureKind.HTTP to 403, PlaybackRecovery.failureOf("HTTP 403", null, null))
        assertEquals(PlaybackPolicy.FailureKind.UNSUPPORTED to null, PlaybackRecovery.failureOf("boom", null, null))
        assertEquals(
            PlaybackPolicy.FailureKind.TIMEOUT to null,
            PlaybackRecovery.failureOf("x", PlaybackPolicy.FailureKind.TIMEOUT, null),
        )
    }

    @Test
    fun `failover skips a copy of a torrent file already tried and keeps the provider first`() {
        val hash = "a1b2c3d4e5f60718293a4b5c6d7e8f9012345678"
        val failed = stream("u1", "A", torrent = TorrentRef(hash, 1))
        val dup = stream("u2", "A", torrent = TorrentRef(hash.uppercase(), 1))
        val other = stream("u3", "B")
        val same = stream("u4", "A")
        val next = PlaybackRecovery.next(failed, listOf(other, dup, same), listOf(failed), StreamProviderOf)
        assertEquals("u4", next?.url)
    }

    @Test
    fun `failover tries extension sources before add-ons before torrents`() {
        val failed = stream("u1", "W")
        val torrent = stream("u2", "T", torrent = TorrentRef("0123456789abcdef0123456789abcdef01234567"))
        val addon = stream("u3", "X")
        val extension = stream("u4", "E", extension = true)
        val next = PlaybackRecovery.next(failed, listOf(torrent, addon, extension), listOf(failed), StreamProviderOf)
        assertEquals("u4", next?.url)
    }

    @Test
    fun `an uncached debrid stream is never a failover target`() {
        val failed = stream("u1")
        val uncached = stream("u2", "B").copy(debridService = "rd", cached = false)
        assertNull(PlaybackRecovery.next(failed, listOf(uncached), listOf(failed), StreamProviderOf))
    }

    @Test
    fun `a refreshed link is the same torrent file, else the same label and quality`() {
        val hash = "a1b2c3d4e5f60718293a4b5c6d7e8f9012345678"
        val failed = stream("https://old.example.org/f", "A", "1080p")
            .copy(debrid = DebridRef("TB", TorrentRef(hash, 2)))
        val fresh = listOf(
            stream("yorin-torbox://x/1", "A", "1080p").copy(debrid = DebridRef("TB", TorrentRef(hash, 1))),
            stream("yorin-torbox://x/2", "A", "1080p").copy(debrid = DebridRef("TB", TorrentRef(hash, 2))),
        )
        assertEquals("yorin-torbox://x/2", PlaybackRecovery.refreshed(failed, fresh, StreamProviderOf)?.url)

        val plain = stream("https://old.example.org/p", "A", "720p")
        val list =
            listOf(
                stream("https://new.example.org/1080", "A", "1080p"),
                stream("https://new.example.org/720", "A", "720p"),
            )
        assertEquals("https://new.example.org/720", PlaybackRecovery.refreshed(plain, list, StreamProviderOf)?.url)
        assertNull(PlaybackRecovery.refreshed(plain, listOf(stream("https://n/x", "B", "720p")), StreamProviderOf))
    }

    @Test
    fun `a file name comes from the URL when the add-on gave none`() {
        assertEquals(
            "My.Show.S01E02.mkv",
            PlaybackRecovery.filenameOf("https://cdn.example.org/a/My.Show.S01E02.mkv?t=1"),
        )
        assertEquals("My Show 01.mp4", PlaybackRecovery.filenameOf("https://cdn.example.org/My%20Show%2001.mp4"))
        assertNull(PlaybackRecovery.filenameOf("https://cdn.example.org/stream/abc"))
        val given = VideoFileHints(filename = "x.mkv")
        assertEquals(given, PlaybackRecovery.withUrlName(given, "https://cdn.example.org/y.mkv"))
        assertEquals("y.mkv", PlaybackRecovery.withUrlName(null, "https://cdn.example.org/y.mkv")?.filename)
    }

    @Test
    fun `the add-on's response Content-Type wins over the host's`() {
        assertEquals("video/mp4", PlaybackRecovery.contentType("text/plain", mapOf("content-type" to "video/mp4")))
        assertEquals("text/plain", PlaybackRecovery.contentType("text/plain", emptyMap()))
    }

    @Test
    fun `the OpenSubtitles hash of a known file`() {
        // size 131072 and all-zero chunks: the hash is the size
        val zeros = ByteArray(OpenSubtitlesHash.CHUNK)
        assertEquals("0000000000020000", OpenSubtitlesHash.compute(131_072, zeros, zeros))
        val ones = ByteArray(OpenSubtitlesHash.CHUNK).also { it[0] = 1 }
        assertEquals("0000000000020002", OpenSubtitlesHash.compute(131_072, ones, ones))
        assertNull(OpenSubtitlesHash.compute(1_000, zeros, zeros))
        assertEquals(1_234_567L, OpenSubtitlesHash.sizeOf("bytes 0-65535/1234567"))
    }

    @Test
    fun `Hi10p streams rank below other streams when asked to`() {
        val hi10 = stream("https://a.example.org/1", "A", detail = "Show S01E01 1080p x264 10bit")
        val normal = stream("https://a.example.org/2", "B", detail = "Show S01E01 1080p x264")
        val prefs = StreamPreferences(supportsMkv = true, avoidHi10p = true)
        assertEquals(listOf(normal, hi10), StreamRanker.rank(listOf(hi10, normal), prefs).map { it.stream })
        val off = StreamPreferences(supportsMkv = true)
        assertEquals(listOf(hi10, normal), StreamRanker.rank(listOf(hi10, normal), off).map { it.stream })
    }

    private companion object {
        val StreamProviderOf: (MediaStream) -> String? = { it.label }
    }
}
