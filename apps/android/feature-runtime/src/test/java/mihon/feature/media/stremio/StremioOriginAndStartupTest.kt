package mihon.feature.media.stremio

import io.kotest.matchers.shouldBe
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.mockk
import kotlinx.coroutines.runBlocking
import mihon.feature.media.cloudstream.CloudStreamChoice
import org.junit.jupiter.api.Test
import java.net.ConnectException
import java.util.concurrent.atomic.AtomicInteger

class StremioOriginAndStartupTest {

    private val manifest = StremioFixtures.manifest(idPrefixes = null)

    private fun addon(key: String, name: String = key, url: String = key) = InstalledAddon(
        key = key,
        url = url,
        manifest = StremioManifest.parse(manifest.replace("\"name\":\"org.example\"", "\"name\":\"$name\"")),
        enabled = true,
        position = 0,
    )

    @Test
    fun `the add-on a title was opened from is the first lane, the others keep their order`(): Unit = runBlocking {
        val addons = listOf(addon("https://a"), addon("https://b"), addon("https://c"))
        val manager = mockk<StremioAddonManager>()
        coEvery { manager.enabled() } returns addons
        val provider = StremioProvider(manager, mockk())
        provider.lanes("movie/tt1", origin = "https://c").map { it.name } shouldBe
            listOf("https://c", "https://a", "https://b")
        provider.lanes("movie/tt1").map { it.name } shouldBe listOf("https://a", "https://b", "https://c")
        provider.lanes("movie/tt1", origin = "https://gone").map { it.name } shouldBe
            listOf("https://a", "https://b", "https://c")
    }

    @Test
    fun `an engine id names its extension as the origin`() {
        val keys = listOf("https://a", "cloudstream-addon://Site", "yorin-server://3/Other")
        CloudStreamChoice.origin(keys, null, "cs3:Site:abc") shouldBe "cloudstream-addon://Site"
        CloudStreamChoice.origin(keys, null, "cs3:Other:abc") shouldBe "yorin-server://3/Other"
        CloudStreamChoice.origin(keys, null, "tt1") shouldBe null
        CloudStreamChoice.origin(keys, "https://a", "cs3:Site:abc") shouldBe "https://a"
    }

    private fun engineAddon() = addon("cloudstream-addon://Site", url = "http://127.0.0.1:1/manifest.json")

    @Test
    fun `an engine add-on refused while the companion starts is asked again`(): Unit = runBlocking {
        val client = mockk<StremioClient>()
        val calls = AtomicInteger()
        coEvery { client.streamsAnswer(any(), any(), any()) } answers {
            if (calls.incrementAndGet() <
                3
            ) {
                throw ConnectException("Connection refused")
            } else {
                emptyList<StremioStream>() to false
            }
        }
        val manager = mockk<StremioAddonManager>()
        coEvery { manager.enabled() } returns listOf(engineAddon())
        val provider = StremioProvider(manager, client, engineStarting = { true }, engineRetryMs = 5)
        provider.streamsAnswer(engineAddon(), StremioRef("movie", "cs3:Site:x")).second shouldBe false
        calls.get() shouldBe 3
    }

    @Test
    fun `a refused engine add-on fails at once when the companion isn't starting, and other add-ons never retry`() =
        runBlocking {
            val client = mockk<StremioClient>()
            coEvery { client.streamsAnswer(any(), any(), any()) } throws ConnectException("Connection refused")
            val manager = mockk<StremioAddonManager>()
            val stopped = StremioProvider(manager, client, engineStarting = { false }, engineRetryMs = 5)
            (
                runCatching {
                    stopped.streamsAnswer(engineAddon(), StremioRef("movie", "x"))
                }.exceptionOrNull() is ConnectException
                ) shouldBe
                true
            val starting = StremioProvider(manager, client, engineStarting = { true }, engineRetryMs = 5)
            val plain = runCatching {
                starting.streamsAnswer(addon("https://a"), StremioRef("movie", "x"))
            }.exceptionOrNull()
            (plain is ConnectException) shouldBe true
            coVerify(exactly = 2) { client.streamsAnswer(any(), any(), any()) }
        }
}
