package mihon.domain.source.interactor

import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.source.model.SManga
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import java.io.IOException

class SeriesRelinkTest {

    private fun manga(title: String, url: String) = SManga.create().also {
        it.title = title
        it.url = url
    }

    @Test
    fun `a missing page or a missing memo value is a stale link`() {
        SeriesRelink.isStaleLink(HttpException(404)) shouldBe true
        SeriesRelink.isStaleLink(HttpException(410)) shouldBe true
        SeriesRelink.isStaleLink(IOException("x", NullPointerException())) shouldBe true
        SeriesRelink.isStaleLink(NullPointerException("memo")) shouldBe true
    }

    @Test
    fun `a site that is down or refusing is not`() {
        SeriesRelink.isStaleLink(HttpException(500)) shouldBe false
        SeriesRelink.isStaleLink(HttpException(403)) shouldBe false
        SeriesRelink.isStaleLink(IOException("timeout")) shouldBe false
    }

    @Test
    fun `an exact title finds the series, ignoring case and spacing`() {
        val results = listOf(manga("Other Series", "/o"), manga("  the  Example   Series ", "/e"))
        SeriesRelink.match("The Example Series", results)?.url shouldBe "/e"
    }

    @Test
    fun `a similar title is not a match`() {
        SeriesRelink.match("The Example Series", listOf(manga("The Example Series 2", "/e2"))).shouldBeNull()
    }

    @Test
    fun `two different series with the title are not a match, the same one twice is`() {
        SeriesRelink.match("A", listOf(manga("A", "/1"), manga("a", "/2"))).shouldBeNull()
        SeriesRelink.match("A", listOf(manga("A", "/1"), manga("A", "/1")))?.url shouldBe "/1"
    }

    @Test
    fun `a blank title matches nothing`() {
        SeriesRelink.match(" ", listOf(manga("", "/1"))).shouldBeNull()
    }

    @Test
    fun `the author settles several results of the same title`() {
        val results = listOf(manga("A", "/1").also { it.author = "Mia" }, manga("A", "/2").also { it.author = "Joe" })
        SeriesRelink.match("A", results, "joe")?.url shouldBe "/2"
        SeriesRelink.match("A", results).shouldBeNull()
    }

    @Test
    fun `a result by a different author is not the series`() {
        SeriesRelink.match("A", listOf(manga("A", "/1").also { it.author = "Mia" }), "Joe").shouldBeNull()
        SeriesRelink.match("A", listOf(manga("A", "/1")), "Joe")?.url shouldBe "/1"
    }
}
