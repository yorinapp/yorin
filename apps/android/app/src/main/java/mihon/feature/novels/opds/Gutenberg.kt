package mihon.feature.novels.opds

import kotlinx.coroutines.delay
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import kotlin.time.Duration
import kotlin.time.Duration.Companion.seconds
import kotlin.time.TimeMark
import kotlin.time.TimeSource

/**
 * Project Gutenberg as a built-in source (`md5("novel/gutenberg")`, entry url = the ebook number).
 *
 * Its OPDS 2 feed is for testing only (gutenberg.org/ebooks/offline_catalogs.html, checked 2026-12-07), so this reads
 * the public OPDS 1 catalog at `/ebooks/search.opds/`, as desktop does. A list page has one navigation entry per book
 * (`/ebooks/<n>.opds`, its author as the summary); a book's own page has the acquisition links.
 */
object Gutenberg {
    const val HOST = "www.gutenberg.org"
    const val CATALOG = "https://www.gutenberg.org/ebooks/search.opds/"

    /** The pause the robot policy asks for between two requests. */
    val GAP: Duration = 2.seconds

    const val USER_AGENT = "Yorin (https://yorin.app)"

    fun popularUrl() = "$CATALOG?sort_order=downloads"

    fun searchUrl(query: String) = "$CATALOG?query=${Opds.encodeComponent(query.trim())}"

    fun detailUrl(number: Long) = "https://$HOST/ebooks/$number.opds"

    fun coverUrl(number: Long) = "https://$HOST/cache/epub/$number/pg$number.cover.medium.jpg"

    fun thumbnailUrl(number: Long) = "https://$HOST/cache/epub/$number/pg$number.cover.small.jpg"

    /** Whether [url] is a page of the site: the only place a next-page link or a download may point to. */
    fun isSiteUrl(url: String): Boolean = url.toHttpUrlOrNull()?.let { it.isHttps && it.host == HOST } == true

    /**
     * The ebook number in `https://www.gutenberg.org/ebooks/345`, `/ebooks/345.opds`, `/ebooks/345.epub3.images` or an
     * id like `urn:gutenberg:345:2`. Subject, author and search pages (`/ebooks/subject/1222.opds`) have none.
     */
    fun ebookNumber(text: String): Long? {
        if (text.startsWith(
                "urn:gutenberg:",
            )
        ) {
            return text.removePrefix("urn:gutenberg:").substringBefore(':').toLongOrNull()
        }
        val path = text.toHttpUrlOrNull()?.encodedPath ?: text.substringBefore('?').substringBefore('#')
        val rest = path.removePrefix("/ebooks/").takeIf { it != path } ?: return null
        val digits = rest.takeWhile { it in '0'..'9' }
        val tail = rest.drop(digits.length)
        return digits.takeIf { it.isNotEmpty() && (tail.isEmpty() || tail.startsWith('.')) }?.toLongOrNull()
    }

    /** A book in a list page. */
    data class Entry(val number: Long, val title: String, val author: String?) : java.io.Serializable

    /** The books of a list page, in order (its navigation entries that point at one book). */
    fun entries(feed: OpdsFeed): List<Entry> = feed.navigation
        .filter { it.href.toHttpUrlOrNull()?.host == HOST }
        .mapNotNull { n ->
            Entry(
                ebookNumber(n.href) ?: return@mapNotNull null,
                n.title,
                n.summary?.let(::displayName)?.takeIf { it.isNotEmpty() },
            )
        }

    /** "Stoker, Bram" as "Bram Stoker" (one comma only; anything else as it is). */
    fun displayName(name: String): String {
        val trimmed = name.trim()
        val last = trimmed.substringBefore(',', "")
        val first = trimmed.substringAfter(',', "")
        return if (',' in trimmed && ',' !in first && first.isNotBlank()) "${first.trim()} ${last.trim()}" else trimmed
    }

    /**
     * The blurb of a book page: the text after "Summary:" up to the next field. The page's `content` is the whole
     * catalog record, flattened; null when it has no summary.
     */
    fun summaryOf(content: String): String? {
        if ("Summary:" !in content) return null
        val after = content.substringAfter("Summary:")
        val end = listOf("Reading Level:", "Author:", "EBook No.:", "Credits:")
            .mapNotNull { after.indexOf(it).takeIf { i -> i >= 0 } }
            .minOrNull() ?: after.length
        return after.substring(0, end).trim().ifEmpty { null }
    }
}

/**
 * Runs a site's requests one at a time with [gap] between the end of one and the start of the next (Project Gutenberg's
 * robot policy).
 */
class RequestPacer(private val gap: Duration = Gutenberg.GAP) {
    private val lock = Mutex()
    private var last: TimeMark? = null

    suspend fun <T> run(request: suspend () -> T): T = lock.withLock {
        last?.let { mark ->
            val wait = gap - mark.elapsedNow()
            if (wait.isPositive()) delay(wait)
        }
        try {
            request()
        } finally {
            last = TimeSource.Monotonic.markNow()
        }
    }
}
