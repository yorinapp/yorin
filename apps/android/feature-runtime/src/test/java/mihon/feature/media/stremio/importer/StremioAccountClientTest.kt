package mihon.feature.media.stremio.importer

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse
import org.junit.jupiter.api.Test
import java.io.IOException
import java.net.UnknownHostException
import java.util.Base64
import java.util.zip.Deflater

class StremioAccountClientTest {

    private class Fake(val answer: (String, String?) -> MediaHttpResponse) : MediaHttp {
        val calls = mutableListOf<Pair<String, String?>>()

        override suspend fun get(url: String, headers: Map<String, String>): MediaHttpResponse {
            calls += url to null
            return answer(url, null)
        }

        override suspend fun postJson(url: String, body: String, headers: Map<String, String>): MediaHttpResponse {
            calls += url to body
            return answer(url, body)
        }
    }

    private fun ok(body: String) = MediaHttpResponse(200, body)

    private fun client(http: Fake) = StremioAccountClient(http)

    @Test
    fun `creates a link code`() = runTest {
        val http = Fake { _, _ -> ok("""{"result":{"code":"4HO4","link":"https://link.stremio.com/?code=4HO4"}}""") }
        client(http).createLink() shouldBe StremioLinkCode("4HO4", "https://link.stremio.com/?code=4HO4")
        http.calls.single().first shouldBe "https://link.stremio.com/api/v2/create?type=Create"
    }

    @Test
    fun `a link code is not confirmed while read answers error 101`() = runTest {
        val http = Fake { _, _ -> ok("""{"error":{"code":101,"message":"Not found"}}""") }
        client(http).readLink("4HO4") shouldBe null
        http.calls.single().first shouldBe "https://link.stremio.com/api/v2/read?type=Read&code=4HO4"
    }

    @Test
    fun `another read error ends the attempt`() = runTest {
        val http = Fake { _, _ -> ok("""{"error":{"code":102,"message":"Expired"}}""") }
        shouldThrow<StremioAccountException.CodeExpired> { client(http).readLink("4HO4") }
    }

    @Test
    fun `a confirmed code gives the session key`() = runTest {
        val http = Fake { _, _ -> ok("""{"result":{"authKey":"KEY"}}""") }
        client(http).readLink("4HO4") shouldBe "KEY"
    }

    @Test
    fun `reads the account email`() = runTest {
        val http = Fake { _, _ -> ok("""{"result":{"email":"you@example.com"}}""") }
        client(http).email("KEY") shouldBe "you@example.com"
        http.calls.single().first shouldBe "https://api.strem.io/api/getUser"
        Json.parseToJsonElement(http.calls.single().second!!).jsonObject["authKey"]!!.jsonPrimitive.content shouldBe
            "KEY"
    }

    private val item = """{"_id":"tt0000001","type":"movie","name":"One","_mtime":"2026-01-02T00:00:00.000Z",
        "removed":false,"temp":false,"state":{}}"""

    @Test
    fun `the first read gets every library item`() = runTest {
        val http = Fake { _, _ -> ok("""{"result":[$item]}""") }
        val items = client(http).libraryItems("KEY", since = null)
        items.size shouldBe 1
        items[0].name shouldBe "One"
        items[0].mtime shouldBe 1767312000000
        items[0].item shouldBe StremioImportRules.classify(Json.parseToJsonElement(item))
        val body = Json.parseToJsonElement(http.calls.single().second!!).jsonObject
        body["all"]!!.jsonPrimitive.content shouldBe "true"
        body["collection"]!!.jsonPrimitive.content shouldBe "libraryItem"
    }

    @Test
    fun `a later read gets only what changed`() = runTest {
        val http = Fake { url, _ ->
            if (url.endsWith("datastoreMeta")) {
                ok("""{"result":[["tt0000001","2026-01-01T00:00:00.000Z"],["tt0000002","2026-02-01T00:00:00.000Z"]]}""")
            } else {
                ok("""{"result":[$item]}""")
            }
        }
        val since = 1767312000000 // 2026-01-02
        client(http).libraryItems("KEY", since = since).size shouldBe 1
        val get = Json.parseToJsonElement(http.calls.last().second!!).jsonObject
        get["ids"]!!.jsonArray.map { it.jsonPrimitive.content } shouldBe listOf("tt0000002")
        get["all"]!!.jsonPrimitive.content shouldBe "false"
    }

    @Test
    fun `changed ids are fetched in chunks`() = runTest {
        val ids = (1..450).joinToString(",") { """["tt$it",9999999999999]""" }
        val http = Fake { url, _ ->
            if (url.endsWith("datastoreMeta")) ok("""{"result":[$ids]}""") else ok("""{"result":[]}""")
        }
        client(http).libraryItems("KEY", since = 1)
        http.calls.count { it.first.endsWith("datastoreGet") } shouldBe 3
    }

    @Test
    fun `reads the add-on collection`() = runTest {
        val http = Fake { _, _ -> ok("""{"result":{"addons":[{"transportUrl":"https://a.example/manifest.json"}]}}""") }
        val collection = client(http).addonCollection("KEY")
        (collection["addons"] as JsonArray).size shouldBe 1
        Json.parseToJsonElement(http.calls.single().second!!).jsonObject["update"]!!.jsonPrimitive.content shouldBe
            "true"
    }

    @Test
    fun `a session error asks to sign in again`() = runTest {
        shouldThrow<StremioAccountException.SessionEnded> {
            client(Fake { _, _ -> ok("""{"error":{"code":1,"message":"Session does not exist"}}""") }).email("KEY")
        }
        shouldThrow<StremioAccountException.SessionEnded> {
            client(Fake { _, _ -> MediaHttpResponse(401, "") }).email("KEY")
        }
    }

    @Test
    fun `other api errors keep their message`() = runTest {
        val e = shouldThrow<StremioAccountException.Api> {
            client(Fake { _, _ -> ok("""{"error":{"code":5,"message":"Too many"}}""") }).email("KEY")
        }
        e.message shouldContain "Too many"
    }

    @Test
    fun `network failures are offline or unreachable`() = runTest {
        shouldThrow<StremioAccountException.Offline> {
            client(Fake { _, _ -> throw UnknownHostException() }).email("KEY")
        }
        shouldThrow<StremioAccountException.Unreachable> {
            client(Fake { _, _ -> throw IOException("reset") }).email("KEY")
        }
        shouldThrow<StremioAccountException.Unreachable> {
            client(Fake { _, _ -> ok("not json") }).email("KEY")
        }
    }

    @Test
    fun `logout never throws`() = runTest {
        client(Fake { _, _ -> throw IOException() }).logout("KEY")
    }

    private class Link(private val answers: List<() -> String?>) : StremioAccountApi {
        var reads = 0

        override suspend fun createLink() = error("unused")
        override suspend fun readLink(code: String): String? = answers[minOf(reads++, answers.lastIndex)]()
        override suspend fun email(authKey: String) = error("unused")
        override suspend fun libraryItems(authKey: String, since: Long?) = error("unused")
        override suspend fun addonCollection(authKey: String): JsonObject = error("unused")
        override suspend fun logout(authKey: String) = Unit
    }

    @Test
    fun `polling keeps asking every two seconds until the key comes`() = runTest {
        val sleeps = mutableListOf<Long>()
        val api = Link(listOf({ null }, { throw StremioAccountException.Unreachable() }, { "KEY" }))
        StremioLinking.waitForKey(api, "4HO4", sleep = { sleeps += it }) shouldBe "KEY"
        sleeps shouldBe listOf(2_000L, 2_000L)
    }

    @Test
    fun `polling gives up after ten minutes`() = runTest {
        val api = Link(listOf({ null }))
        shouldThrow<StremioAccountException.CodeExpired> {
            StremioLinking.waitForKey(api, "4HO4", sleep = {})
        }
        api.reads shouldBe 300
    }

    @Test
    fun `polling stops when the code is refused`() = runTest {
        val api = Link(listOf({ null }, { throw StremioAccountException.CodeExpired() }))
        shouldThrow<StremioAccountException.CodeExpired> { StremioLinking.waitForKey(api, "4HO4", sleep = {}) }
        api.reads shouldBe 2
    }

    @Test
    fun `counts the watched episodes of a bitfield`() {
        fun zlib(bytes: ByteArray): String {
            val deflater = Deflater()
            deflater.setInput(bytes)
            deflater.finish()
            val out = ByteArray(64)
            val n = deflater.deflate(out)
            return Base64.getEncoder().encodeToString(out.copyOf(n))
        }
        val field = "tt0000001:3:" + zlib(byteArrayOf(0b0000_0111, 0b0000_0001))
        StremioImportRules.watchedCount(field) shouldBe 4
        StremioImportRules.watchedCount("broken") shouldBe null
        StremioImportRules.watchedCount("a:1:!!!") shouldBe null
    }
}
