package eu.kanade.tachiyomi.ui.player

import androidx.media3.common.PlaybackException
import mihon.feature.media.core.PlaybackPolicy
import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class StreamUserAgentsTest {
    private fun client(agents: StreamUserAgents, seen: MutableList<String?>, answer: (String?) -> Int) =
        OkHttpClient.Builder()
            .addInterceptor(agents)
            .addInterceptor(
                Interceptor { chain ->
                    val ua = chain.request().header("User-Agent")
                    seen += ua
                    Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(answer(ua))
                        .message("x").build()
                },
            )
            .build()

    @Test
    fun `a stream without a User-Agent gets a browser one, a refused host is asked again with a plain one`() {
        val seen = mutableListOf<String?>()
        val agents = StreamUserAgents("Plain/1")
        val http = client(agents, seen) { if (it == StreamUserAgents.BROWSER) 403 else 200 }
        assertEquals(200, http.newCall(Request.Builder().url("https://cdn.example.org/a").build()).execute().code)
        assertEquals(listOf(StreamUserAgents.BROWSER, "Plain/1"), seen)
        seen.clear()
        http.newCall(Request.Builder().url("https://cdn.example.org/b").build()).execute().close()
        assertEquals(listOf("Plain/1"), seen)
    }

    @Test
    fun `a stream's own User-Agent is kept and never retried`() {
        val seen = mutableListOf<String?>()
        val http = client(StreamUserAgents("Plain/1"), seen) { 403 }
        val request = Request.Builder().url("https://cdn.example.org/a").header("User-Agent", "Own/1").build()
        assertEquals(403, http.newCall(request).execute().code)
        assertEquals(listOf<String?>("Own/1"), seen)
    }

    @Test
    fun `Media3 errors map to policy kinds`() {
        assertEquals(
            PlaybackPolicy.FailureKind.HTTP to 403,
            ExoErrors.classify(PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS, 403),
        )
        assertEquals(
            PlaybackPolicy.FailureKind.TIMEOUT to null,
            ExoErrors.classify(PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT, null),
        )
        assertEquals(
            PlaybackPolicy.FailureKind.DECODER to null,
            ExoErrors.classify(PlaybackException.ERROR_CODE_DECODING_FAILED, null),
        )
        assertEquals(
            PlaybackPolicy.FailureKind.UNSUPPORTED to null,
            ExoErrors.classify(PlaybackException.ERROR_CODE_PARSING_CONTAINER_UNSUPPORTED, null),
        )
    }
}
