package mihon.feature.sources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File
import java.util.concurrent.atomic.AtomicInteger

/** `contracts/fixtures/sources/format-links.json`: `pages`, `bodyNotices` and `messages`. */
class RepoPageResolverTest {

    private val spec = Json.parseToJsonElement(
        File(System.getProperty("yorin.sourcesFixtures")!!, "format-links.json").readText(),
    ).jsonObject
    private val messages = spec["messages"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content }

    @Test
    fun `the wording is the fixtures`() {
        SourceNotices.NO_INDEX shouldBe messages["noIndex"]
        SourceNotices.KOTATSU_SITES shouldBe messages["kotatsuSites"]
        SourceNotices.KOTATSU_CATALOG shouldBe messages["kotatsuCatalog"]
        SourceNotices.KOTATSU_NO_FILE shouldBe messages["kotatsuNoFile"]
        SourceNotices.KOTATSU_TSUKI shouldBe messages["kotatsuTsuki"]
        SourceNotices.ADDON_LIST shouldBe messages["addonList"]
    }

    @Test
    fun `body notices match the fixtures`() {
        for (case in spec["bodyNotices"]!!.jsonArray.map { it.jsonObject }) {
            withClue(case["name"]!!.jsonPrimitive.content) {
                SourceNotices.forBody(case["body"]!!.jsonPrimitive.content) shouldBe
                    case["notice"]?.takeIf { it !is JsonNull }?.jsonPrimitive?.content?.let { messages[it] }
            }
        }
    }

    @Test
    fun `pages resolve as the fixtures say`() = runBlocking {
        val limit = spec["maxRequests"]!!.jsonPrimitive.int
        for (case in spec["pages"]!!.jsonArray.map { it.jsonObject }) {
            val responses = case["responses"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content }
            val asked = AtomicInteger()
            val hit = RepoPageResolver.resolve(case["link"]!!.jsonPrimitive.content) { url ->
                asked.incrementAndGet()
                responses[url]
            }
            withClue(case["name"]!!.jsonPrimitive.content) {
                (asked.get() <= limit) shouldBe true
                val expect = case["expect"]?.takeIf { it !is JsonNull }?.jsonObject
                when {
                    expect == null -> hit shouldBe null
                    expect["notice"] != null ->
                        hit shouldBe
                            PageHit.Notice(messages[expect["notice"]!!.jsonPrimitive.content]!!)
                    else -> {
                        val index = hit as PageHit.Index
                        index.format shouldBe expect["format"]!!.jsonPrimitive.content
                        index.url shouldBe expect["url"]!!.jsonPrimitive.content
                    }
                }
            }
        }
    }

    @Test
    fun `a forge that answers nothing leaves the guesses`() = runBlocking {
        val hit = RepoPageResolver.resolve("https://github.com/example/demo-x") { url ->
            if (url.endsWith("/HEAD/manifest.json")) """{"scrapers":[{"id":"a"}]}""" else null
        }
        hit shouldNotBe null
        (hit as PageHit.Index).format shouldBe "nuvio"
        Unit
    }
}
