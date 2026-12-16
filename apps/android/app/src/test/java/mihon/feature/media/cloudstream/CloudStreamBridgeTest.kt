package mihon.feature.media.cloudstream

import com.sun.net.httpserver.HttpExchange
import com.sun.net.httpserver.HttpServer
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import java.net.InetSocketAddress

/** The bridge client against a fake companion: an HTTP server on loopback that checks the token in every path. */
class CloudStreamBridgeTest {

    private val servers = mutableListOf<HttpServer>()
    private val requests = mutableListOf<String>()

    @AfterEach
    fun stop() = servers.forEach { it.stop(0) }

    private fun fake(token: String, port: Int = 0, routes: (String, String, String) -> Pair<Int, String>): HttpServer {
        val server = HttpServer.create(InetSocketAddress("127.0.0.1", port), 0)
        server.createContext("/") { ex: HttpExchange ->
            val path = ex.requestURI.rawPath.removePrefix("/") + (ex.requestURI.rawQuery?.let { "?$it" } ?: "")
            val body = ex.requestBody.readBytes().decodeToString()
            requests += "${ex.requestMethod} $path $body".trim()
            val (status, text) = if (path.startsWith("$token/")) {
                routes(ex.requestMethod, path.removePrefix("$token/"), body)
            } else {
                404 to ""
            }
            val bytes = text.toByteArray()
            ex.sendResponseHeaders(status, if (bytes.isEmpty()) -1 else bytes.size.toLong())
            if (bytes.isNotEmpty()) ex.responseBody.use { it.write(bytes) }
            ex.close()
        }
        server.start()
        servers += server
        return server
    }

    private fun shake(server: HttpServer, token: String) =
        Handshake(server.address.port, token, CloudStreamContract.API_VERSION, "1.0.0")

    private fun bridge(source: HandshakeSource, onHandshake: suspend (Handshake) -> Unit = {}) =
        CloudStreamBridge(OkHttpClient(), source, onHandshake)

    @Test
    fun `status, repos and add-ons are read from the token path`() = runBlocking<Unit> {
        val server = fake("tok") { method, path, _ ->
            when ("$method $path") {
                "GET status" -> 200 to """{"apiVersion":1,"versionName":"1.0.0"}"""
                "GET repos" ->
                    200 to """[{"url":"https://r.example.test/repo.json","name":"Example Streams",
                    "extensions":[{"internalName":"A","name":"Alpha","version":9,"installedVersion":8,
                    "tvTypes":["Movie"],"hasSettings":true},{"internalName":"B","version":1,"installedVersion":null}]}]"""
                "GET addons" ->
                    200 to
                        """[{"internalName":"A","name":"Alpha","manifestUrl":"http://127.0.0.1:1/tok/x/A/manifest.json"}]"""
                else -> 500 to ""
            }
        }
        val client = bridge({ shake(server, "tok") })
        client.status().versionName shouldBe "1.0.0"
        val repo = client.repos().single()
        repo.installedCount shouldBe 1
        repo.updates.map { it.internalName } shouldBe listOf("A")
        repo.extensions[0].hasSettings shouldBe true
        repo.extensions[1].installed shouldBe false
        client.addons().single().internalName shouldBe "A"
    }

    @Test
    fun `a handshake listener that calls the bridge does not deadlock`() = runBlocking<Unit> {
        val server = fake("tok") { _, _, _ -> 200 to "[]" }
        lateinit var client: CloudStreamBridge
        var heard = 0
        client = bridge({ shake(server, "tok") }) { heard = client.addons().size + 1 }
        withTimeout(5_000) { client.connect() }
        heard shouldBe 1
    }

    @Test
    fun `actions send their bodies and paths`() = runBlocking<Unit> {
        val server = fake("tok") { method, path, _ ->
            when {
                method == "POST" && path == "repos" ->
                    200 to
                        """{"url":"https://r.example.test/repo.json","name":"R"}"""
                method == "POST" && path.startsWith("extensions/") ->
                    200 to """{"internalName":"A","version":2,"installedVersion":2}"""
                else -> 200 to ""
            }
        }
        val client = bridge({ shake(server, "tok") })
        client.addRepo("https://r.example.test/repo.json").name shouldBe "R"
        client.install("https://r.example.test/repo.json", "A").installed shouldBe true
        client.update("https://r.example.test/repo.json", "A")
        client.uninstall("A b")
        client.removeRepo("https://r.example.test/repo.json?x=1")
        requests shouldBe listOf(
            """POST tok/repos {"url":"https://r.example.test/repo.json"}""",
            """POST tok/extensions/install {"repoUrl":"https://r.example.test/repo.json","internalName":"A"}""",
            """POST tok/extensions/update {"repoUrl":"https://r.example.test/repo.json","internalName":"A"}""",
            "DELETE tok/extensions/A%20b",
            "DELETE tok/repos?url=https%3A%2F%2Fr.example.test%2Frepo.json%3Fx%3D1",
        )
    }

    @Test
    fun `a restarted companion is found again through a new handshake`() = runBlocking<Unit> {
        val old = fake("old") { _, _, _ -> 200 to "[]" }
        val fresh = fake("new") { _, _, _ -> 200 to """[{"internalName":"A","name":"A","manifestUrl":"u"}]""" }
        var current = shake(old, "old")
        val heard = mutableListOf<String>()
        val client = bridge({ current }, { heard += it.token })
        client.addons() shouldBe emptyList()
        // The companion restarted: new port, new token; the old server no longer answers for this token
        old.stop(0)
        current = shake(fresh, "new")
        client.addons().single().internalName shouldBe "A"
        heard shouldBe listOf("old", "new")
    }

    @Test
    fun `a 404 for the old token asks for a new handshake`() = runBlocking<Unit> {
        val server = fake("new") { _, _, _ -> 200 to "[]" }
        var current = Handshake(server.address.port, "old", 1, "1.0.0")
        val client = bridge({ current })
        client.connect()
        current = shake(server, "new")
        client.repos() shouldBe emptyList()
    }

    @Test
    fun `a real 404 with a current token is an error, not a loop`() {
        val server = fake("tok") { _, _, _ -> 404 to """{"error":"No such extension"}""" }
        var handshakes = 0
        val client = bridge({
            handshakes++
            shake(server, "tok")
        })
        val failure = shouldThrow<BridgeException> { runBlocking { client.uninstall("Z") } }
        failure.status shouldBe 404
        handshakes shouldBe 2
    }

    @Test
    fun `an error body gives its message`() {
        val server = fake("tok") { _, _, _ -> 400 to """{"error":"Not a CloudStream repository"}""" }
        val client = bridge({ shake(server, "tok") })
        val failure = shouldThrow<BridgeException> { runBlocking { client.addRepo("https://x.test/r.json") } }
        failure.status shouldBe 400
        failure.message shouldBe "Not a CloudStream repository"
    }

    @Test
    fun `no companion means unavailable`() {
        val client = bridge({ null })
        shouldThrow<CompanionUnavailableException> { runBlocking { client.repos() } }
    }

    @Test
    fun `a companion speaking another API version is refused`() {
        val client = bridge({ Handshake(1, "t", 2, "9.0.0") })
        shouldThrow<CompanionUnavailableException> { runBlocking { client.connect() } }
    }
}
