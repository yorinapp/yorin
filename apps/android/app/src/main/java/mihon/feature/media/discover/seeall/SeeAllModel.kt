package mihon.feature.media.discover.seeall

import mihon.feature.media.discover.CatalogFormat
import mihon.feature.media.discover.CatalogQuery
import mihon.feature.media.discover.CatalogSeason
import mihon.feature.media.discover.CatalogSort

/** The list behind the row See all was opened from. */
sealed interface SeeAllSource : java.io.Serializable {
    data class AniList(val query: CatalogQuery) : SeeAllSource

    /** An add-on catalog; Cinemeta's own get its sorts and years. */
    data class Catalog(val addonKey: String, val catalogKey: String, val genre: String? = null) : SeeAllSource

    data object TraktRecommendations : SeeAllSource

    /** "Because you watched": AniList's recommendations for one title. */
    data class Because(val anilistId: Int) : SeeAllSource
}

/** What the filter bar is set to. [kind] is the key of the add-on catalog shown, for the type switch. */
data class SeeAllFilters(
    val sort: String = "",
    val kind: String? = null,
    val year: Int? = null,
    val decade: Int? = null,
    val genre: String? = null,
    val season: CatalogSeason? = null,
    val format: CatalogFormat? = null,
) {
    /** Whether Clear has something to clear. */
    val narrowed: Boolean
        get() = year != null || decade != null || genre != null || season != null || format != null

    fun cleared() = copy(year = null, decade = null, genre = null, season = null, format = null)

    fun toQuery(base: CatalogQuery) = base.copy(
        sort = CatalogSort.valueOf(sort),
        year = year,
        decade = decade,
        season = season,
        format = format,
        genre = genre,
    )

    companion object {
        fun of(query: CatalogQuery) = SeeAllFilters(
            sort = query.sort.name,
            year = query.year,
            decade = query.decade,
            genre = query.genre,
            season = query.season,
            format = query.format,
        )
    }
}

/** One filter capsule. [selected] and the option values are what [SeeAllFilters] holds, as text. */
data class SeeAllCapsule(
    val key: Key,
    val selected: String?,
    val options: List<Option>,
    val allowsAny: Boolean = true,
) {
    enum class Key { SORT, KIND, YEAR, SEASON, FORMAT, GENRE }

    /** A null [label] is worded by the screen from [value]. */
    data class Option(val value: String, val label: String? = null)

    companion object {
        /** A decade's value in the Year menu, apart from the single years. */
        const val DECADE_PREFIX = "d"

        fun yearOptions(currentYear: Int, decades: Boolean): List<Option> {
            val menu = SeeAll.yearMenu(currentYear)
            val spans = if (decades) menu.decades.map { Option("$DECADE_PREFIX$it") } else emptyList()
            return spans + menu.years.map { Option(it.toString(), it.toString()) }
        }
    }
}

/** [filters] after [value] was picked in the [key] capsule; [exclusive] rows keep a year or a genre, not both. */
fun SeeAllFilters.picking(
    key: SeeAllCapsule.Key,
    value: String?,
    exclusive: Boolean,
    currentYear: Int,
): SeeAllFilters = when (key) {
    // Cinemeta's year catalog has one order, so asking for top rated leaves the year.
    SeeAllCapsule.Key.SORT -> copy(
        sort = value ?: sort,
        year = year.takeUnless { exclusive && value == "rating" },
    )
    SeeAllCapsule.Key.KIND -> copy(kind = value)
    SeeAllCapsule.Key.YEAR -> {
        val span = value?.takeIf { it.startsWith(SeeAllCapsule.DECADE_PREFIX) }?.drop(1)?.toInt()
        val single = if (span == null) value?.toInt() else null
        copy(
            year = single,
            decade = span,
            genre = genre.takeUnless { exclusive && value != null },
            season = season.takeIf { span == null },
        )
    }
    // AniList's season needs a single year: the current one unless one is set.
    SeeAllCapsule.Key.SEASON -> {
        val picked = value?.let(CatalogSeason::valueOf)
        copy(
            season = picked,
            year = if (picked != null) year ?: currentYear else year,
            decade = decade.takeIf { picked == null },
        )
    }
    SeeAllCapsule.Key.FORMAT -> copy(format = value?.let(CatalogFormat::valueOf))
    SeeAllCapsule.Key.GENRE -> copy(
        genre = value,
        year = year.takeUnless { exclusive && value != null },
    )
}
