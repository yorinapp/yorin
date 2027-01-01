package mihon.feature.suggestions

import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import tachiyomi.core.common.preference.Preference
import java.io.Serializable

/** What a tap on a suggestion asks the screen to do. */
sealed interface SuggestionsEvent {
    data class OpenManga(val mangaId: Long) : SuggestionsEvent
    data class OpenMedia(val sourceId: Long, val url: String, val title: String, val cover: String?) : SuggestionsEvent
    data class Search(val query: String) : SuggestionsEvent

    /** The anime search over every media source. */
    data class SearchMedia(val query: String) : SuggestionsEvent

    /** The series' own media source, when its search found no single match. */
    data class BrowseMediaSource(val sourceId: Long) : SuggestionsEvent
    data class BrowseSource(val sourceId: Long, val query: String) : SuggestionsEvent
    data class OpenUrl(val url: String) : SuggestionsEvent
    data object Added : SuggestionsEvent
}

/** The series the anime page's Suggestions are for; the page knows it only as its AniList and MAL ids load. */
data class SuggestionsSeries(
    val title: String,
    val sourceName: String,
    val anilistId: Long? = null,
    val malId: Long? = null,
    val synonyms: List<String> = emptyList(),
) : Serializable

/** What the Suggestions section, the sheet and See all need from a page's view model (manga or anime). */
interface SuggestionsHost {
    val kind: SuggestionKind
    val enabled: Preference<Boolean>
    val fromSourceOn: Preference<Boolean>
    val recommendedOn: Preference<Boolean>
    val expanded: Preference<Boolean>
    val englishTitles: Preference<Boolean>

    /** `source` or `all`: the sheet action chosen last, per mode. */
    val lastAction: Preference<String>
    val source: StateFlow<RowState<SourceCard>>
    val recommended: StateFlow<RowState<RecommendedCard>>
    val info: StateFlow<SuggestionsInfo?>
    val fullSource: StateFlow<SourceFullState>
    val working: MutableStateFlow<Boolean>
    val library: StateFlow<LibraryMarks>
    val eventFlow: Flow<SuggestionsEvent>

    /** Anime pages give the series once the page has it; manga knows it already. */
    fun provide(series: SuggestionsSeries) {}

    fun loadVisible()
    fun retrySource()
    fun retryRecommended()

    /** The full lists' own loads: each page asks only for what it shows. */
    fun loadFullSource()
    fun loadMoreSource()
    fun retryFullSource()
    fun loadRecommendations()
    fun open(card: SourceCard)

    /** Long press on a From <source> card; false when the app can't add this kind of title from here. */
    val canAdd: Boolean get() = true
    fun addToLibrary(card: SourceCard)
    fun openInSource(card: RecommendedCard)
    fun searchAll(card: RecommendedCard)
    fun searchAll(card: SourceCard)
    fun view(card: RecommendedCard, provider: Suggestions.Provider)
    fun toggleExpanded()

    companion object {
        const val ACTION_SOURCE = "source"
        const val ACTION_ALL = "all"
    }
}
