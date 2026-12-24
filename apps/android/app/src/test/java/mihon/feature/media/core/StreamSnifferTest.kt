package mihon.feature.media.core

import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Test

class StreamSnifferTest {
    private fun bytes(text: String) = text.toByteArray(Charsets.ISO_8859_1)

    @Test
    fun `an HLS playlist is found by its first line`() {
        assertEquals(StreamContainer.HLS, StreamSniffer.fromBytes(bytes("#EXTM3U\n#EXT-X-VERSION:3\n")))
        assertEquals(StreamContainer.HLS, StreamSniffer.fromBytes(bytes("\n  #EXTM3U\n")))
    }

    @Test
    fun `MP4 and MKV are found by their magic bytes`() {
        val mp4 = byteArrayOf(0, 0, 0, 0x20) + bytes("ftypisom")
        assertEquals(StreamContainer.MP4, StreamSniffer.fromBytes(mp4))
        val mkv = byteArrayOf(0x1A, 0x45, 0xDF.toByte(), 0xA3.toByte(), 0x01)
        assertEquals(StreamContainer.MKV, StreamSniffer.fromBytes(mkv))
    }

    @Test
    fun `unrecognised bytes name no container`() {
        assertNull(StreamSniffer.fromBytes(bytes("hello")))
        assertNull(StreamSniffer.fromBytes(ByteArray(0)))
    }

    @Test
    fun `content types map to containers`() {
        assertEquals(StreamContainer.HLS, StreamSniffer.fromContentType("application/vnd.apple.mpegurl"))
        assertEquals(StreamContainer.HLS, StreamSniffer.fromContentType("Application/x-mpegURL; charset=utf-8"))
        assertEquals(StreamContainer.MP4, StreamSniffer.fromContentType("video/mp4"))
        assertEquals(StreamContainer.MKV, StreamSniffer.fromContentType("video/x-matroska"))
        assertNull(StreamSniffer.fromContentType("application/octet-stream"))
        assertNull(StreamSniffer.fromContentType(null))
    }

    @Test
    fun `the bytes beat a wrong content type`() {
        val verdict = StreamSniffer.verdict(200, "application/octet-stream", bytes("#EXTM3U\n"))
        assertEquals(StreamSniffer.Verdict.Container(StreamContainer.HLS), verdict)
    }

    @Test
    fun `the content type decides when the bytes say nothing`() {
        val verdict = StreamSniffer.verdict(206, "video/mp4", bytes("????????"))
        assertEquals(StreamSniffer.Verdict.Container(StreamContainer.MP4), verdict)
    }

    @Test
    fun `an HTML page is not media`() {
        assertEquals(
            StreamSniffer.Verdict.Html,
            StreamSniffer.verdict(200, "text/html", bytes("<!DOCTYPE html><html>")),
        )
        assertEquals(StreamSniffer.Verdict.Html, StreamSniffer.verdict(200, null, bytes("  <html><body>Just a moment")))
    }

    @Test
    fun `a refusing status is reported, a range complaint is not`() {
        assertEquals(StreamSniffer.Verdict.Refused(403), StreamSniffer.verdict(403, "text/html", bytes("<html>")))
        assertEquals(StreamSniffer.Verdict.Refused(503), StreamSniffer.verdict(503, null, ByteArray(0)))
        assertEquals(StreamSniffer.Verdict.Unknown, StreamSniffer.verdict(416, null, ByteArray(0)))
    }
}
