package yorin.core.translation

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNotNull
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File
import java.net.InetSocketAddress
import java.util.concurrent.CopyOnWriteArrayList

/** The engine against a local mock server: request shapes, parsing, retry, partial results and the cache. */
class TranslationEngineTest {
    private class Seen(val path: String, val headers: Map<String, String>, val body: String)

    private val seen = CopyOnWriteArrayList<Seen>()
    private var handler: (Seen) -> Pair<Int, String> = { 200 to "{}" }
    private val server = HttpServer.create(InetSocketAddress("127.0.0.1", 0), 0).apply {
        createContext("/") { ex: HttpExchange ->
            val s = Seen(
                ex.requestURI.toString(),
                ex.requestHeaders.entries.associate { it.key.lowercase() to it.value.first() },
                ex.requestBody.readBytes().decodeToString(),
            )
            seen += s
            val (code, body) = handler(s)
            val bytes = body.toByteArray()
            ex.sendResponseHeaders(code, if (bytes.isEmpty()) -1 else bytes.size.toLong())
            ex.responseBody.use { it.write(bytes) }
        }
        start()
    }
    private val base get() = "http://127.0.0.1:${server.address.port}"

    /** Every request goes to the mock, whatever host the provider preset names. */
    private val local get() = OkHttpClient.Builder().addInterceptor { chain ->
        val url = chain.request().url.newBuilder().scheme("http").host("127.0.0.1").port(server.address.port)
        chain.proceed(chain.request().newBuilder().url(url.build()).build())
    }.build()
    private val engine get() = TranslationEngine(local, googleUrlTemplate = "$base/g?sl={sl}&tl={tl}")

    @AfterEach
    fun stop() = server.stop(0)

    private fun googleReply(vararg texts: String): String {
        val chunks = texts.joinToString(",") { "[\"${it.replace("\n", "\\n")}\",\"x\",null,null,1]" }
        return "[[$chunks],null,\"ja\"]"
    }

    private fun quote(s: String) = Json.encodeToString(JsonPrimitive.serializer(), JsonPrimitive(s))

    /** What a model would send back: every entry of the user message with "T:" in front. */
    private fun llmAnswer(user: String): String {
        val t = Json.parseToJsonElement(user).jsonObject["t"]!!.jsonArray
        val items = t.joinToString(",") {
            val o = it.jsonObject
            "{\"id\":${o["id"]},\"text\":${quote("T:" + o["text"]!!.jsonPrimitive.content)}}"
        }
        return "{\"t\":[$items]}"
    }

    private fun cfg(mode: String, provider: String = "openai", key: String = "KEY-1234") = TranslationConfig(
        mode,
        "auto",
        "en",
        provider,
        "",
        "",
        key,
    )

    @Test
    fun googleSplitsTheSeparatedReplyAndKeepsOrder() = runBlocking {
        handler = { 200 to googleReply("one\n|||\ntwo") }
        val r = engine.translate(listOf("a", "b"), cfg("online"), TranslationContentKind.SUBTITLES)
        assertTrue(r.complete)
        assertEquals(listOf("one", "two"), r.texts)
        assertTrue(seen[0].path.startsWith("/g?sl=auto&tl=en"))
        assertEquals("q=a%0A%7C%7C%7C%0Ab", seen[0].body)
    }

    @Test
    fun serbianLatinAsksGoogleForSerbianAndWritesLatin() = runBlocking {
        handler = { 200 to googleReply("Здраво, Љубо!") }
        val config = cfg("online").copy(target = "sr-Latn")
        val r = engine.translate(listOf("Hello, Ljubo!"), config, TranslationContentKind.BOOK)
        assertEquals(listOf("Zdravo, Ljubo!"), r.texts)
        assertEquals("/g?sl=auto&tl=sr", seen[0].path)
    }

    @Test
    fun blankSegmentsAreNotSentAndStayAsTheyAre() = runBlocking {
        handler = { 200 to googleReply("one") }
        val r = engine.translate(listOf("a", "  ", ""), cfg("online"), TranslationContentKind.BOOK)
        assertEquals(listOf("one", "  ", ""), r.texts)
        assertEquals(1, seen.size)
    }

    @Test
    fun separatorMismatchRetriesOneSegmentPerRequest() = runBlocking {
        handler = { s -> if (s.body.contains("%7C%7C%7C")) 200 to googleReply("merged") else 200 to googleReply("ok") }
        val r = engine.translate(listOf("a", "b"), cfg("online"), TranslationContentKind.SUBTITLES)
        assertEquals(listOf("ok", "ok"), r.texts)
        assertEquals(3, seen.size)
    }

    @Test
    fun openAiShapeAndReply() = runBlocking {
        handler = { s ->
            val user = Json.parseToJsonElement(s.body).jsonObject["messages"]!!.jsonArray[1].jsonObject["content"]!!
                .jsonPrimitive.content
            200 to "{\"choices\":[{\"message\":{\"content\":${quote(llmAnswer(user))}}}]}"
        }
        val r = engine.translate(listOf("hola", "adios"), cfg("key"), TranslationContentKind.SUBTITLES)
        assertEquals(listOf("T:hola", "T:adios"), r.texts, r.failure?.message)
        assertEquals("Bearer KEY-1234", seen[0].headers["authorization"])
        assertEquals("/v1/chat/completions", seen[0].path)
        val body = Json.parseToJsonElement(seen[0].body).jsonObject
        assertEquals("gpt-4.1-mini", body["model"]!!.jsonPrimitive.content)
        assertEquals("json_object", body["response_format"]!!.jsonObject["type"]!!.jsonPrimitive.content)
    }

    @Test
    fun anthropicAndGeminiShapes() = runBlocking {
        handler = { s ->
            val b = Json.parseToJsonElement(s.body).jsonObject
            val anthropic = s.path.endsWith("/messages")
            val user = if (anthropic) {
                b["messages"]!!.jsonArray[0].jsonObject["content"]!!.jsonPrimitive.content
            } else {
                b["contents"]!!.jsonArray[0].jsonObject["parts"]!!.jsonArray[0].jsonObject["text"]!!.jsonPrimitive
                    .content
            }
            val reply = quote(llmAnswer(user))
            200 to if (anthropic) {
                "{\"content\":[{\"type\":\"text\",\"text\":$reply}]}"
            } else {
                "{\"candidates\":[{\"content\":{\"parts\":[{\"text\":$reply}]}}]}"
            }
        }
        val a = engine.translate(listOf("x"), cfg("key", "anthropic"), TranslationContentKind.BOOK)
        assertEquals(listOf("T:x"), a.texts)
        assertEquals("KEY-1234", seen[0].headers["x-api-key"])
        assertEquals("2023-06-01", seen[0].headers["anthropic-version"])
        seen.clear()
        val g = engine.translate(listOf("y"), cfg("key", "gemini"), TranslationContentKind.BOOK)
        assertEquals(listOf("T:y"), g.texts)
        assertEquals("KEY-1234", seen[0].headers["x-goog-api-key"])
        assertTrue(seen[0].path.endsWith(":generateContent"))
    }

    @Test
    fun deeplSendsTheKeyHeaderAndTexts() = runBlocking {
        handler = { 200 to "{\"translations\":[{\"text\":\"A\"},{\"text\":\"B\"}]}" }
        val r = engine.translate(
            listOf("a", "b"),
            cfg("key", "deepl"),
            TranslationContentKind.SUBTITLES,
        )
        assertEquals(listOf("A", "B"), r.texts)
        assertEquals("DeepL-Auth-Key KEY-1234", seen[0].headers["authorization"])
        assertEquals("/v2/translate", seen[0].path)
    }

    @Test
    fun aFailedBatchIsRetriedOnceThenTheRestStaysOriginal() = runBlocking {
        handler = { 500 to "{\"error\":{\"message\":\"boom\"}}" }
        val r = engine.translate(listOf("a", "b"), cfg("online"), TranslationContentKind.SUBTITLES)
        assertEquals(2, seen.size)
        assertNotNull(r.failure)
        assertEquals(TranslationFailure.Kind.NETWORK, r.failure!!.kind)
        assertTrue(r.failure!!.message!!.contains("boom"))
        assertEquals(listOf<String?>(null, null), r.texts)
        assertTrue(!r.complete)
    }

    @Test
    fun partialResultKeepsTheTranslatedPrefix() = runBlocking {
        val first = "x".repeat(4400)
        val second = "zzz" + "y".repeat(4400)
        handler = { s -> if (s.body.contains("zzz")) 429 to "" else 200 to googleReply("done") }
        val r = engine.translate(listOf(first, second), cfg("online"), TranslationContentKind.SUBTITLES)
        assertEquals(1, r.prefix)
        assertEquals("done", r.texts[0])
        assertNull(r.texts[1])
        assertEquals(TranslationFailure.Kind.RATE_LIMITED, r.failure!!.kind)
    }

    @Test
    fun missingKeyFailsBeforeAnyRequest() = runBlocking {
        val r = engine.translate(listOf("a"), cfg("key", key = ""), TranslationContentKind.SUBTITLES)
        assertEquals(TranslationFailure.Kind.AUTH, r.failure!!.kind)
        assertEquals(0, seen.size)
    }

    @Test
    fun secondRunComesFromTheCache(@TempDir dir: File) = runBlocking {
        handler = { 200 to googleReply("one") }
        val cache = TranslationDiskCache(dir)
        val e = TranslationEngine(OkHttpClient(), cache, null, "$base/g?sl={sl}&tl={tl}")
        e.translate(listOf("a"), cfg("online"), TranslationContentKind.SUBTITLES)
        val r = e.translate(listOf("a"), cfg("online"), TranslationContentKind.SUBTITLES)
        assertEquals(listOf("one"), r.texts)
        assertEquals(1, seen.size)
        assertTrue(cache.sizeBytes() > 0)
        cache.clear()
        assertEquals(0, cache.sizeBytes())
    }

    @Test
    fun deviceModeUsesTheDeviceTranslator() = runBlocking {
        val d = object : DeviceTranslator {
            override val engineId = "mlkit"
            override suspend fun translate(texts: List<String>, source: String, target: String) = texts.map { "D$it" }
        }
        val r = TranslationEngine(OkHttpClient(), device = d).translate(
            listOf("a", "b"),
            cfg("device"),
            TranslationContentKind.SUBTITLES,
        )
        assertEquals(listOf("Da", "Db"), r.texts)
    }
}
