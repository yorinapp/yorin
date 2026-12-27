package mihon.feature.yorinserver

import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldNotContain
import kotlinx.coroutines.test.runTest
import mihon.feature.yorinserver.YorinServerRules.State
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

class YorinServerClientTest {

    private val base = "http://10.0.0.5:4610"
    private val token = "WW9yaW5FeGFtcGxlVG9rZW4tbm90LWEtc2VjcmV0ISE"
    private val urls = YorinServerRules.Urls(base, token)
    private val http = FakeYorinHttp()
    private val client = YorinServerClient(http)

    private fun info(engines: String, id: String = "6f1c2d3e-0000-4000-8000-00000000a001") =
        """{"serverId":"$id","name":"Studio Mac","version":"1.0.0","apiVersion":1,"engines":[$engines]}"""

    private val cloudstream = """{"id":"cloudstream","status":"running","extensions":2}"""
    private val mihon = """{"id":"mihon","status":"running"}"""

    @Test
    fun `a good key on a running server is connected and the probe is the CloudStream status`() = runTest {
        http.on("GET", urls.info, body = info(cloudstream))
        http.on("GET", urls.bridgeStatus, body = """{"apiVersion":1}""")
        val check = client.check(base, token, null)
        check.state shouldBe State.CONNECTED
        check.info?.name shouldBe "Studio Mac"
        http.requests.map { it.url } shouldContainExactly listOf(urls.info, urls.bridgeStatus)
    }

    @Test
    fun `yorin json is asked for without the key`() = runTest {
        http.on("GET", urls.info, body = info(cloudstream))
        client.check(base, null, null).state shouldBe State.NEEDS_TOKEN
        http.requests.single().url shouldNotContain token
    }

    @Test
    fun `a wrong key is a 404 on the probe`() = runTest {
        http.on("GET", urls.info, body = info(cloudstream))
        client.check(base, token, null).state shouldBe State.WRONG_TOKEN
    }

    @Test
    fun `a server that does not answer is unreachable`() = runTest {
        http.down = true
        val check = client.check(base, token, null)
        check.state shouldBe State.UNREACHABLE
        check.info shouldBe null
    }

    @Test
    fun `another server at the address sends no key`() = runTest {
        http.on("GET", urls.info, body = info(cloudstream, id = "other"))
        client.check(base, token, "6f1c2d3e-0000-4000-8000-00000000a001").state shouldBe State.DIFFERENT_SERVER
        http.requests.map { it.url } shouldContainExactly listOf(urls.info)
    }

    @Test
    fun `the Mihon host is probed with an installed call when it is the only engine`() = runTest {
        http.on("GET", urls.info, body = info(mihon))
        http.on("POST", urls.mihonCall, body = """{"result":[]}""")
        client.check(base, token, null).state shouldBe State.CONNECTED
        http.requests.last().body shouldBe """{"method":"installed","args":{}}"""
    }

    @Test
    fun `an engine that is switched off answers 503`() = runTest {
        http.on("GET", urls.info, body = info(mihon))
        http.on("POST", urls.mihonCall, status = 503)
        client.check(base, token, null).state shouldBe State.ENGINE_OFF
    }

    @Test
    fun `a server with no running engine is off or starting`() = runTest {
        http.on("GET", urls.info, body = info("""{"id":"suwayomi","status":"downloading","downloadBytes":10}"""))
        client.check(base, token, null).state shouldBe State.STARTING
        http.requests.map { it.url } shouldContainExactly listOf(urls.info)
    }

    @Test
    fun `repositories and extensions go to the Bridge under the key`() = runTest {
        http.on(
            "GET",
            urls.bridgeRepos,
            body = """[{"url":"https://example.org/r.json","name":"Example",""" +
                """"extensions":[{"internalName":"ExampleProvider","version":3,"installedVersion":3}]}]""",
        )
        http.on("POST", urls.bridgeRepos, body = """{"url":"https://example.org/r.json","extensions":[]}""")
        http.on("DELETE", urls.bridgeRepos + "?url=https%3A%2F%2Fexample.org%2Fr.json")
        http.on("POST", urls.bridge("extensions/install"), body = """{"internalName":"ExampleProvider"}""")
        http.on("DELETE", urls.bridge("extensions/Example%20Provider"))
        http.on(
            "GET",
            urls.bridgeAddons,
            body = """[{"internalName":"A","manifestUrl":"x"},{"internalName":"A","manifestUrl":"x"},""" +
                """{"internalName":"B","manifestUrl":"y"}]""",
        )

        client.repos(urls).single().installedCount shouldBe 1
        client.addRepo(urls, "https://example.org/r.json").url shouldBe "https://example.org/r.json"
        client.removeRepo(urls, "https://example.org/r.json")
        client.install(urls, "https://example.org/r.json", "ExampleProvider").internalName shouldBe "ExampleProvider"
        client.uninstall(urls, "Example Provider")
        client.addons(urls) shouldContainExactly listOf("A", "B")
    }

    @Test
    fun `use for other titles is read from the add-ons and set per extension`() = runTest {
        http.on(
            "GET",
            urls.bridgeAddons,
            body = """[{"internalName":"A","manifestUrl":"x","useForOtherTitles":true},""" +
                """{"internalName":"B","name":"Bee","manifestUrl":"y","useForOtherTitles":false}]""",
        )
        http.on("POST", urls.bridge("extensions/Example%20Provider/settings"), body = "{}")
        http.on("POST", urls.bridge("extensions/B/settings"), body = "{}")

        client.addonList(urls).map { it.internalName to it.useForOtherTitles } shouldContainExactly
            listOf("A" to true, "B" to false)
        client.setUseForOtherTitles(urls, "Example Provider", true)
        client.setUseForOtherTitles(urls, "B", null)

        http.requests.mapNotNull { it.body } shouldContainExactly
            listOf("""{"useForOtherTitles":true}""", """{"useForOtherTitles":null}""")
    }

    @Test
    fun `an engine without the setting sends no field`() = runTest {
        http.on("GET", urls.bridgeAddons, body = """[{"internalName":"A","manifestUrl":"x"}]""")
        client.addonList(urls).single().useForOtherTitles shouldBe null
    }

    @Test
    fun `an error from the Bridge carries its message`() = runTest {
        http.on("POST", urls.bridgeRepos, status = 400, body = """{"error":"not a CloudStream repository"}""")
        val e = assertThrows<YorinServerException> { client.addRepo(urls, "https://example.org/x") }
        e.status shouldBe 400
        e.message shouldBe "not a CloudStream repository"
    }

    @Test
    fun `the Mihon host answers a result or an error`() = runTest {
        http.on(
            "POST",
            urls.mihonCall,
            body = """{"result":[{"id":"1","name":"Example Source","lang":"en","extra":1}]}""",
        )
        client.mihonSources(urls).single().name shouldBe "Example Source"
        http.on("POST", urls.mihonCall, body = """{"error":{"code":"untrusted","message":"signer is not trusted"}}""")
        val e = assertThrows<YorinServerException> {
            client.mihonInstall(urls, MihonAvailable("Example", "example.pkg", "https://example.org/a.apk"), "key")
        }
        e.code shouldBe "untrusted"
        e.message shouldBe "signer is not trusted"
    }
}
