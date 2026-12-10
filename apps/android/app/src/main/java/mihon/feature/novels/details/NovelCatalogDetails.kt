package mihon.feature.novels.details

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import mihon.feature.novels.books.BookCatalogs

/**
 * Details from catalogs for a novel's title page (`docs/NOVELS_PLAN.md`, "Details from catalogs"): Open Library and
 * Google Books for books, AniList (format NOVEL) for light and web novels. Pure rules, pinned by
 * `contracts/fixtures/novels/details/`: the auto-match score, the stored link, the cache ages, the cover precedence.
 */
@Serializable
enum class DetailsCatalog(val key: String, val label: String) {
    @SerialName("openlibrary")
    OPEN_LIBRARY("openlibrary", "Open Library"),

    @SerialName("googlebooks")
    GOOGLE_BOOKS("googlebooks", "Google Books"),

    @SerialName("anilist")
    ANILIST("anilist", "AniList"),
    ;

    companion object {
        fun fromKey(key: String): DetailsCatalog? = entries.firstOrNull { it.key == key }

        /** Books (a book file, or a plugin novel tagged book) use the book catalogs, everything else AniList. */
        fun searched(book: Boolean): List<DetailsCatalog> =
            if (book) listOf(OPEN_LIBRARY, GOOGLE_BOOKS) else listOf(ANILIST)
    }
}

@Serializable
data class DetailsSeries(val name: String, val position: Double? = null)

/** What a catalog knows about one work. Search results fill what the search gives; the by-id fetch fills the rest. */
@Serializable
data class CatalogDetails(
    val catalog: DetailsCatalog,
    val id: String,
    val title: String,
    /** Other titles of the work (AniList's romaji, english, native); only used to match. */
    val altTitles: List<String> = emptyList(),
    val authors: List<String> = emptyList(),
    val year: Int? = null,
    val coverUrl: String? = null,
    val description: String? = null,
    val genres: List<String> = emptyList(),
    /** 0 to 5, one decimal. */
    val rating: Double? = null,
    val ratingCount: Long? = null,
    val pages: Long? = null,
    val publisher: String? = null,
    val series: DetailsSeries? = null,
    val isbn: String? = null,
    val linkUrl: String? = null,
)

/** What the page knows about the entry. */
data class DetailsQuery(val title: String, val author: String? = null, val year: Int? = null)

/** The stored link (`novel_external_id`, provider [NovelDetailsRules.LINK_PROVIDER]). */
sealed interface DetailsLink {
    /** No row: nothing was ever matched; the page may auto-match. */
    data object Unset : DetailsLink

    /** `none:manual`: the user unlinked; never auto-match again. */
    data object Unlinked : DetailsLink

    data class Linked(val catalog: DetailsCatalog, val id: String, val manual: Boolean) : DetailsLink
}

object NovelDetailsRules {
    const val LINK_PROVIDER = "details"

    /** A candidate is accepted when its score (0 to 100) reaches this. */
    const val THRESHOLD = 80
    const val TTL_DAYS = 30L
    const val NO_MATCH_TTL_DAYS = 1L
    const val MAX_GENRES = 8
    const val SHORT_DESCRIPTION = 60
    const val MAX_IN_FLIGHT = 2
    const val USER_AGENT = "Yorin (https://yorin.app)"
    private const val DAY_MS = 86_400_000L

    // The stored link

    fun parseLink(value: String?): DetailsLink {
        if (value == null) return DetailsLink.Unset
        if (value == "none:manual") return DetailsLink.Unlinked
        val parts = value.split(':', limit = 3)
        if (parts.size < 3) return DetailsLink.Unset
        val catalog = DetailsCatalog.fromKey(parts[0])
        val mode = parts[2]
        if (catalog == null || parts[1].isEmpty() || (mode != "auto" && mode != "manual")) return DetailsLink.Unset
        return DetailsLink.Linked(catalog, parts[1], mode == "manual")
    }

    fun formatLink(link: DetailsLink): String = when (link) {
        DetailsLink.Unset, DetailsLink.Unlinked -> "none:manual"
        is DetailsLink.Linked -> "${link.catalog.key}:${link.id}:${if (link.manual) "manual" else "auto"}"
    }

    /** What an auto-match may write: only where there is no row. A manual choice or an unlink is never overridden. */
    fun afterAuto(existing: DetailsLink, found: DetailsLink.Linked): DetailsLink? =
        if (existing == DetailsLink.Unset) found.copy(manual = false) else null

    /** A manual choice always wins. */
    fun afterManual(chosen: DetailsLink.Linked): DetailsLink = chosen.copy(manual = true)

    fun afterUnlink(): DetailsLink = DetailsLink.Unlinked

    // Matching

    /** Splits an author field into names: `;`, `&`, ` and `, ` / `. A comma stays ("Last, First"). */
    fun splitAuthors(author: String): List<String> = author
        .replace(" and ", ";")
        .replace(" & ", ";")
        .replace("&", ";")
        .replace(" / ", ";")
        .split(';')
        .map { it.trim() }
        .filter { it.isNotEmpty() }

    private val MARKERS = listOf(
        "summary",
        "study guide",
        "analysis",
        "workbook",
        "companion",
        "omnibus",
        "box set",
        "boxed set",
        "boxset",
        "collection",
        "trivia",
        "cliffsnotes",
        "sparknotes",
        "critical essays",
    )

    private fun volumeWord(word: String) = word in setOf("vol", "volume", "book", "part", "bk", "no")

    private fun volumeNumber(word: String): Long? =
        if (word.isNotEmpty() &&
            word.all { it in '0'..'9' }
        ) {
            word.toLongOrNull()?.takeIf { it <= 4_294_967_295L }
        } else {
            null
        }

    /** The words of a title that matter (main title, no leading article, no volume marker) and its volume number. */
    internal fun titleWords(title: String): Pair<List<String>, Long?> {
        var words = BookCatalogs.normalise(BookCatalogs.mainTitle(title)).split(' ').filter { it.isNotEmpty() }
        var volume: Long? = null
        val n = words.size
        if (n >= 3 && volumeWord(words[n - 2])) {
            volumeNumber(words[n - 1])?.let {
                volume = it
                words = words.take(n - 2)
            }
        } else if (n >= 2) {
            volumeNumber(words[n - 1])?.takeIf { it <= 99 }?.let {
                volume = it
                words = words.take(n - 1)
            }
        }
        if (words.size > 1 && words[0] in setOf("the", "a", "an")) words = words.drop(1)
        return words to volume
    }

    /** 0 to 100: how much two titles are the same work. */
    internal fun titlePoints(query: String, candidate: String): Int {
        val (a, va) = titleWords(query)
        val (b, vb) = titleWords(candidate)
        if (a.isEmpty() || b.isEmpty()) return 0
        if (va != null && vb != null && va != vb) return 0
        val (short, long) = if (a.size <= b.size) a to b else b to a
        val base = if (a == b) {
            100
        } else if (long.windowed(short.size).any { it == short }) {
            95 * short.size / long.size
        } else {
            val shared = a.count { it in b }
            val union = a.size + b.size - shared
            60 * shared / union
        }
        return if ((va != null) != (vb != null)) base * 90 / 100 else base
    }

    /** Surnames of "Last, First" and "First Last" names alike. */
    internal fun surnames(authors: List<String>): List<String> = authors.flatMap { name ->
        val surname = if (',' in name) name.substringBefore(',') else name.substringAfterLast(' ')
        BookCatalogs.normalise(surname).split(' ').filter { it.isNotEmpty() }
    }.filter { it.length > 1 }

    /**
     * The score of one candidate, 0 to 100 (integers, so every platform gets the same number):
     * `(60 title + 30 author + 10 year) / 100`, minus 50 for a candidate whose title carries a marker such as
     * "study guide" or "omnibus" that the entry's title does not.
     */
    fun score(query: DetailsQuery, candidate: CatalogDetails): Int {
        val title = (listOf(candidate.title) + candidate.altTitles).maxOf { titlePoints(query.title, it) }
        val wanted = surnames(query.author?.let(::splitAuthors).orEmpty())
        val got = surnames(candidate.authors)
        val author = when {
            wanted.isEmpty() || got.isEmpty() -> 50
            wanted.any { it in got } -> 100
            else -> 0
        }
        val year = if (query.year != null && candidate.year != null &&
            kotlin.math.abs(query.year - candidate.year) <= 1
        ) {
            100
        } else {
            50
        }
        var points = (60 * title + 30 * author + 10 * year) / 100
        val queryText = BookCatalogs.normalise(query.title)
        val candidateText = BookCatalogs.normalise(candidate.title)
        if (MARKERS.any { it in candidateText && it !in queryText }) points = maxOf(0, points - 50)
        return points
    }

    /** The best candidate at or above [THRESHOLD] (the first of equal scores). */
    fun bestMatch(query: DetailsQuery, candidates: List<CatalogDetails>): CatalogDetails? {
        var best: CatalogDetails? = null
        var bestScore = -1
        for (candidate in candidates) {
            val s = score(query, candidate)
            if (s >= THRESHOLD && s > bestScore) {
                best = candidate
                bestScore = s
            }
        }
        return best
    }

    // The cache

    enum class Freshness { FRESH, STALE, MISSING }

    /** [entryDetails] is null for a remembered "no match"; [hasEntry] false when nothing is cached. */
    fun freshness(
        hasEntry: Boolean,
        entryDetails: CatalogDetails?,
        fetchedAt: Long,
        link: DetailsLink,
        now: Long,
    ): Freshness {
        if (!hasEntry) return Freshness.MISSING
        val age = now - fetchedAt
        return when {
            link is DetailsLink.Linked && entryDetails != null &&
                entryDetails.catalog == link.catalog && entryDetails.id == link.id ->
                if (age < TTL_DAYS * DAY_MS) Freshness.FRESH else Freshness.STALE
            link == DetailsLink.Unset && entryDetails == null && age < NO_MATCH_TTL_DAYS * DAY_MS -> Freshness.FRESH
            else -> Freshness.MISSING
        }
    }

    /** Looked-up covers (hits and misses) are kept for [TTL_DAYS] days. */
    fun coverFresh(fetchedAt: Long, now: Long): Boolean = now - fetchedAt < TTL_DAYS * DAY_MS

    // Which cover is shown

    enum class EntryCover { OK, MISSING, FAILED }

    enum class CatalogCoverState { MATCH, MATCH_FAILED, NONE, PENDING }

    enum class CoverShown { ENTRY, CATALOG, PLACEHOLDER }

    /**
     * Which cover a novel shows (`cover-cases.json`). Source (default): the plugin's, the catalog's only when the
     * plugin's is missing or failed to load. Catalog first: the matched catalog cover, else the plugin's.
     */
    fun pickCover(catalogFirst: Boolean, entry: EntryCover, catalog: CatalogCoverState): CoverShown {
        if (catalogFirst) {
            if (catalog == CatalogCoverState.MATCH) return CoverShown.CATALOG
            return if (entry == EntryCover.OK) CoverShown.ENTRY else CoverShown.PLACEHOLDER
        }
        if (entry == EntryCover.OK) return CoverShown.ENTRY
        return if (catalog == CatalogCoverState.MATCH) CoverShown.CATALOG else CoverShown.PLACEHOLDER
    }
}
