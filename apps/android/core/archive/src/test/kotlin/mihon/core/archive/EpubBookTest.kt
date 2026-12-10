package mihon.core.archive

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import java.io.File

/** The `expected.json` files in `contracts/fixtures/novels/epub`, as the other apps check them. */
class EpubBookTest {

    private val root: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/epub") }
        .first { it.isDirectory }

    private fun JsonObject.text(name: String): String? = (get(name) as? JsonPrimitive)?.takeIf {
        it !is JsonNull
    }?.content

    private fun toc(entries: List<EpubTocEntry>): JsonArray = JsonArray(
        entries.map {
            JsonObject(
                mapOf(
                    "title" to JsonPrimitive(it.title),
                    "href" to JsonPrimitive(it.href),
                    "level" to JsonPrimitive(it.level),
                    "children" to toc(it.children),
                ),
            )
        },
    )

    @ParameterizedTest
    @ValueSource(strings = ["epub2-ncx", "epub3-nav"])
    fun `parses to the expected json`(name: String) {
        val expected = Json.parseToJsonElement(File(root, "$name.expected.json").readText()).jsonObject
        EpubBook.open(File(root, expected.text("file")!!)).use { book ->
            val pkg = expected.getValue("package").jsonObject
            book.packagePath shouldBe pkg.text("path")
            book.packageVersion shouldBe pkg.text("version")
            book.tocSource shouldBe pkg.text("tocSource")

            val meta = expected.getValue("metadata").jsonObject
            book.metadata.title shouldBe meta.text("title")
            book.metadata.author shouldBe meta.text("author")
            book.metadata.language shouldBe meta.text("language")
            book.metadata.identifier shouldBe meta.text("identifier")

            book.cover shouldBe expected.text("cover")
            book.read(book.cover!!)!!.take(4) shouldBe listOf<Byte>(0x89.toByte(), 0x50, 0x4e, 0x47)

            book.spine.map { Triple(it.idref, it.href, it.linear) } shouldBe
                expected.getValue("spine").jsonArray.map {
                    val o = it.jsonObject
                    Triple(o.text("idref")!!, o.text("href")!!, o.getValue("linear").jsonPrimitive.boolean)
                }
            toc(book.toc) shouldBe expected.getValue("toc")
            book.chapters.map { listOf(it.number, it.name, it.href, it.volume) } shouldBe
                expected.getValue("chapters").jsonArray.map {
                    val o = it.jsonObject
                    listOf(o.getValue("number").jsonPrimitive.int, o.text("name"), o.text("href"), o.text("volume"))
                }
        }
    }

    @Test
    fun `resources are read by zip path and hrefs are resolved`() {
        EpubBook.open(File(root, "epub3-nav.epub")).use { book ->
            String(book.read("EPUB/text/v1c1.xhtml#frag")!!).contains("Salt") shouldBe true
            (book.read("EPUB/images/map.png") != null) shouldBe true
            book.read("EPUB/nope.xhtml") shouldBe null
        }
        EpubBook.resolve("EPUB/text/a.xhtml", "../images/m%C3%A4p%20x.png#f") shouldBe "EPUB/images/mäp x.png#f"
        EpubBook.resolve("EPUB/package.opf", "/abs/../x.xhtml") shouldBe "x.xhtml"
        EpubBook.resolve("a/b.xhtml", "#top") shouldBe "a/b.xhtml#top"
    }

    @Test
    fun `sha256 url matches the fixture`() {
        EpubBook.sha256Url(File(root, "epub2-ncx.epub")) shouldBe
            "sha256:d9cb246e72c95cdc369e86d03c25f0f29d2eb26a8bd6868c206392435410eff4"
    }
}
