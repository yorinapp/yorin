package shiori.data.novel

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import shiori.domain.media.model.MediaSources
import shiori.domain.novel.model.NovelIds
import java.io.File

/** `contracts/fixtures/novels/ids.json`, as the iOS and desktop apps check it. */
class NovelIdsTest {

    private val root: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels") }
        .first { it.isDirectory }

    private val fixture: JsonObject = Json.parseToJsonElement(File(root, "ids.json").readText()).jsonObject

    private fun JsonObject.text(name: String) = getValue(name).jsonPrimitive.content

    @Test
    fun `source ids follow the md5 rule`() {
        val cases = fixture.getValue("sourceIds").jsonArray.map { it.jsonObject }
        (cases.size >= 10) shouldBe true
        cases.forEach { case ->
            val inputs = case.getValue("inputs").jsonObject
            val expected = case.text("sourceId").toLong()
            val actual = when (case.text("kind")) {
                "check" -> MediaSources.STREMIO_ID
                "lnreader" -> NovelIds.lnReaderSourceId(inputs.text("pluginId"))
                "local" -> NovelIds.LOCAL_SOURCE_ID
                "gutenberg" -> NovelIds.GUTENBERG_SOURCE_ID
                "tracker" -> NovelIds.TRACKER_SOURCE_ID
                "opds" -> NovelIds.opdsSourceId(inputs.text("serverURL"), inputs.text("user"))
                else -> error("Unknown kind in ${case.text("name")}")
            }
            actual shouldBe expected
            MediaSources.sourceId(case.text("key")) shouldBe expected
        }
    }

    @Test
    fun `local book urls are the sha256 of the file`() {
        fixture.getValue("localBookUrls").jsonArray.map { it.jsonObject }.forEach { case ->
            val bytes = case["bytesUtf8"]?.jsonPrimitive?.content?.toByteArray()
                ?: File(root, case.text("file")).readBytes()
            NovelIds.localBookUrl(bytes) shouldBe case.text("url")
        }
    }

    @Test
    fun `item and unit keys round trip, splitting on the first two colons only`() {
        fixture.getValue("itemKeys").jsonArray.map { it.jsonObject }.forEach { case ->
            val sourceId = case.text("sourceId").toLong()
            val key = NovelIds.itemKey(sourceId, case.text("url"))
            key shouldBe case.text("itemKey")
            NovelIds.parseItemKey(key) shouldBe (sourceId to case.text("url"))
        }
        fixture.getValue("unitKeys").jsonArray.map { it.jsonObject }.forEach { case ->
            NovelIds.unitKey(case.text("chapterUrl")) shouldBe case.text("unitKey")
        }
        NovelIds.parseItemKey("manga:1:x") shouldBe null
    }
}
