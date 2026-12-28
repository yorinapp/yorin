package eu.kanade.tachiyomi.util.system

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class WebViewUtilUserAgentTest {

    private fun ua(chrome: Int) = "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) " +
        "Chrome/$chrome.0.0.0 Mobile Safari/537.36"

    @Test
    fun `follows a newer WebView`() {
        WebViewUtil.userAgentFor("158.0.7300.52") shouldBe ua(158)
    }

    @Test
    fun `never claims a Chrome older than the minimum`() {
        WebViewUtil.userAgentFor("120.0.6099.43") shouldBe ua(WebViewUtil.MINIMUM_USER_AGENT_CHROME_VERSION)
    }

    @Test
    fun `falls back to the minimum without a readable WebView`() {
        WebViewUtil.userAgentFor(null) shouldBe ua(WebViewUtil.MINIMUM_USER_AGENT_CHROME_VERSION)
        WebViewUtil.userAgentFor("") shouldBe ua(WebViewUtil.MINIMUM_USER_AGENT_CHROME_VERSION)
        WebViewUtil.userAgentFor("beta") shouldBe ua(WebViewUtil.MINIMUM_USER_AGENT_CHROME_VERSION)
    }
}
