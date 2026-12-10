package mihon.feature.novels.opds

import io.kotest.matchers.comparables.shouldBeGreaterThanOrEqualTo
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.Test
import java.util.concurrent.CopyOnWriteArrayList
import kotlin.time.Duration.Companion.milliseconds

class GutenbergTest {

    @Test
    fun `numbers come from urls and ids`() {
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/345.opds") shouldBe 345
        Gutenberg.ebookNumber("/ebooks/1342.opds") shouldBe 1342
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/345") shouldBe 345
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/345.epub3.images") shouldBe 345
        Gutenberg.ebookNumber("urn:gutenberg:345:2") shouldBe 345
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/subject/1222.opds") shouldBe null
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/author/190.opds") shouldBe null
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/search.opds/?query=x") shouldBe null
        Gutenberg.ebookNumber("https://www.gutenberg.org/ebooks/12abc") shouldBe null
    }

    @Test
    fun `urls and names`() {
        Gutenberg.searchUrl(" war & peace ") shouldBe
            "https://www.gutenberg.org/ebooks/search.opds/?query=war%20%26%20peace"
        Gutenberg.detailUrl(11) shouldBe "https://www.gutenberg.org/ebooks/11.opds"
        Gutenberg.isSiteUrl("https://www.gutenberg.org/ebooks/search.opds/?start_index=26") shouldBe true
        Gutenberg.isSiteUrl("http://www.gutenberg.org/ebooks/1.opds") shouldBe false
        Gutenberg.isSiteUrl("https://www.gutenberg.org.evil.example/ebooks/1.opds") shouldBe false
        Gutenberg.displayName("Stoker, Bram") shouldBe "Bram Stoker"
        Gutenberg.displayName("Anonymous") shouldBe "Anonymous"
        Gutenberg.displayName("Doe, Jane, Jr.") shouldBe "Doe, Jane, Jr."
    }

    private val list = """<?xml version="1.0" encoding="utf-8"?>
<feed xmlns="http://www.w3.org/2005/Atom" xmlns:opensearch="http://a9.com/-/spec/opensearch/1.1/">
<id>http://www.gutenberg.org/ebooks/search.opds/</id>
<title>All Books</title>
<link rel="search" type="application/opensearchdescription+xml" href="https://www.gutenberg.org/catalog/osd-books.xml"/>
<link rel="next" type="application/atom+xml;profile=opds-catalog" href="/ebooks/search.opds/?start_index=26"/>
<entry>
<id>https://www.gutenberg.org/ebooks/subjects/search.opds/?query=lamp</id>
<title>Subjects</title>
<content type="text">One subject heading matches your search.</content>
<link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/subjects/search.opds/?query=lamp"/>
</entry>
<entry>
<id>https://www.gutenberg.org/ebooks/1001.opds</id>
<title>The Lamp at Dusk</title>
<content type="text">Tanaka, Mira</content>
<link type="application/atom+xml;profile=opds-catalog" rel="subsection" href="/ebooks/1001.opds"/>
<link type="image/png" rel="http://opds-spec.org/image/thumbnail" href="data:image/png;base64,AAAA"/>
</entry>
</feed>"""

    @Test
    fun `list pages give their books`() {
        val feed = Opds.parseFeed(list, "https://www.gutenberg.org/ebooks/search.opds/")
        Gutenberg.entries(feed) shouldBe listOf(Gutenberg.Entry(1001, "The Lamp at Dusk", "Mira Tanaka"))
        feed.next shouldBe "https://www.gutenberg.org/ebooks/search.opds/?start_index=26"
    }

    @Test
    fun `a book page has its downloads and a summary`() {
        val page = """<feed xmlns="http://www.w3.org/2005/Atom" xmlns:dcterms="http://purl.org/dc/terms/">
<title>The Lamp at Dusk by Mira Tanaka</title>
<entry><title>The Lamp at Dusk</title>
<content type="xhtml"><div xmlns="http://www.w3.org/1999/xhtml"><p>Title: The Lamp at Dusk</p>
<p>Summary: "The Lamp at Dusk" is a short tale. (This is an automatically generated summary.)</p>
<p>Reading Level: Easy to read.</p><p>Author: Tanaka, Mira</p>&nbsp;</div></content>
<id>urn:gutenberg:1001:2</id>
<author><name>Tanaka, Mira</name></author>
<dcterms:language>en</dcterms:language>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" title="EPUB (no images)" href="https://www.gutenberg.org/ebooks/1001.epub.noimages"/>
<link type="application/epub+zip" rel="http://opds-spec.org/acquisition" title="EPUB3" href="https://www.gutenberg.org/ebooks/1001.epub3.images"/>
<link type="application/x-mobipocket-ebook" rel="http://opds-spec.org/acquisition" href="https://www.gutenberg.org/ebooks/1001.kindle.images"/>
<link type="application/atom+xml;profile=opds-catalog" rel="related" href="/ebooks/author/9.opds" title="By Tanaka, Mira"/>
</entry></feed>"""
        val book = Opds.parseFeed(page, Gutenberg.detailUrl(1001)).publications.first()
        Gutenberg.ebookNumber(book.id!!) shouldBe 1001
        book.authors shouldBe listOf("Tanaka, Mira")
        book.language shouldBe "en"
        Opds.pickAcquisition(book.acquisitions)!!.first.href shouldBe
            "https://www.gutenberg.org/ebooks/1001.epub3.images"
        Gutenberg.summaryOf(book.summary!!) shouldBe
            "\"The Lamp at Dusk\" is a short tale. (This is an automatically generated summary.)"
        Gutenberg.summaryOf("no blurb here") shouldBe null
    }

    @Test
    fun `requests run one at a time with the gap between them`() = runBlocking {
        val gapMs = 120L
        val pacer = RequestPacer(gapMs.milliseconds)
        val runs = CopyOnWriteArrayList<Pair<Long, Long>>()
        val started = System.nanoTime()
        List(3) {
            async {
                pacer.run {
                    val begin = System.nanoTime()
                    delay(20)
                    runs += begin to System.nanoTime()
                }
            }
        }.awaitAll()
        runs.size shouldBe 3
        for ((first, second) in runs.sortedBy { it.first }.zipWithNext()) {
            ((second.first - first.second) / 1_000_000) shouldBeGreaterThanOrEqualTo (gapMs - 10)
        }
        ((System.nanoTime() - started) / 1_000_000) shouldBeGreaterThanOrEqualTo 2 * gapMs
    }
}
