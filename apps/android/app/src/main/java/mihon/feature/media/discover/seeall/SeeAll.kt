package mihon.feature.media.discover.seeall

import eu.kanade.tachiyomi.data.track.trakt.TraktRequests
import java.time.LocalDate

/** The rules of the See all page, pinned by `contracts/fixtures/discover/see-all-cases.json`. */
object SeeAll {

    data class Genre(
        val id: String,
        val label: String,
        val trakt: String?,
        val tmdbMovie: Int?,
        val tmdbTv: Int?,
        val cinemeta: String?,
    )

    val GENRES = listOf(
        genre("action", "Action", 28, 10759),
        genre("adventure", "Adventure", 12, 10759),
        genre("animation", "Animation", 16, 16),
        genre("comedy", "Comedy", 35, 35),
        genre("crime", "Crime", 80, 80),
        genre("documentary", "Documentary", 99, 99),
        genre("drama", "Drama", 18, 18),
        genre("family", "Family", 10751, 10751),
        genre("fantasy", "Fantasy", 14, 10765),
        genre("history", "History", 36, null),
        genre("horror", "Horror", 27, null),
        genre("music", "Music", 10402, null, cinemeta = null),
        genre("mystery", "Mystery", 9648, 9648),
        genre("romance", "Romance", 10749, null),
        genre("science-fiction", "Science fiction", 878, 10765, cinemeta = "Sci-Fi"),
        genre("thriller", "Thriller", 53, null),
        genre("war", "War", 10752, 10768),
        genre("western", "Western", 37, 37),
    )

    private fun genre(id: String, label: String, movie: Int, tv: Int?, cinemeta: String? = label) =
        Genre(id, label, id, movie, tv, cinemeta)

    /**
     * The filter capsules of a row. Empty [sorts] or [kinds] means no capsule; [genre] names the source's column in
     * [GENRES]; [exclusive] means a year clears the genre and the other way round; [pageSize] 0: the source decides.
     */
    data class Capabilities(
        val sorts: List<String> = emptyList(),
        val kinds: List<String> = emptyList(),
        val year: Boolean = false,
        val decade: Boolean = false,
        val genre: String? = null,
        val exclusive: Boolean = false,
        val pageSize: Int = 0,
    )

    fun capabilities(source: String, list: String? = null): Capabilities = when (source) {
        "trakt" -> if (list == "recommendations") {
            Capabilities(pageSize = TRAKT_RECOMMENDATIONS)
        } else {
            Capabilities(
                sorts = listOf("trending", "popular", "anticipated"),
                kinds = listOf("movie", "show"),
                year = true,
                decade = true,
                genre = "trakt",
                pageSize = TRAKT_PAGE,
            )
        }
        "tmdb" -> Capabilities(genre = "tmdbMovie", pageSize = 20)
        "cinemeta" -> Capabilities(
            sorts = listOf("popular", "rating"),
            year = true,
            genre = "cinemeta",
            exclusive = true,
        )
        else -> Capabilities()
    }

    data class YearMenu(val decades: List<Int>, val firstYear: Int, val lastYear: Int) {
        val years: IntProgression get() = firstYear downTo lastYear
    }

    fun yearMenu(currentYear: Int) = YearMenu(
        decades = (currentYear / 10 * 10 downTo FIRST_YEAR step 10).toList(),
        firstYear = currentYear + 1,
        lastYear = FIRST_YEAR,
    )

    /** Null when there is no such page. [genre] is an id from [GENRES]. */
    fun traktUrl(
        sort: String,
        kind: String,
        page: Int,
        year: Int? = null,
        decade: Int? = null,
        genre: String? = null,
    ): String? {
        val type = if (kind == "movie") "movies" else "shows"
        if (sort == "recommendations") {
            if (page > 1) return null
            return "${TraktRequests.API}/recommendations/$type?limit=$TRAKT_RECOMMENDATIONS" +
                "&ignore_collected=true&ignore_watchlisted=true&extended=full"
        }
        val years = year?.toString() ?: decade?.let { "$it-${it + 9}" }
        val slug = GENRES.firstOrNull { it.id == genre }?.trakt
        return "${TraktRequests.API}/$type/$sort?page=$page&limit=$TRAKT_PAGE&extended=full" +
            years?.let { "&years=$it" }.orEmpty() +
            slug?.let { "&genres=$it" }.orEmpty()
    }

    /** TMDB's "In cinemas soon": theatrical releases from [today] to 90 days on. `{key}` is the user's TMDB key. */
    fun tmdbUpcomingUrl(today: LocalDate, page: Int, genre: String? = null): String =
        "https://api.themoviedb.org/3/discover/movie?api_key={key}&language=en-US&include_adult=false&page=$page" +
            "&sort_by=popularity.desc&primary_release_date.gte=$today" +
            "&primary_release_date.lte=${today.plusDays(90)}&with_release_type=2%7C3" +
            GENRES.firstOrNull { it.id == genre }?.tmdbMovie?.let { "&with_genres=$it" }.orEmpty()

    /** The Cinemeta catalog that answers a sort or a year. */
    fun cinemetaCatalogId(sort: String, year: Int?): String = when {
        year != null -> "year"
        sort == "rating" -> "imdbRating"
        else -> "top"
    }

    /** [genre] is Cinemeta's own name. Its year catalog takes the year as the genre, so a year wins. */
    fun cinemetaExtra(year: Int?, genre: String?, loaded: Int): List<Pair<String, String>> = listOfNotNull(
        (year?.toString() ?: genre)?.let { "genre" to it },
        loaded.takeIf { it > 0 }?.let { "skip" to it.toString() },
    )

    /** AniList's `startDate_greater` and `startDate_lesser` (YYYYMMDD) for a decade. */
    fun anilistDecade(decade: Int): Pair<Int, Int> = (decade - 1) * 10_000 + 9_999 to (decade + 10) * 10_000

    fun hasMore(pageSize: Int, got: Int, page: Int, totalPages: Int?): Boolean = when {
        got == 0 -> false
        totalPages != null -> page < minOf(totalPages, TMDB_LAST_PAGE)
        pageSize > 0 -> got >= pageSize
        else -> true
    }

    /** [loaded] plus what is new in [page]. */
    fun <T> append(loaded: List<T>, page: List<T>, id: (T) -> Any): List<T> = (loaded + page).distinctBy(id)

    private const val FIRST_YEAR = 1950
    private const val TRAKT_PAGE = 30
    private const val TRAKT_RECOMMENDATIONS = 100
    private const val TMDB_LAST_PAGE = 500
}
