package mihon.feature.novels.details

import java.util.Locale

/** The texts of the Details block; the page supplies string resources, the fixtures the English ones. */
interface DetailsWords {
    fun label(kind: DetailsRowKind): String

    /** `1,203 ratings`. */
    fun ratings(count: Long, formatted: String): String

    /** `Book 2 of Wayfarers`. */
    fun seriesAt(position: String, name: String): String

    /** `Wayfarers series`. */
    fun seriesOnly(name: String): String

    /** `From Open Library`. */
    fun from(catalog: String): String
}

enum class DetailsRowKind { RATING, PAGES, FIRST_PUBLISHED, PUBLISHER, SERIES, ISBN }

object EnglishDetailsWords : DetailsWords {
    override fun label(kind: DetailsRowKind) = when (kind) {
        DetailsRowKind.RATING -> "Rating"
        DetailsRowKind.PAGES -> "Pages"
        DetailsRowKind.FIRST_PUBLISHED -> "First published"
        DetailsRowKind.PUBLISHER -> "Publisher"
        DetailsRowKind.SERIES -> "Series"
        DetailsRowKind.ISBN -> "ISBN"
    }

    override fun ratings(count: Long, formatted: String) = if (count ==
        1L
    ) {
        "$formatted rating"
    } else {
        "$formatted ratings"
    }
    override fun seriesAt(position: String, name: String) = "Book $position of $name"
    override fun seriesOnly(name: String) = "$name series"
    override fun from(catalog: String) = "From $catalog"
}

data class DetailsRow(val kind: DetailsRowKind, val label: String, val value: String)

data class EntryFields(val description: String?, val genres: List<String>, val coverUrl: String?)

enum class FieldFrom { ENTRY, CATALOG }

data class MergedDetails(
    val description: String?,
    val descriptionFrom: FieldFrom?,
    val genres: List<String>,
    val genresFrom: FieldFrom?,
    val coverUrl: String?,
    val coverFrom: FieldFrom?,
    /** Shown when the entry's cover fails to load. */
    val coverFallback: String?,
    val rows: List<DetailsRow>,
    val stars: Stars?,
    val source: String?,
    val sourceUrl: String?,
)

data class Stars(val full: Int, val half: Boolean)

/** How the title page fills gaps from the catalog without overwriting the entry (`details/fill-cases.json`). */
object NovelDetailsFill {

    /** The rating rounded to the nearest half star. */
    fun starsOf(rating: Double?): Stars? {
        if (rating == null || !(rating > 0)) return null
        val halves = Math.floor(minOf(5.0, rating) * 2 + 0.5).toInt()
        return Stars(halves / 2, halves % 2 == 1)
    }

    private fun count(n: Long) = String.format(Locale.US, "%,d", n)

    private fun number(x: Double) = if (x == Math.floor(x) && x < 1e15) x.toLong().toString() else x.toString()

    fun seriesLine(series: DetailsSeries, words: DetailsWords): String =
        series.position?.let { words.seriesAt(number(it), series.name) } ?: words.seriesOnly(series.name)

    fun rows(d: CatalogDetails, words: DetailsWords): List<DetailsRow> = buildList {
        fun row(kind: DetailsRowKind, value: String) = add(DetailsRow(kind, words.label(kind), value))
        if (d.rating != null && d.rating > 0) {
            val n = d.ratingCount?.takeIf { it > 0 }
            val tail = n?.let { " · " + words.ratings(it, count(it)) }.orEmpty()
            row(DetailsRowKind.RATING, String.format(Locale.US, "%.1f", d.rating) + tail)
        }
        d.pages?.takeIf { it != 0L }?.let { row(DetailsRowKind.PAGES, it.toString()) }
        d.year?.takeIf { it != 0 }?.let { row(DetailsRowKind.FIRST_PUBLISHED, it.toString()) }
        d.publisher?.takeIf { it.isNotEmpty() }?.let { row(DetailsRowKind.PUBLISHER, it) }
        d.series?.let { row(DetailsRowKind.SERIES, seriesLine(it, words)) }
        d.isbn?.takeIf { it.isNotEmpty() }?.let { row(DetailsRowKind.ISBN, it) }
    }

    fun merge(entry: EntryFields, d: CatalogDetails?, words: DetailsWords = EnglishDetailsWords): MergedDetails {
        val own = entry.description?.trim().orEmpty()
        val theirs = d?.description?.trim().orEmpty()
        var description = own.ifEmpty { null }
        var descriptionFrom = if (own.isNotEmpty()) FieldFrom.ENTRY else null
        if (theirs.isNotEmpty() && own.length < NovelDetailsRules.SHORT_DESCRIPTION && theirs.length > own.length) {
            description = theirs
            descriptionFrom = FieldFrom.CATALOG
        }
        val hasGenres = entry.genres.isNotEmpty()
        val genres = if (hasGenres) entry.genres else d?.genres.orEmpty().take(NovelDetailsRules.MAX_GENRES)
        val cover = entry.coverUrl?.takeIf { it.isNotEmpty() }
        val theirCover = d?.coverUrl?.takeIf { it.isNotEmpty() }
        return MergedDetails(
            description = description,
            descriptionFrom = descriptionFrom,
            genres = genres,
            genresFrom = if (genres.isEmpty()) {
                null
            } else if (hasGenres) {
                FieldFrom.ENTRY
            } else {
                FieldFrom.CATALOG
            },
            coverUrl = cover ?: theirCover,
            coverFrom = if (cover != null) {
                FieldFrom.ENTRY
            } else if (theirCover != null) {
                FieldFrom.CATALOG
            } else {
                null
            },
            coverFallback = if (cover != null) theirCover else null,
            rows = d?.let { rows(it, words) }.orEmpty(),
            stars = d?.let { starsOf(it.rating) },
            source = d?.let { words.from(it.catalog.label) },
            sourceUrl = d?.linkUrl,
        )
    }
}
