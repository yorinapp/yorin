package mihon.feature.suggestions

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import eu.kanade.presentation.util.Screen
import mihon.feature.media.ui.search.LocalSearchScope
import mihon.feature.media.ui.search.MediaSearchScreen
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopeState

/** The anime search over the library, AniList and every installed media source, with [query] already run. */
class AnimeQueryScreen(private val query: String) : Screen() {

    @Composable
    override fun Content() {
        val state = remember { SearchScopeState(mutableStateOf(SearchScope.ANIME), mutableStateOf(query)) }
        CompositionLocalProvider(LocalSearchScope provides state) {
            MediaSearchScreen(state)
        }
    }
}
