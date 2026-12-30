package mihon.feature.suggestions

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import tachiyomi.core.common.preference.PreferenceStore
import kotlin.time.Clock

/** The Suggestions section's network and cache, one per app. */
@Inject
@SingleIn(AppScope::class)
class SuggestionsService(networkHelper: NetworkHelper, preferenceStore: PreferenceStore, private val json: Json) {
    private val cache: SuggestionsCache = PreferenceSuggestionsCache(preferenceStore, json)
    private val now = { Clock.System.now().epochSeconds }

    val recommended = RecommendedLoader(NetworkSuggestionsRemote(networkHelper), cache, now, json)

    fun sourceRow(search: suspend (query: String, filtered: Boolean) -> List<SourceHit>) =
        SourceRowLoader(cache, now, json, search)
}
