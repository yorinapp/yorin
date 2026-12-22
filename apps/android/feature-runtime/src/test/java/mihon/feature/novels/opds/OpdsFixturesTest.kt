package mihon.feature.novels.opds

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.ValueSource
import java.io.File

/** `contracts/fixtures/novels/opds`: every feed against its `expected.json`, as iOS and desktop check it. */
class OpdsFixturesTest {

    private val root: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/opds") }
        .first { it.isDirectory }

    private fun read(name: String) = File(root, name).readText()

    private fun expected(name: String) = Json.parseToJsonElement(read(name)).jsonObject

    private fun String?.json(): JsonElement = this?.let(::JsonPrimitive) ?: JsonNull

    private fun strings(list: List<String>) = JsonArray(list.map(::JsonPrimitive))

    private fun nav(n: OpdsNavLink) = JsonObject(
        mapOf("title" to n.title.json(), "href" to n.href.json(), "summary" to n.summary.json()),
    )

    private fun publication(p: OpdsPublication) = JsonObject(
        mapOf(
            "id" to p.id.json(),
            "title" to p.title.json(),
            "authors" to strings(p.authors),
            "summary" to p.summary.json(),
            "language" to p.language.json(),
            "cover" to p.cover.json(),
            "thumbnail" to p.thumbnail.json(),
            "acquisitions" to JsonArray(
                p.acquisitions.map { JsonObject(mapOf("href" to it.href.json(), "type" to it.type.json())) },
            ),
        ),
    )

    private fun model(f: OpdsFeed) = JsonObject(
        mapOf(
            "title" to f.title.json(),
            "navigation" to JsonArray(f.navigation.map(::nav)),
            "publications" to JsonArray(f.publications.map(::publication)),
            "groups" to JsonArray(
                f.groups.map { g ->
                    JsonObject(
                        mapOf(
                            "title" to g.title.json(),
                            "href" to g.href.json(),
                            "navigation" to JsonArray(g.navigation.map(::nav)),
                            "publications" to JsonArray(g.publications.map(::publication)),
                        ),
                    )
                },
            ),
            "next" to f.next.json(),
            "previous" to f.previous.json(),
            "search" to (
                f.search?.let {
                    JsonObject(mapOf("description" to it.description.json(), "template" to it.template.json()))
                } ?: JsonNull
                ),
        ),
    )

    @ParameterizedTest
    @ValueSource(strings = ["opds1-root", "opds1-new", "opds1-search-results", "opds2-catalog", "opds2-publications"])
    fun `a feed parses to the expected model`(name: String) {
        val expected = expected("$name.expected.json")
        val file = if (File(root, "$name.xml").isFile) "$name.xml" else "$name.json"
        val feed = Opds.parseFeed(read(file), expected["fetchedFrom"]!!.jsonPrimitive.content)
        model(feed) shouldBe expected["feed"]!!.jsonObject
    }

    @Test
    fun `the search description and its expansions`() {
        val expected = expected("opds1-search.expected.json")
        val template = Opds.parseOpenSearch(read("opds1-search.xml"), expected["fetchedFrom"]!!.jsonPrimitive.content)
        template shouldBe expected["template"]!!.jsonPrimitive.content
        for (case in expected["expansions"]!!.jsonArray.map { it.jsonObject }) {
            Opds.expandTemplate(
                case["template"]!!.jsonPrimitive.content,
                case["terms"]!!.jsonPrimitive.content,
                case["page"]!!.jsonPrimitive.int,
            ) shouldBe case["url"]!!.jsonPrimitive.content
        }
    }

    @Test
    fun `urls resolve against the page they came from`() {
        val cases = expected("resolve.json")["cases"]!!.jsonArray.map { it.jsonObject }
        for (case in cases) {
            val resolved = (case["resolved"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
            Opds.resolve(case["base"]!!.jsonPrimitive.content, case["href"]!!.jsonPrimitive.content) shouldBe resolved
        }
    }

    @Test
    fun `basic auth headers`() {
        val cases = expected("basic-auth.json")["cases"]!!.jsonArray.map { it.jsonObject }
        for (case in cases) {
            val header = (case["header"] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content
            Opds.basicAuthHeader(
                case["user"]!!.jsonPrimitive.content,
                case["password"]!!.jsonPrimitive.content,
            ) shouldBe
                header
        }
    }

    @Test
    fun `anything that is not a catalog is refused`() {
        assertThrows<OpdsException.NotAFeed> {
            Opds.parseFeed("<!doctype html><html></html>", "https://books.example/")
        }
        assertThrows<OpdsException.NotAFeed> { Opds.parseFeed("hello", "https://books.example/") }
        assertThrows<OpdsException.NotAFeed> { Opds.parseFeed("<html><body/></html>", "https://books.example/") }
    }

    @Test
    fun `credentials go only to the server's own origin`() {
        val access = OpdsAccess("https://books.example/opds", "reader", "secret")
        (access.headerFor("https://books.example/covers/1.jpg") != null) shouldBe true
        access.headerFor("https://cdn.books.example/covers/1.jpg") shouldBe null
        access.headerFor("http://books.example/covers/1.jpg") shouldBe null
        access.headerFor("https://books.example:8443/covers/1.jpg") shouldBe null
        access.toString().contains("secret") shouldBe false
    }

    @Test
    fun `an epub is preferred and gutenberg's images flavour first`() {
        fun a(href: String, type: String) = OpdsAcquisition(href, type)
        val pick = Opds.pickAcquisition(
            listOf(
                a("https://x/1.pdf", "application/pdf"),
                a("https://x/1.epub.noimages", "application/epub+zip"),
                a("https://x/1.epub3.images", "application/epub+zip"),
                a("https://x/1.kindle.images", "application/x-mobipocket-ebook"),
            ),
        )!!
        pick.first.href shouldBe "https://x/1.epub3.images"
        pick.second shouldBe OpdsBookFormat.EPUB
        Opds.pickAcquisition(listOf(a("https://x/1.pdf", "application/pdf")))!!.second shouldBe OpdsBookFormat.PDF
        Opds.pickAcquisition(listOf(a("https://x/1.kepub", "application/kepub+zip"))) shouldBe null
    }
}
