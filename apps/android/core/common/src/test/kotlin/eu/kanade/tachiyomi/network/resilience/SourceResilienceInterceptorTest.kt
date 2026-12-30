package eu.kanade.tachiyomi.network.resilience

import okhttp3.Interceptor
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class SourceResilienceInterceptorTest {

    private class Env : ChallengeEnvironment {
        var now = 0.0
        var cleared = false
        var hiddenCalls = 0
        var sheetCalls = 0
        var hiddenPasses = true
        var sheetResult = SheetResult.Cleared
        override fun nowSeconds() = 1_798_624_800L + now.toLong()
        override fun clock() = now
        override fun clearance(url: String): String? = null
        override fun solved(url: String, before: String?) = cleared
        override fun hidden(
            url: String,
            userAgent: String?,
            headers: Map<String, String>,
            seconds: Double,
            solved: () -> Boolean,
        ): Boolean {
            hiddenCalls++
            if (hiddenPasses) cleared = true else now += seconds
            return cleared
        }

        override fun sheet(
            url: String,
            userAgent: String?,
            headers: Map<String, String>,
            solved: () -> Boolean,
        ): SheetResult {
            sheetCalls++
            if (sheetResult == SheetResult.Cleared) cleared = true
            return sheetResult
        }
    }

    private val messages = object : ResilienceMessages {
        override fun blocked(host: String) = "blocked $host"
        override fun rateLimited(seconds: Int) = "slow down $seconds"
        override fun challengeDismissed(host: String) = "check $host"
    }

    private fun response(request: Request, code: Int, headers: Map<String, String> = emptyMap(), body: String = "") =
        Response.Builder()
            .request(request)
            .protocol(Protocol.HTTP_1_1)
            .code(code)
            .message("x")
            .apply { headers.forEach { (k, v) -> header(k, v) } }
            .body(body.toResponseBody())
            .build()

    private fun client(env: Env, answers: (Request, Int) -> Response): Pair<OkHttpClient, () -> Int> {
        var calls = 0
        val coordinator = ChallengeCoordinator(env, messages)
        val client = OkHttpClient.Builder()
            .addInterceptor(SourceResilienceInterceptor(coordinator, env, messages, sleep = { env.now += it / 1000.0 }))
            .addInterceptor(Interceptor { chain -> answers(chain.request(), ++calls) })
            .build()
        return client to { calls }
    }

    private val check = mapOf("cf-mitigated" to "challenge", "server" to "cloudflare")

    @Test
    fun `a check is solved in a hidden WebView and the request goes out again`() {
        val env = Env()
        val (client, calls) = client(env) { request, n ->
            if (n == 1) response(request, 403, check, "just a moment") else response(request, 200)
        }
        client.newCall(Request.Builder().url("https://reader.example.org/list").build()).execute().use {
            assertEquals(200, it.code)
        }
        assertEquals(2, calls())
        assertEquals(1, env.hiddenCalls)
        assertEquals(0, env.sheetCalls)
    }

    @Test
    fun `the sheet shows only when the hidden attempt did not pass`() {
        val env = Env().apply { hiddenPasses = false }
        val (client, _) = client(env) { request, n ->
            if (n == 1) response(request, 403, check) else response(request, 200)
        }
        client.newCall(Request.Builder().url("https://reader.example.org/list").build()).execute().close()
        assertEquals(1, env.sheetCalls)
    }

    @Test
    fun `a dismissed sheet fails fast and the host stays in cooldown`() {
        val env = Env().apply {
            hiddenPasses = false
            sheetResult = SheetResult.Dismissed
        }
        val (client, calls) = client(env) { request, _ -> response(request, 403, check) }
        val request = Request.Builder().url("https://reader.example.org/list").build()
        assertThrows(ChallengeDismissedException::class.java) { client.newCall(request).execute() }
        val before = calls()
        assertThrows(ChallengeDismissedException::class.java) { client.newCall(request).execute() }
        assertEquals(before, calls())
        assertEquals(1, env.sheetCalls)
    }

    @Test
    fun `a check that returns after the clearance fails instead of looping`() {
        val env = Env()
        val (client, calls) = client(env) { request, _ -> response(request, 403, check) }
        val request = Request.Builder().url("https://reader.example.org/list").build()
        assertThrows(ChallengeDismissedException::class.java) { client.newCall(request).execute() }
        assertEquals(2, calls())
    }

    @Test
    fun `a block page says the network is blocked and offers no check`() {
        val env = Env()
        val (client, _) = client(env) { request, _ ->
            response(request, 403, mapOf("content-type" to "text/html"), "Sorry, you have been blocked")
        }
        val error = assertThrows(SourceBlockedException::class.java) {
            client.newCall(Request.Builder().url("https://reader.example.org/").build()).execute()
        }
        assertEquals("blocked reader.example.org", error.message)
        assertEquals(0, env.hiddenCalls)
    }

    @Test
    fun `a 429 pauses the host and browsing fails with the seconds left`() {
        val env = Env()
        val (client, calls) = client(env) { request, _ -> response(request, 429, mapOf("Retry-After" to "40")) }
        val request = Request.Builder().url("https://reader.example.org/list").build()
        val first = assertThrows(SourceRateLimitedException::class.java) { client.newCall(request).execute() }
        assertEquals(40, first.seconds)
        env.now = 10.0
        val second = assertThrows(SourceRateLimitedException::class.java) { client.newCall(request).execute() }
        assertEquals(30, second.seconds)
        assertEquals(1, calls())
    }

    @Test
    fun `a download waits out the pause and retries once`() {
        val env = Env()
        val (client, calls) = client(env) { request, n ->
            if (n == 1) response(request, 429, mapOf("Retry-After" to "5")) else response(request, 200)
        }
        client.newCall(Request.Builder().url("https://reader.example.org/page/1.jpg").build()).execute().use {
            assertEquals(200, it.code)
        }
        assertEquals(2, calls())
        assertTrue(env.now >= 5.0)
    }

    @Test
    fun `a range request never opens a check`() {
        val env = Env()
        val (client, _) = client(env) { request, _ -> response(request, 403, check) }
        val request = Request.Builder().url("https://reader.example.org/video").header("Range", "bytes=0-").build()
        assertThrows(ChallengeDismissedException::class.java) { client.newCall(request).execute() }
        assertEquals(0, env.hiddenCalls)
        assertEquals(0, env.sheetCalls)
    }

    @Test
    fun `a media segment never opens a check`() {
        val env = Env()
        val (client, _) = client(env) { request, _ -> response(request, 403, check) }
        val request = Request.Builder().url("https://reader.example.org/seg/1.ts").build()
        assertThrows(ChallengeDismissedException::class.java) { client.newCall(request).execute() }
        assertEquals(0, env.hiddenCalls)
    }

    @Test
    fun `bodies of other types and statuses are not read`() {
        val env = Env()
        var read = false
        val body = object : okhttp3.ResponseBody() {
            override fun contentType() = null
            override fun contentLength() = -1L
            override fun source(): okio.BufferedSource {
                read = true
                return okio.Buffer().writeUtf8("just a moment")
            }
        }
        val (client, _) = client(env) { request, n ->
            val base = response(request, if (n == 1) 403 else 404, mapOf("content-type" to "application/json"))
            base.newBuilder().body(body).build()
        }
        // Checked before close(): closing a response opens its source, which is not the interceptor reading it.
        val first = client.newCall(Request.Builder().url("https://reader.example.org/api").build()).execute()
        assertEquals(false, read)
        first.close()
        read = false
        val second = client.newCall(Request.Builder().url("https://reader.example.org/api").build()).execute()
        assertEquals(false, read)
        second.close()
    }

    @Test
    fun `only the first 2 KB of a page is read`() {
        val env = Env()
        val late = "x".repeat(3000) + "just a moment"
        val (client, calls) = client(env) { request, _ ->
            response(request, 403, mapOf("content-type" to "text/html"), late)
        }
        client.newCall(Request.Builder().url("https://reader.example.org/page").build()).execute().use {
            assertEquals(403, it.code)
        }
        assertEquals(1, calls())
        assertEquals(0, env.hiddenCalls)
    }

    @Test
    fun `a plugin client gets the check answer untouched`() {
        val env = Env()
        val coordinator = ChallengeCoordinator(env, messages)
        val plugin = SourceResilienceInterceptor(coordinator, env, messages).withoutChecks()
        val client = OkHttpClient.Builder()
            .addInterceptor(plugin)
            .addInterceptor(Interceptor { chain -> response(chain.request(), 403, check, "just a moment") })
            .build()
        client.newCall(Request.Builder().url("https://reader.example.org/").build()).execute().use {
            assertEquals(403, it.code)
        }
        assertEquals(0, env.hiddenCalls)
    }
}
