package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.Cookie
import okhttp3.CookieJar
import okhttp3.HttpUrl
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Request
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.MethodSource
import java.io.File

class NovelBookFileTest {

    @TempDir
    lateinit var temp: File

    private val bookfiles = File(NovelTestSupport.exampleDir, "../../bookfiles").canonicalFile

    // The signature fixtures (contracts/fixtures/novels/bookfiles/signature-cases.json)

    data class Case(val file: String, val hint: String?, val expected: String) {
        override fun toString() = "$file as $hint"
    }

    @ParameterizedTest
    @MethodSource("cases")
    fun `signature cases`(case: Case) {
        val detected = when (val result = NovelBookDetector.detect(File(bookfiles, case.file))) {
            is NovelBookDetector.Result.Format -> result.format
            NovelBookDetector.Result.Html -> "reject:html"
            NovelBookDetector.Result.Archive -> "reject:archive"
            NovelBookDetector.Result.Unknown -> "reject:unknown"
        }
        detected shouldBe case.expected
    }

    // The download cases (contracts/fixtures/novels/bookfiles/download-cases.json) on a fake server

    @ParameterizedTest
    @MethodSource("downloadCases")
    fun `download cases`(case: DownloadCase) {
        val responses = case.json.getValue("responses").jsonArray.map { it.jsonObject }
        val d = downloader(
            client {
                val hit = responses.firstOrNull { r -> r.getValue("url").jsonPrimitive.content == it.url.toString() }
                    ?: error("unexpected request ${it.url}")
                val headers = (hit["headers"] as? kotlinx.serialization.json.JsonObject).orEmpty()
                    .map { (k, v) -> k to v.jsonPrimitive.content }
                val bytes = hit["bodyFile"]?.let { f -> File(bookfiles, f.jsonPrimitive.content).readBytes() }
                    ?: hit["body"]?.jsonPrimitive?.content?.toByteArray() ?: ByteArray(0)
                val declared = headers.firstOrNull { (k, _) -> k == "content-length" }?.second?.toLong()
                val response =
                    reply(it, hit.getValue("status").jsonPrimitive.content.toInt(), bytes, *headers.toTypedArray())
                if (declared == null) {
                    response
                } else {
                    response.newBuilder().body(
                        object : okhttp3.ResponseBody() {
                            override fun contentType() = null
                            override fun contentLength() = declared
                            override fun source() = okio.Buffer().write(bytes)
                        },
                    ).build()
                }
            },
        )
        val entryHeaders = (case.json["headers"] as? kotlinx.serialization.json.JsonObject).orEmpty()
            .mapValues { it.value.jsonPrimitive.content }
        val outcome = try {
            val book = runBlocking {
                d.download(entry(case.json.getValue("start").jsonPrimitive.content, headers = entryHeaders), "")
            }
            book.file.delete()
            book.format to null
        } catch (e: NovelBookFileException) {
            when (e.reason) {
                NovelBookFileException.Reason.WebPage -> "reject:html" to (e.host to e.status)
                NovelBookFileException.Reason.Archive -> "reject:archive" to null
                NovelBookFileException.Reason.Unknown -> "reject:unknown" to null
                NovelBookFileException.Reason.TooLarge -> "reject:too-large" to null
            }
        } catch (_: NovelRuntimeException.Challenge) {
            "reject:challenge" to null
        } catch (_: NovelRuntimeException.Http) {
            "reject:http" to null
        } catch (_: mihon.feature.media.runtime.MediaBlockedAddressException) {
            "reject:private-address" to null
        } catch (e: java.io.IOException) {
            (if (e.message!!.contains("too many")) "reject:too-many-redirects" else "reject:bad-scheme") to null
        }

        outcome.first shouldBe case.json.getValue("expected").jsonPrimitive.content
        case.json["final"]?.takeIf { outcome.second != null }?.jsonObject?.let { final ->
            outcome.second shouldBe
                (final.getValue("host").jsonPrimitive.content to final.getValue("status").jsonPrimitive.content.toInt())
        }
        val expectedRequests = case.json.getValue("requests").jsonArray.map { it.jsonObject }
        seen.map { it.url.toString() } shouldBe expectedRequests.map { it.getValue("url").jsonPrimitive.content }
        expectedRequests.zip(seen).forEach { (expected, actual) ->
            (expected["headers"] as? kotlinx.serialization.json.JsonObject).orEmpty().forEach { (name, value) ->
                actual.header(name) shouldBe (value as? JsonPrimitive)?.takeIf { it.isString }?.content
            }
        }
        leftovers() shouldBe emptyList()
    }

    data class DownloadCase(val json: kotlinx.serialization.json.JsonObject) {
        override fun toString() = json.getValue("name").jsonPrimitive.content
    }

    // The download, on a fixture transport

    private val seen = mutableListOf<Request>()

    private fun epubBytes() = File(bookfiles, "valid.epub").readBytes()

    private fun client(
        cookies: List<Cookie> = emptyList(),
        answer: (Request) -> Response,
    ): OkHttpClient = OkHttpClient.Builder()
        .cookieJar(
            object : CookieJar {
                override fun saveFromResponse(url: HttpUrl, cookies: List<Cookie>) = Unit
                override fun loadForRequest(url: HttpUrl) = cookies.filter { it.matches(url) }
            },
        )
        .addInterceptor(Interceptor { chain -> chain.request().also { seen += it }.let(answer) })
        .build()

    private fun reply(
        request: Request,
        code: Int = 200,
        body: ByteArray = epubBytes(),
        vararg headers: Pair<String, String>,
    ) =
        Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(code).message("m")
            .apply { headers.forEach { (k, v) -> header(k, v) } }
            .body(body.toResponseBody("application/octet-stream".toMediaType())).build()

    private fun downloader(client: OkHttpClient, max: Long = NovelBookFileDownloader.MAX_BYTES) =
        NovelBookFileDownloader(client, temp, max)

    private fun entry(
        url: String = "https://files.example.org/a.epub",
        format: String? = "epub",
        headers: Map<String, String> = emptyMap(),
        size: Long? = null,
    ) =
        NovelBookFile(url, format, headers = headers, size = size)

    private fun leftovers() = temp.listFiles().orEmpty().toList()

    @Test
    fun `downloads with headers, referer, and reports progress`() = runBlocking<Unit> {
        val progress = mutableListOf<Long>()
        val file = downloader(client { reply(it) })
            .download(entry(headers = mapOf("x-token" to "t")), "https://novels.example") { bytes, _ ->
                progress +=
                    bytes
            }

        file.file.readBytes().contentEquals(epubBytes()) shouldBe true
        seen.single().header("x-token") shouldBe "t"
        seen.single().header("Referer") shouldBe "https://novels.example"
        progress.last() shouldBe epubBytes().size.toLong()
    }

    @Test
    fun `an entry's own referer wins`() = runBlocking<Unit> {
        downloader(client { reply(it) })
            .download(entry(headers = mapOf("referer" to "https://other.example/")), "https://novels.example")
        seen.single().header("Referer") shouldBe "https://other.example/"
    }

    @Test
    fun `site cookies go only to the site and its subdomains`() = runBlocking<Unit> {
        val site = "https://novels.example"
        val jar = listOf(
            Cookie.Builder().name("cf").value("1").domain("novels.example").build(),
            Cookie.Builder().name("other").value("2").domain("files.example.org").build(),
        )
        val d = downloader(client(jar) { reply(it) })
        d.download(entry("https://novels.example/f.epub"), site)
        d.download(entry("https://cdn.novels.example/f.epub"), site)
        d.download(entry("https://files.example.org/f.epub"), site)
        d.download(entry("https://evilnovels.example/f.epub"), site)

        seen.map { it.header("Cookie") } shouldBe listOf("cf=1", "cf=1", null, null)
    }

    @Test
    fun `authorization is dropped on a cross-origin redirect`() = runBlocking<Unit> {
        val d = downloader(
            client {
                if (it.url.host == "files.example.org") {
                    reply(it, 302, ByteArray(0), "Location" to "https://cdn.example.net/a.epub")
                } else {
                    reply(it)
                }
            },
        )
        d.download(entry(headers = mapOf("authorization" to "Bearer x")), "https://novels.example")

        seen.map { it.header("Authorization") } shouldBe listOf("Bearer x", null)
    }

    @Test
    fun `more than 5 redirects fail and leave nothing`() {
        val d = downloader(client { reply(it, 302, ByteArray(0), "Location" to it.url.toString() + "x") })

        shouldThrow<java.io.IOException> { runBlocking { d.download(entry(), "https://novels.example") } }
        seen.size shouldBe 6
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `a redirect to a local address is refused`() {
        val d = downloader(client { reply(it, 302, ByteArray(0), "Location" to "http://192.168.1.2/a.epub") })

        shouldThrow<mihon.feature.media.runtime.MediaBlockedAddressException> {
            runBlocking { d.download(entry(), "https://novels.example") }
        }
        seen.size shouldBe 1
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `a local entry url is refused before any request`() {
        shouldThrow<mihon.feature.media.runtime.MediaBlockedAddressException> {
            runBlocking { downloader(client { reply(it) }).download(entry("http://127.0.0.1/a.epub"), "") }
        }
        seen.size shouldBe 0
    }

    private class FakeBrowser(private val grants: MutableList<String>) : NovelBrowserTransport {
        override suspend fun fetch(request: NovelHttpRequest, parkUrl: String?) = error("unused")
        override suspend fun passesByItself(url: String) = false
        override val userAgent = "browser-ua"
        override suspend fun grant(url: String, parkUrl: String?): NovelBrowserGrant {
            grants += url
            return NovelBrowserGrant(url, "browser-ua", "session=1")
        }
    }

    @Test
    fun `a refused download is retried once through the browser view without entering browser mode`() =
        runBlocking<Unit> {
            val grants = mutableListOf<String>()
            val hosts = MemoryBrowserHosts()
            val policy = NovelBrowserPolicy(hosts)
            val d = NovelBookFileDownloader(
                client { if (it.header("Cookie") == null) reply(it, 403, "no".toByteArray()) else reply(it) },
                temp,
                browser = NovelBrowser(policy, FakeBrowser(grants)),
            )

            val file = d.download(entry(), "https://novels.example")

            file.file.readBytes().contentEquals(epubBytes()) shouldBe true
            grants shouldBe listOf("https://files.example.org/a.epub")
            seen.map { it.header("User-Agent") } shouldBe listOf(null, "browser-ua")
            seen.last().header("Cookie") shouldBe "session=1"
            hosts.contains("files.example.org") shouldBe false
        }

    @Test
    fun `a refused download without a browser, or a 404, is not retried`() = runBlocking<Unit> {
        shouldThrow<NovelRuntimeException.Http> {
            downloader(client { reply(it, 403, "no".toByteArray()) }).download(entry(), "")
        }
        seen.size shouldBe 1

        val grants = mutableListOf<String>()
        val withBrowser = NovelBookFileDownloader(
            client { reply(it, 404, "no".toByteArray()) },
            temp,
            browser = NovelBrowser(NovelBrowserPolicy(MemoryBrowserHosts()), FakeBrowser(grants)),
        )
        shouldThrow<NovelRuntimeException.Http> { withBrowser.download(entry(), "") }
        grants shouldBe emptyList()
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `a failed browser retry reports its error`() {
        val d = NovelBookFileDownloader(
            client {
                if (it.header("Cookie") ==
                    null
                ) {
                    reply(it, 403, "no".toByteArray())
                } else {
                    reply(it, 429, "no".toByteArray())
                }
            },
            temp,
            browser = NovelBrowser(NovelBrowserPolicy(MemoryBrowserHosts()), FakeBrowser(mutableListOf())),
        )
        shouldThrow<NovelRuntimeException.Http> { runBlocking { d.download(entry(), "") } }.message shouldBe "HTTP 429"
        seen.size shouldBe 2
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `the size cap stops a body and a declared length`() {
        val big = ByteArray(2000)
        shouldThrow<NovelBookFileException> {
            runBlocking { downloader(client { reply(it, body = big) }, max = 1000).download(entry(), "") }
        }.reason shouldBe NovelBookFileException.Reason.TooLarge
        leftovers() shouldBe emptyList()

        shouldThrow<NovelBookFileException> {
            runBlocking { downloader(client { reply(it) }, max = 1000).download(entry(size = 5000), "") }
        }
        seen.size shouldBe 1
    }

    @Test
    fun `an html page saved as epub is rejected and deleted`() {
        val page = File(bookfiles, "fake.epub").readBytes()

        shouldThrow<NovelBookFileException> {
            runBlocking { downloader(client { reply(it, body = page) }).download(entry(), "") }
        }.reason shouldBe NovelBookFileException.Reason.WebPage
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `http errors and browser checks map to the plugin error kinds`() {
        shouldThrow<NovelRuntimeException.Http> {
            runBlocking { downloader(client { reply(it, 404, ByteArray(0)) }).download(entry(), "") }
        }
        shouldThrow<NovelRuntimeException.Challenge> {
            runBlocking {
                downloader(client { reply(it, 403, "<title>Just a moment...</title>".toByteArray()) })
                    .download(entry(), "")
            }
        }
        val block = File(NovelTestSupport.exampleDir, "responses/block-1020.html").readBytes()
        shouldThrow<NovelRuntimeException.Blocked> {
            runBlocking { downloader(client { reply(it, 403, block) }).download(entry(), "") }
        }.url shouldBe "https://files.example.org/a.epub"
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `a cancelled download leaves no file`() {
        val big = ByteArray(300_000)
        runBlocking {
            val job = launch(Dispatchers.Default) {
                downloader(client { reply(it, body = big) }).download(entry(), "") { _, _ ->
                    throw CancellationException("user cancelled")
                }
            }
            job.join()
            job.isCancelled shouldBe true
        }
        leftovers() shouldBe emptyList()
    }

    @Test
    fun `stale temporary files are removed`() {
        File(temp, "plugin-1.part").writeText("x")
        File(temp, "keep.epub").writeText("x")

        downloader(client { reply(it) }).deleteStale()

        leftovers().map { it.name } shouldBe listOf("keep.epub")
    }

    @Test
    fun `identity is the novel path and the file url`() {
        mihon.feature.novels.NovelBookFiles.identity("novel/short-tale", "https://files.example.org/a.epub") shouldBe
            "novel/short-tale#file:https://files.example.org/a.epub"
    }

    companion object {
        @JvmStatic
        fun downloadCases(): List<DownloadCase> {
            val root = File(NovelTestSupport.exampleDir, "../../bookfiles/download-cases.json").canonicalFile
            return novelJson.parseToJsonElement(root.readText()).jsonObject.getValue("cases").jsonArray
                .map { DownloadCase(it.jsonObject) }
        }

        @JvmStatic
        fun cases(): List<Case> {
            val root = File(NovelTestSupport.exampleDir, "../../bookfiles/signature-cases.json").canonicalFile
            return novelJson.parseToJsonElement(root.readText()).jsonObject.getValue("cases").jsonArray.map {
                val o = it.jsonObject
                Case(
                    o.getValue("file").jsonPrimitive.content,
                    o["hint"]?.takeIf { it is JsonPrimitive && it.isString }?.jsonPrimitive?.content,
                    o.getValue("expected").jsonPrimitive.content,
                )
            }
        }
    }
}
