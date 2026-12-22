package mihon.feature.sources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Test

/** `contracts/fixtures/sources`, as MangaKit and the desktop crates run them. */
class SourcesFixturesTest {

    private fun cases(name: String) = Json.parseToJsonElement(
        requireNotNull(javaClass.getResource("/sources/$name")) { "missing fixture $name" }.readText(),
    ).jsonObject["cases"]!!.jsonArray.map { it.jsonObject }

    private fun JsonObject.str(key: String) = this[key]?.jsonPrimitive?.contentOrNull

    @Test
    fun `detectLink runs every case`() {
        val all = cases("detect-cases.json")
        all.isNotEmpty() shouldBe true
        for (case in all) {
            withClue(case.str("name")) {
                SourceLinks.detect(case.str("url")!!, case.str("fetched")).fixtureName shouldBe case.str("expect")
                case.str("apk")?.let {
                    SourceLinks.apkFamily(case.str("url")!!, case.str("fetched")).name.lowercase() shouldBe it
                }
            }
        }
    }

    private data class Fixture(
        override val id: String,
        override val name: String,
        override val lang: String,
        override val popular: Boolean,
        override val runnable: Boolean,
        override val installed: Boolean,
        override val updated: Long,
    ) : Offered

    @Test
    fun `groupAvailable runs every case`() {
        val all = cases("group-cases.json")
        all.isNotEmpty() shouldBe true
        for (case in all) {
            withClue(case.str("name")) {
                val sources = case["sources"]!!.jsonArray.map { it.jsonObject }.map { s ->
                    Fixture(
                        id = s.str("id")!!,
                        name = s.str("name")!!,
                        lang = s.str("lang").orEmpty(),
                        popular = s["popular"]?.jsonPrimitive?.boolean ?: false,
                        runnable = s["runnable"]?.jsonPrimitive?.boolean ?: true,
                        installed = s["installed"]?.jsonPrimitive?.boolean ?: false,
                        updated = s["updated"]?.jsonPrimitive?.long ?: 0,
                    )
                }
                val order = when (case.str("order")) {
                    "az" -> SourceOrder.AZ
                    "newest" -> SourceOrder.NEWEST
                    else -> SourceOrder.POPULAR
                }
                val languages = case["languages"]!!.jsonArray.map { it.jsonPrimitive.content }
                val grouped = SourceGrouping.group(sources, languages, order)
                val expect = case["expect"]!!.jsonObject

                grouped.leftOut shouldBe expect["leftOut"]!!.jsonPrimitive.int
                grouped.total shouldBe expect["total"]!!.jsonPrimitive.int
                val sections = expect["sections"]!!.jsonArray.map { it.jsonObject }
                grouped.sections.size shouldBe sections.size
                grouped.sections.zip(sections).forEach { (got, want) ->
                    got.lang shouldBe want.str("lang")
                    got.open shouldBe want["open"]!!.jsonPrimitive.boolean
                    got.count shouldBe want["count"]!!.jsonPrimitive.int
                    got.sources.map { it.id } shouldBe want["ids"]!!.jsonArray.map { it.jsonPrimitive.content }
                    got.visible shouldBe want["visible"]!!.jsonPrimitive.int
                    got.more shouldBe want["more"]!!.jsonPrimitive.int
                }
                grouped.ticked shouldBe
                    sections.flatMap { s -> s["ticked"]!!.jsonArray.map { it.jsonPrimitive.content } }
            }
        }
    }

    @Test
    fun `health words follow the most pressing fact`() {
        SourceHealthWords.of(HealthFacts()).label shouldBe HealthLabel.WORKING
        SourceHealthWords.of(HealthFacts(hasUpdate = true)).label shouldBe HealthLabel.UPDATE_READY
        SourceHealthWords.of(HealthFacts(unverified = true, hasUpdate = true)).label shouldBe HealthLabel.UPDATE_READY
        SourceHealthWords.of(HealthFacts(unreachable = true, hasUpdate = true)).action shouldBe HealthAction.RETRY
        SourceHealthWords.of(HealthFacts(needsLink = true)).action shouldBe HealthAction.ADD_LINK
        val site = SourceHealthWords.of(HealthFacts(broken = "Cloudflare check", siteUrl = "https://example.org"))
        site.action shouldBe HealthAction.OPEN_SITE
        site.detail shouldBe "site asked for a check"
        SourceHealthWords.of(HealthFacts(broken = "Script error")).action shouldBe HealthAction.REINSTALL
    }
}
