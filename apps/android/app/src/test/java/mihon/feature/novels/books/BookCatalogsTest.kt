package mihon.feature.novels.books

import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldStartWith
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import mihon.feature.novels.ui.GeneratedCover
import org.junit.jupiter.api.Test

/** The samples are desktop's hand-written ones (`crates/yorin-novel/src/books.rs`); the books are invented. */
class BookCatalogsTest {

    private fun sample(name: String): JsonObject =
        Json.parseToJsonElement(javaClass.getResource("/novels/books/$name")!!.readText()).jsonObject

    private val openLibrary get() = BookCatalogs.parseOpenLibrary(sample("open_library.json"))
    private val google get() = BookCatalogs.parseGoogleBooks(sample("google_books.json"))

    @Test
    fun `open library search and trending parse`() {
        val books = openLibrary
        books.size shouldBe 2
        val b = books[0]
        b.title shouldBe "The Lantern Year: A Novel"
        b.authors shouldBe listOf("Ada Example")
        b.year shouldBe 2011
        b.openLibrary shouldBe "OL100W"
        b.isbn shouldBe "9780123456786"
        b.coverUrl shouldBe "https://covers.openlibrary.org/b/id/555-M.jpg"
        books[1].coverUrl shouldBe null
        BookCatalogs.parseOpenLibrary(sample("open_library_trending.json")).size shouldBe 2
    }

    @Test
    fun `google books parse and use https`() {
        val books = google
        books.size shouldBe 2
        books[0].year shouldBe 2011
        books[0].isbn shouldBe "9780123456786"
        books[0].coverUrl shouldBe "https://books.example/c?id=gb1&zoom=1"
        books[0].google shouldBe "gb1"
        books[1].authors.shouldBeEmpty()
        // A quota error (no items) is an empty list
        BookCatalogs.parseGoogleBooks(sample("google_books_quota.json")).shouldBeEmpty()
    }

    @Test
    fun `urls are encoded and the user agent is generic`() {
        BookCatalogs.openLibrarySearchUrl("the hobbit & more", 20) shouldContain "q=the%20hobbit%20%26%20more&limit=20"
        BookCatalogs.googleBooksUrl("a b", 10) shouldStartWith
            "https://www.googleapis.com/books/v1/volumes?q=a%20b&maxResults=10"
        BookCatalogs.openLibraryTrendingUrl(12) shouldBe "https://openlibrary.org/trending/daily.json?limit=12"
        BookCatalogs.USER_AGENT shouldBe "Yorin (https://yorin.app)"
    }

    @Test
    fun `aniList light novels parse`() {
        val books = AnilistLightNovels.parse(sample("anilist_light_novels.json")["data"]!!.jsonObject)
        books.size shouldBe 1
        books[0].anilist shouldBe "321"
        books[0].title shouldBe "Moon Letters"
        books[0].year shouldBe 2018
        books[0].description shouldBe "Letters to the moon."
        books[0].lightNovel shouldBe true
    }

    @Test
    fun `catalogues merge into one book`() {
        val anilist = listOf(CatalogBook("Moon Letters", anilist = "321", lightNovel = true))
        val merged = BookCatalogs.merge(listOf(openLibrary, google, anilist), 10)
        merged.size shouldBe 3
        val lantern = merged[0]
        lantern.openLibrary shouldBe "OL100W"
        lantern.google shouldBe "gb1"
        lantern.description shouldBe "A year told in lanterns."
        // Interleaved: each catalogue's best first, then the second ones
        merged[1].title shouldBe "Moon Letters"
        merged[1].anilist shouldBe "321"
        merged[1].lightNovel shouldBe true
        BookCatalogs.merge(listOf(openLibrary), 1).size shouldBe 1
    }

    @Test
    fun `external ids are the stored providers`() {
        CatalogBook("T", openLibrary = "OL1W", isbn = "9780123456786", anilist = "9", google = "g")
            .externalIds() shouldBe mapOf("openlibrary" to "OL1W", "isbn" to "9780123456786", "anilist" to "9")
    }

    @Test
    fun `copy queries`() {
        val b = CatalogBook("The Lantern Year: A Novel", authors = listOf("Ada Example"))
        BookCatalogs.copyQuery(b, withAuthor = false) shouldBe "The Lantern Year"
        BookCatalogs.copyQuery(b, withAuthor = true) shouldBe "The Lantern Year Example"
    }

    @Test
    fun `copies match on title and author`() {
        val b = CatalogBook("The Lantern Year", authors = listOf("Ada Example"))
        BookCatalogs.isCopy(b, "The Lantern Year", emptyList()) shouldBe true
        BookCatalogs.isCopy(b, "Lantern Year", emptyList()) shouldBe true
        BookCatalogs.isCopy(b, "The Lantern Year: A Novel", listOf("Example, Ada")) shouldBe true
        // Gutenberg lists "Last, First"
        BookCatalogs.isCopy(b, "Lantern Year", listOf("Example, Ada")) shouldBe true
        // Another author's book of the same name is not it
        BookCatalogs.isCopy(b, "The Lantern Year", listOf("Other, Person")) shouldBe false
        BookCatalogs.isCopy(b, "Lantern Songs", emptyList()) shouldBe false
        // A one-word title must match whole
        val moon = CatalogBook("Moon")
        BookCatalogs.isCopy(moon, "Moon", emptyList()) shouldBe true
        BookCatalogs.isCopy(moon, "Moon over Lanterns", emptyList()) shouldBe false
        // A fuller title that holds the wanted one
        BookCatalogs.isCopy(b, "Tales of the Lantern Year Festival", emptyList()) shouldBe true
    }

    @Test
    fun `generated covers keep their hue and title`() {
        // The same hashes as desktop's titleHue
        GeneratedCover.hue("The Lantern Year") shouldBe 37
        GeneratedCover.hue("Moon") shouldBe 296
        GeneratedCover.hue("進撃の巨人") shouldBe 106
        GeneratedCover.hue("  Moon Letters ") shouldBe 89
        GeneratedCover.hue("") shouldBe 61
        GeneratedCover.title("  a   b \n c ") shouldBe "a b c"
        GeneratedCover.title("x".repeat(80)).length shouldBe 70
    }
}
