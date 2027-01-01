package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.Test
import java.io.IOException
import java.util.Base64

class NovelBrowserModeTest {

    private val checkPage = Base64.getEncoder().encodeToString("<title>Just a moment...</title>".toByteArray())
    private val okPage = Base64.getEncoder().encodeToString("<html>chapter</html>".toByteArray())

    private fun policy() = NovelBrowserPolicy(MemoryBrowserHosts())

    @Test
    fun `a check again right after a passed window enters browser mode`() {
        val policy = policy()
        policy.challengePassed("novels.example")
        assertTrue(
            policy.afterReplay(
                "novels.example",
                "https://novels.example/a",
                403,
                mapOf("cf-mitigated" to "challenge"),
                checkPage,
            ),
        )
        assertTrue(policy.useBrowser("novels.example"))
        assertEquals("https://novels.example/a", policy.parkUrl("novels.example"))
    }

    @Test
    fun `any web page check after a passed window enters browser mode, an api error or a 429 does not`() {
        val plainPage = Base64.getEncoder().encodeToString("<html><body>Please wait</body></html>".toByteArray())
        val json = Base64.getEncoder().encodeToString("{\"error\":\"denied\"}".toByteArray())
        val html = mapOf("content-type" to "text/html; charset=utf-8")

        val page = policy().also { it.challengePassed("novels.example") }
        assertTrue(page.afterReplay("novels.example", "https://novels.example/a", 503, html, plainPage))
        assertTrue(page.useBrowser("novels.example"))

        val api = policy().also { it.challengePassed("novels.example") }
        assertFalse(
            api.afterReplay(
                "novels.example",
                "https://novels.example/a",
                403,
                mapOf("content-type" to "application/json"),
                json,
            ),
        )
        val limited = policy().also { it.challengePassed("novels.example") }
        assertFalse(limited.afterReplay("novels.example", "https://novels.example/a", 429, html, plainPage))
    }

    @Test
    fun `no pass first or a normal answer keeps the host native`() {
        val policy = policy()
        assertFalse(policy.afterReplay("novels.example", "https://novels.example/", 403, emptyMap(), checkPage))
        policy.challengePassed("novels.example")
        assertFalse(policy.afterReplay("novels.example", "https://novels.example/", 200, emptyMap(), okPage))
        // The pass was used up by that answer
        assertFalse(policy.afterReplay("novels.example", "https://novels.example/", 403, emptyMap(), checkPage))
        assertFalse(policy.useBrowser("novels.example"))
    }

    @Test
    fun `hosts are isolated and OPDS never uses the browser`() {
        val policy = policy()
        policy.challengePassed("novels.example")
        policy.afterReplay("novels.example", "https://novels.example/", 503, emptyMap(), checkPage)
        assertTrue(policy.useBrowser("NOVELS.example."))
        assertFalse(policy.useBrowser("other.example"))
        assertFalse(policy.useBrowser("novels.example", viaPlugin = false))
    }

    @Test
    fun `the switch sets and clears a host`() {
        val policy = policy()
        policy.setEnabled("novels.example", true)
        assertTrue(policy.useBrowser("novels.example"))
        policy.setEnabled("novels.example", false)
        assertFalse(policy.useBrowser("novels.example"))
    }

    @Test
    fun `only the result with the request's token is accepted`() = runBlocking {
        val slot = NovelBrowserSlot()
        var current: NovelBrowserSlot? = slot
        val bridge = NovelBrowserBridge { current }
        bridge.deliver("wrong", """{"status":200}""")
        assertFalse(slot.result.isCompleted)
        bridge.deliver(null, "{}")
        assertFalse(slot.result.isCompleted)
        bridge.deliver(slot.token, """{"status":200}""")
        assertEquals("""{"status":200}""", slot.result.await())
        current = null
        bridge.deliver(slot.token, """{"status":500}""")
        assertEquals("""{"status":200}""", slot.result.await())
        assertNotEquals(slot.token, NovelBrowserSlot().token)
    }

    @Test
    fun `a page answer decodes with lower case headers`() {
        val json = """{"status":200,"url":"https://novels.example/a","headers":{"Content-Type":"text/html"},""" +
            """"bodyBase64":"$okPage"}"""
        val response = NovelBrowserResult.decode(json)
        assertEquals(200, response.status)
        assertEquals("text/html", response.headers["content-type"])
        assertEquals(okPage, response.bodyBase64)
    }

    @Test
    fun `an error answer or a body over the cap is refused`() {
        shouldThrow<IOException> { NovelBrowserResult.decode("""{"error":"Failed to fetch"}""") }
        shouldThrow<IOException> { NovelBrowserResult.decode("not json") }
        val big = Base64.getEncoder().encodeToString(ByteArray(300))
        shouldThrow<IOException> {
            NovelBrowserResult.decode("""{"status":200,"url":"https://novels.example/","bodyBase64":"$big"}""", 200)
        }
        NovelBrowserResult.decode("""{"status":200,"url":"https://novels.example/","bodyBase64":"$big"}""", 300)
    }

    @Test
    fun `a page passes when it loaded and shows no check markers`() {
        assertFalse(NovelCheckProbe.passed("Just a moment...\nChecking your browser", true, null, null))
        assertFalse(NovelCheckProbe.passed("Chapter 1\ntext", false, null, null))
        assertFalse(NovelCheckProbe.passed("", true, null, null))
        assertTrue(NovelCheckProbe.passed("Chapter 1\ntext", true, null, null))
        assertTrue(NovelCheckProbe.passed("Just a moment...", true, "a=1", "a=1; cf_clearance=x"))
        assertFalse(NovelCheckProbe.passed("Just a moment...", true, "cf_clearance=x", "cf_clearance=x"))
    }
}

private fun assertTrue(value: Boolean) = value shouldBe true
private fun assertFalse(value: Boolean) = value shouldBe false
private fun <T> assertEquals(expected: T, actual: T) = actual shouldBe expected
private fun <T> assertNotEquals(unexpected: T, actual: T) = actual shouldNotBe unexpected
