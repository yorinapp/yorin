package mihon.feature.media.stremio

/**
 * Titles from CloudStream extensions, served by the Yorin engine as Stremio add-ons, have ids like
 * `cs3:<ext>:<base64url>` that only the engine understands. Other add-ons and plugins are asked by the IMDb or TMDB id
 * the engine's meta carries (`imdb_id`, `moviedb_id`), or one found by name and year.
 */
object EngineTitleIds {
    const val PREFIX = "cs3:"

    fun isEngineId(id: String) = id.startsWith(PREFIX)

    /** The ids other providers use; at least one is set. */
    data class Ids(val imdb: String?, val tmdb: String?)

    /** The `imdb` and `tmdb` external ids a title was saved with, when they look valid; null when it has neither. */
    fun known(externalIds: Map<String, String>): Ids? {
        val imdb = externalIds["imdb"]?.trim()?.takeIf {
            it.length > 2 && it.startsWith("tt") &&
                it.drop(2).all(Char::isDigit)
        }
        val tmdb = externalIds["tmdb"]?.trim()?.takeIf { it.isNotEmpty() && it.all(Char::isDigit) }
        return if (imdb == null && tmdb == null) null else Ids(imdb, tmdb)
    }

    /** The Stremio ref other add-ons are asked by: `movie/tt…` or `series/tt…:S:E`; null without an IMDb id. */
    fun ref(ids: Ids?, movie: Boolean, season: Int, episode: Int): StremioRef? {
        val imdb = ids?.imdb ?: return null
        return if (movie) {
            StremioRef(
                "movie",
                imdb,
            )
        } else {
            StremioRef("series", "$imdb:${season.coerceAtLeast(1)}:${episode.coerceAtLeast(1)}")
        }
    }
}
