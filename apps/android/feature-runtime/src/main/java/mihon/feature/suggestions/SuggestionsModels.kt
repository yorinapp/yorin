package mihon.feature.suggestions

import kotlinx.serialization.Serializable

/** What the series page's Suggestions show: manga or anime (they differ in the AniList type and the Jikan path). */
enum class SuggestionKind(val key: String, val anilistType: String, val jikanPath: String) {
    MANGA("manga", "MANGA", "manga"),
    ANIME("anime", "ANIME", "anime"),
}

/** One card of the From <source> row. [inLibrary] is added when shown, so a cached row follows the library. */
@Serializable
data class SourceCard(val url: String, val title: String, val cover: String?, val hits: Int = 1)

/** One card of the Recommended row; [ids] and [providers] use [Suggestions.Provider.key]. */
@Serializable
data class RecommendedCard(
    val title: String,
    val cover: String?,
    val providers: List<String>,
    val ids: Map<String, Int>,
    val malId: Int?,
    val score: Int,
    /** AniList's English title when it differs from [title]; shown instead when English titles are on. */
    val englishTitle: String? = null,
) {
    fun displayTitle(english: Boolean): String = if (english) englishTitle ?: title else title

    val providerList: List<Suggestions.Provider>
        get() = providers.mapNotNull { key -> Suggestions.Provider.entries.firstOrNull { it.key == key } }
}

/** Where one row of the section is. */
sealed interface RowState<out T> {
    /** Not asked for yet: the section is collapsed or off screen. */
    data object Idle : RowState<Nothing>
    data object Loading : RowState<Nothing>
    data class Loaded<T>(val items: List<T>, val failed: List<Suggestions.Provider> = emptyList()) : RowState<T>

    /** Answered with nothing; the row says why in one line. */
    data object Empty : RowState<Nothing>

    /** Offline or every provider failed; the row shows Retry. */
    data object Failed : RowState<Nothing>
}

/** The web page of a recommendation on a provider, or null without its id. */
fun RecommendedCard.providerUrl(provider: Suggestions.Provider, kind: SuggestionKind): String? {
    val id = ids[provider.key] ?: return null
    return when (provider) {
        Suggestions.Provider.ANILIST -> "https://anilist.co/${kind.key}/$id"
        Suggestions.Provider.MANGAUPDATES -> "https://www.mangaupdates.com/series.html?id=$id"
        Suggestions.Provider.MYANIMELIST -> "https://myanimelist.net/${kind.key}/$id"
    }
}
