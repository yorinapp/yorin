package mihon.feature.media.stremio

import io.kotest.matchers.shouldBe
import io.mockk.mockk
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.Test

class StremioEngineLaneTest {

    private val provider = StremioProvider(mockk(), mockk(), streamTimeoutMs = 15_000)

    @Test
    fun `engine add-ons get a minute, others keep the usual timeout`(): Unit = runBlocking {
        val manifest = StremioFixtures.manifest()
        fun addon(
            key: String,
        ) = InstalledAddon(key, "http://127.0.0.1:1/manifest.json", StremioManifest.parse(manifest), true, 0)
        provider.laneTimeoutMs(addon("cloudstream-addon://Site")) shouldBe ENGINE_LANE_TIMEOUT_MS
        provider.laneTimeoutMs(addon("yorin-server://3/Site")) shouldBe ENGINE_LANE_TIMEOUT_MS
        provider.laneTimeoutMs(addon("https://addon.example/manifest.json")) shouldBe 15_000
    }

    @Test
    fun `partial is read from the streams json and absent means complete`() {
        StremioParser.isPartial("""{"streams":[],"partial":true}""") shouldBe true
        StremioParser.isPartial("""{"streams":[],"partial":false}""") shouldBe false
        StremioParser.isPartial("""{"streams":[]}""") shouldBe false
    }
}
