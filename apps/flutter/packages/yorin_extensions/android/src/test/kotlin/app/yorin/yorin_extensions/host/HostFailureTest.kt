package app.yorin.yorin_extensions.host

import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test

class HostFailureTest {

    private fun response(code: Int, body: String) = Response.Builder()
        .request(Request.Builder().url("https://example.org/list").build())
        .protocol(Protocol.HTTP_1_1)
        .code(code)
        .message("x")
        .header("Server", "cloudflare")
        .header("cf-mitigated", "challenge")
        .header("Retry-After", "12")
        .header("Content-Type", "text/html")
        .header("Set-Cookie", "secret=1")
        .body(body.toResponseBody("text/html".toMediaType()))
        .build()

    @Test
    fun `a failure keeps the status, the four headers, the host and at most 2 KB of body`() {
        val failure = HostFailure.of(response(403, "x".repeat(10_000)))
        failure.status shouldBe 403
        failure.host shouldBe "example.org"
        failure.headers shouldBe mapOf(
            "server" to "cloudflare",
            "cf-mitigated" to "challenge",
            "retry-after" to "12",
            "content-type" to "text/html",
        )
        failure.body.length shouldBe 2048
    }

    @Test
    fun `an http error answer carries the details of the recorded failure`() {
        HostFailures.clear()
        HostFailures.record(HostFailure.of(response(503, "just a moment")))
        val json = HostJson.error("http", "HTTP 503", HostFailures.latest(503)?.toJson())
        json shouldContain "\"details\""
        val details = kotlinx.serialization.json.Json.parseToJsonElement(json).jsonObject["error"]!!.jsonObject["details"]!!.jsonObject
        details["status"]!!.jsonPrimitive.content shouldBe "503"
        details["body"]!!.jsonPrimitive.content shouldBe "just a moment"
        HostFailures.latest(404) shouldBe null
    }

    @Test
    fun `the interceptor records failed answers only`() {
        HostFailures.clear()
        val interceptor = HostFailureInterceptor()
        fun run(code: Int) = interceptor.intercept(object : okhttp3.Interceptor.Chain {
            val req = Request.Builder().url("https://example.org/a").build()
            override fun request() = req
            override fun proceed(request: Request) = response(code, "body")
            override fun connection() = null
            override fun call() = throw UnsupportedOperationException()
            override fun connectTimeoutMillis() = 0
            override fun withConnectTimeout(timeout: Int, unit: java.util.concurrent.TimeUnit) = this
            override fun readTimeoutMillis() = 0
            override fun withReadTimeout(timeout: Int, unit: java.util.concurrent.TimeUnit) = this
            override fun writeTimeoutMillis() = 0
            override fun withWriteTimeout(timeout: Int, unit: java.util.concurrent.TimeUnit) = this
        })
        run(200)
        HostFailures.latest(200) shouldBe null
        run(429)
        HostFailures.latest(429)!!.status shouldBe 429
    }
}
