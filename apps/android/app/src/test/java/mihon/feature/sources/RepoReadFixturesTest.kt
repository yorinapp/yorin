package mihon.feature.sources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.hosts.ShosetsuChecksum
import mihon.feature.hosts.ShosetsuRequires
import mihon.feature.jssources.ShimFormat
import mihon.feature.jssources.ShimRepoReader
import mihon.feature.media.seanime.SeanimeRows
import okhttp3.HttpUrl.Companion.toHttpUrl
import org.junit.jupiter.api.Test
import java.io.File

/** `contracts/fixtures/sources/repo-read-cases.json`. */
class RepoReadFixturesTest {

    private val spec = Json.parseToJsonElement(
        File(System.getProperty("yorin.sourcesFixtures")!!, "repo-read-cases.json").readText(),
    ).jsonObject

    private fun rows(key: String) = spec[key]!!.jsonArray.map { it.jsonObject }

    private fun JsonArray.strings() = map { it.jsonPrimitive.content }

    @Test
    fun `Paperback code files and trackers`() {
        for (row in rows("paperback")) {
            withClue(row["name"]!!.jsonPrimitive.content) {
                val repo = ShimRepoReader.read(
                    ShimFormat.PAPERBACK,
                    row["url"]!!.jsonPrimitive.content,
                    row["body"].toString(),
                )
                val expect = row["expect"]!!.jsonArray.map { it.jsonObject }
                repo.entries.map { Triple(it.id, it.codeUrl, it.unsupported == null) } shouldBe expect.map {
                    Triple(
                        it["id"]!!.jsonPrimitive.content,
                        it["code"]!!.jsonPrimitive.content,
                        it["supported"]!!.jsonPrimitive.boolean,
                    )
                }
            }
        }
    }

    @Test
    fun `a mixed rating is not NSFW`() {
        for (row in rows("ratings")) {
            withClue(row["name"]!!.jsonPrimitive.content) {
                val format = ShimFormat.of(row["format"]!!.jsonPrimitive.content)!!
                val repo = ShimRepoReader.read(format, row["url"]!!.jsonPrimitive.content, row["body"].toString())
                repo.entries.map { it.nsfw } shouldBe row["expect"]!!.jsonArray.map { it.jsonPrimitive.boolean }
            }
        }
    }

    @Test
    fun `Seanime marketplace rows`() {
        for (row in rows("seanimeLists")) {
            row["body"]!!.jsonArray.map { it.jsonObject }.filter(SeanimeRows::hasAddress)
                .map { it["id"]!!.jsonPrimitive.content } shouldBe row["expect"]!!.jsonArray.strings()
        }
        for (row in rows("seanimeManifests")) {
            withClue(row["name"]!!.jsonPrimitive.content) {
                SeanimeRows.ownManifest(row["item"]!!.jsonObject, row["address"]!!.jsonPrimitive.content) shouldBe
                    row["expect"]!!.jsonPrimitive.contentOrNull
            }
        }
    }

    @Test
    fun `escapes already in an address stay`() {
        for (row in rows("urls")) {
            row["in"]!!.jsonPrimitive.content.toHttpUrl().toString() shouldBe row["out"]!!.jsonPrimitive.content
        }
    }

    @Test
    fun `Shosetsu checksums and requires`() {
        for (row in rows("shosetsuChecksums")) {
            ShosetsuChecksum.matches(
                row["text"]!!.jsonPrimitive.content.toByteArray(),
                row["sum"]!!.jsonPrimitive.content,
            ) shouldBe row["ok"]!!.jsonPrimitive.boolean
        }
        for (row in rows("shosetsuRequires")) {
            ShosetsuRequires.names(row["script"]!!.jsonPrimitive.content) shouldBe row["names"]!!.jsonArray.strings()
        }
    }
}
