package mihon.feature.yorinserver

import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldNotContain
import kotlinx.coroutines.test.TestScope
import kotlinx.coroutines.test.runTest
import mihon.feature.yorinserver.YorinServerRules.State
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

class YorinServerConnectionsTest {

    private val base = "http://10.0.0.5:4610"
    private val token = "WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE"
    private val remoteId = "6f1c2d3e-0000-4000-8000-00000000a001"
    private val urls = YorinServerRules.Urls(base, token)
    private val http = FakeYorinHttp()

    private val storage = object : YorinServerConnections.Storage {
        override var servers = "[]"
    }
    private val tokens = object : YorinServerConnections.Tokens {
        val saved = HashMap<Long, String>()
        override fun get(serverId: Long) = saved[serverId]
        override fun put(serverId: Long, token: String) {
            saved[serverId] = token
        }

        override fun remove(serverId: Long) {
            saved.remove(serverId)
        }
    }
    private val log = mutableListOf<String>()
    private val links = object : YorinServerLinks {
        override suspend fun syncAddons(serverId: Long, internalNames: List<String>?) {
            log += "addons ${internalNames ?: "paused"}"
        }

        override suspend fun syncSuwayomi(serverId: Long, name: String, baseUrl: String) {
            log += "suwayomi $baseUrl"
        }

        override suspend fun removeAddons(serverId: Long) {
            log += "removeAddons"
        }

        override fun removeSuwayomi(serverId: Long) {
            log += "removeSuwayomi"
        }
    }
    private val addonUrls = YorinServerUrls()
    private val scope = TestScope()

    private fun connections() = YorinServerConnections(
        YorinServerClient(http),
        storage,
        tokens,
        links,
        addonUrls,
        lazyOf(OkHttpClient()),
        scope,
    )

    private fun serverUp(
        engines: String = ENGINES,
        addons: String = """[{"internalName":"ExampleProvider","manifestUrl":"x"}]""",
    ) {
        http.on(
            "GET",
            urls.info,
            body = """{"serverId":"$remoteId","name":"Studio Mac","version":"1.0.0",""" +
                """"apiVersion":1,"engines":[$engines]}""",
        )
        http.on("GET", urls.bridgeStatus, body = """{"apiVersion":1}""")
        http.on("GET", urls.bridgeAddons, body = addons)
        http.on(
            "POST",
            urls.mihonCall,
            body = """{"result":[{"id":"1234567890123","name":"Example Source","lang":"en","supportsLatest":true}]}""",
        )
        http.on("POST", urls.suwayomiGraphql, body = """{"data":{}}""")
    }

    private fun pairing() = YorinServerRules.parsePairing("yorin://server?url=$base&token=$token&id=$remoteId")
        as YorinServerRules.Pairing.Address

    @Test
    fun `connecting adds the record, the add-ons, the Suwayomi record and the Mihon sources`() = runTest {
        serverUp()
        val c = connections()
        val record = c.connect(pairing(), token)

        record.serverId shouldBe YorinServerRules.serverId(base)
        record.remoteId shouldBe remoteId
        record.engines shouldContainExactly listOf("mihon", "suwayomi", "cloudstream")
        record.addons shouldContainExactly listOf("ExampleProvider")
        record.mihonSources.single().id shouldBe "1234567890123"
        c.sources.value.single().id shouldBe 1234567890123L
        log shouldContainExactly listOf("addons [ExampleProvider]", "suwayomi $base")
        tokens.saved[record.serverId] shouldBe token
        addonUrls.get(urls.addonKey("ExampleProvider")) shouldBe urls.manifestUrl("ExampleProvider")
        c.statuses.value[record.serverId]?.state shouldBe State.CONNECTED
    }

    @Test
    fun `the access key is never stored in the record`() = runTest {
        serverUp()
        connections().connect(pairing(), token)
        storage.servers shouldNotContain token
    }

    @Test
    fun `a wrong key connects nothing`() = runTest {
        http.on(
            "GET",
            urls.info,
            body = """{"serverId":"$remoteId","name":"S","apiVersion":1,"engines":[$ENGINES_CLOUD]}""",
        )
        val c = connections()
        val e = assertThrows<YorinServerConnections.ConnectException> { c.connect(pairing(), token) }
        e.state shouldBe State.WRONG_TOKEN
        c.servers.value shouldBe emptyList()
        tokens.saved.isEmpty() shouldBe true
        log shouldBe emptyList()
    }

    @Test
    fun `a server that went away pauses its add-ons and keeps its sources`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        log.clear()
        http.down = true
        c.refresh(id)

        c.statuses.value[id]?.state shouldBe State.UNREACHABLE
        log shouldContainExactly listOf("addons paused")
        addonUrls.get(urls.addonKey("ExampleProvider")) shouldBe null
        c.servers.value.single().mihonSources.size shouldBe 1
        c.sources.value.size shouldBe 1
    }

    @Test
    fun `refreshing drops add-ons the server no longer has`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        log.clear()
        serverUp(addons = """[{"internalName":"OtherProvider","manifestUrl":"y"}]""")
        c.refresh(id)

        log shouldContainExactly listOf("addons [OtherProvider]", "suwayomi $base")
        c.record(id)?.addons shouldContainExactly listOf("OtherProvider")
        addonUrls.get(urls.addonKey("ExampleProvider")) shouldBe null
        addonUrls.get(urls.addonKey("OtherProvider")) shouldBe urls.manifestUrl("OtherProvider")
    }

    @Test
    fun `disconnecting removes everything the connection added`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        log.clear()
        c.disconnect(id)

        log shouldContainExactly listOf("removeAddons", "removeSuwayomi")
        c.servers.value shouldBe emptyList()
        c.sources.value shouldBe emptyList()
        tokens.saved.isEmpty() shouldBe true
        addonUrls.get(urls.addonKey("ExampleProvider")) shouldBe null
        storage.servers shouldBe "[]"
    }

    @Test
    fun `a stored server comes back with its add-on addresses and without a network call`() = runTest {
        serverUp()
        connections().connect(pairing(), token)
        val again = YorinServerUrls()
        YorinServerConnections(YorinServerClient(http), storage, tokens, links, again, lazyOf(OkHttpClient()), scope)
        again.get(urls.addonKey("ExampleProvider")) shouldBe urls.manifestUrl("ExampleProvider")
    }

    @Test
    fun `a CloudStream repository link is added to the Bridge`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        http.on(
            "POST",
            urls.bridgeRepos,
            body = """{"url":"https://example.org/streams/repo.json","extensions":[{"internalName":"A"}]}""",
        )
        val result = c.addRepository(id, "cloudstreamrepo://example.org/streams/repo.json")
        result shouldBe YorinServerConnections.RepoResult.Added(
            YorinServerRules.RepoKind.CLOUDSTREAM,
            "https://example.org/streams/repo.json",
            1,
        )
        http.requests.last().body shouldBe """{"url":"https://example.org/streams/repo.json"}"""
    }

    @Test
    fun `a Mihon repository link is kept for the host`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        http.on(
            "POST",
            urls.mihonCall,
            body = """{"result":{"store":{"indexUrl":"i","name":"Example","signingKey":"k"},"extensions":[]}}""",
        )
        val link = "tachiyomi://add-repo?url=https%3A%2F%2Fexample.org%2Fmanga%2Findex.min.json"
        c.addRepository(id, link) shouldBe YorinServerConnections.RepoResult.Added(
            YorinServerRules.RepoKind.MIHON,
            "https://example.org/manga/index.min.json",
            0,
        )
        c.record(id)?.mihonRepos shouldContainExactly listOf("https://example.org/manga/index.min.json")
    }

    @Test
    fun `a link that is no repository is refused`() = runTest {
        serverUp()
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        http.on("GET", "https://example.org/page", body = "<html></html>")
        c.addRepository(id, "https://example.org/page") shouldBe YorinServerConnections.RepoResult.NotRepository
    }

    @Test
    fun `a pasted repository link is offered to the connected servers that run its engine`() = runTest {
        serverUp(engines = ENGINES_CLOUD)
        val c = connections()
        val id = c.connect(pairing(), token).serverId
        val cloud = c.classify("cloudstreamrepo://example.org/streams/repo.json")?.kind
        cloud shouldBe YorinServerRules.RepoKind.CLOUDSTREAM
        c.serversFor(YorinServerRules.RepoKind.CLOUDSTREAM).map { it.serverId } shouldContainExactly listOf(id)
        c.serversFor(YorinServerRules.RepoKind.MIHON) shouldBe emptyList()
    }

    @Test
    fun `a page that is no repository is not classified as one`() = runTest {
        serverUp()
        val c = connections()
        http.on("GET", "https://example.org/page", body = "<html></html>")
        c.classify("https://example.org/page")?.kind shouldBe YorinServerRules.RepoKind.NONE
    }

    private companion object {
        const val ENGINES_CLOUD = """{"id":"cloudstream","status":"running","extensions":1}"""
        const val ENGINES = ENGINES_CLOUD + """,{"id":"mihon","status":"running"},""" +
            """{"id":"suwayomi","status":"running","version":"v1"}"""
    }
}
