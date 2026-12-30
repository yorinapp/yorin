package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.network.NetworkHelper
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class DefaultUserAgentTest {
    private fun ua(chrome: Int) = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) " +
        "Chrome/$chrome.0.0.0 Mobile Safari/537.36"

    @Test
    fun `follows a newer WebView`() {
        NetworkHelper.userAgentFor("158.0.7300.52") shouldBe ua(158)
    }

    @Test
    fun `never below the floor and falls back without a WebView`() {
        NetworkHelper.userAgentFor("120.0.1.2") shouldBe ua(149)
        NetworkHelper.userAgentFor(null) shouldBe ua(149)
        NetworkHelper.userAgentFor("beta") shouldBe ua(149)
    }
}
