package mihon.feature.novels.ui

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import eu.kanade.presentation.util.Screen
import mihon.feature.media.ui.search.LocalSearchScope
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopeState

/** The novel search over the library and every installed source, with [query] already run. */
class NovelQueryScreen(private val query: String) : Screen() {

    @Composable
    override fun Content() {
        val state = remember { SearchScopeState(mutableStateOf(SearchScope.NOVELS), mutableStateOf(query)) }
        CompositionLocalProvider(LocalSearchScope provides state) {
            NovelSearchScreen(state)
        }
    }
}
