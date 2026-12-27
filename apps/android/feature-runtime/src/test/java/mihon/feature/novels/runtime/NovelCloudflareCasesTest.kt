package mihon.feature.novels.runtime

import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File
import java.util.Base64

/** `contracts/fixtures/novels/cloudflare/check-cases.json`: a check, a hard block or neither, for every classifier. */
class NovelCloudflareCasesTest {

    private val fixture = Json.parseToJsonElement(
        File(NovelTestSupport.exampleDir, "../../cloudflare/check-cases.json").readText(),
    ).jsonObject

    @Test
    fun `check cases`() {
        val cases = fixture.getValue("cases").jsonArray.map { it.jsonObject }
        cases.size shouldNotBe 0
        cases.forEach { case ->
            val name = case.getValue("name").jsonPrimitive.content
            val status = case.getValue("status").jsonPrimitive.int
            val headers = case.getValue("headers").jsonObject.mapValues { it.value.jsonPrimitive.content }
            val body = case.getValue("body").jsonPrimitive.content
            val expected = case.getValue("expected").jsonPrimitive.content
            val challenge = expected == "challenge"
            val mitigated = headers["cf-mitigated"]

            // A 520–527 (the site is down) is a plain error even though its page carries `cf-error-details`.
            val blocked = NovelBookFileDownloader.isBlockPage(mitigated, body) && status !in 520..527
            (name to blocked) shouldBe (name to (expected == "blocked"))
            (name to NovelBookFileDownloader.looksLikeChallenge(status, mitigated, headers["server"], body)) shouldBe
                (name to challenge)
            val check = NovelBookFileDownloader.isCheckPage(
                status,
                mitigated,
                headers["server"],
                headers["content-type"],
                body,
            )
            (name to check) shouldBe (name to challenge)
            val policy = NovelBrowserPolicy(MemoryBrowserHosts())
            policy.challengePassed("books.example.org")
            val base64 = Base64.getEncoder().encodeToString(body.toByteArray())
            val url = fixture.getValue("url").jsonPrimitive.content
            (name to policy.afterReplay("books.example.org", url, status, headers, base64)) shouldBe (name to challenge)
        }
    }

    @Test
    fun `a block page's text is no check`() {
        NovelBookFileDownloader.hasCheckMarkers(
            "Attention Required! | Cloudflare Sorry, you have been blocked",
        ) shouldBe
            false
        NovelBookFileDownloader.hasCheckMarkers("Just a moment... Checking your browser") shouldBe true
    }

    @Test
    fun `the runtime's blocked kind is typed`() {
        val error = NovelRuntimeException.of("blocked", "The site refused the request.", "https://books.example.org/x")
        (error as NovelRuntimeException.Blocked).url shouldBe "https://books.example.org/x"
        error.message shouldBe NovelRuntimeException.BLOCKED_MESSAGE
    }
}
