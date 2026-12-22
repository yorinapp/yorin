package mihon.feature.media.ui.search

import io.kotest.matchers.shouldBe
import mihon.feature.media.ui.MediaMode
import org.junit.jupiter.api.Test

class SearchScopesTest {

    @Test
    fun `a section's search shows only its types, In your library included`() {
        SearchScopes.sections(SearchScope.MOVIES_TV) shouldBe setOf(SearchSection.MOVIES, SearchSection.TV)
        SearchScopes.sections(SearchScope.ANIME) shouldBe setOf(SearchSection.ANIME)
        SearchScopes.sections(SearchScope.MANGA) shouldBe setOf(SearchSection.MANGA)
        SearchScopes.sections(SearchScope.ALL) shouldBe SearchSection.entries.toSet()
        SearchScopes.sections(SearchScope.NOVELS) shouldBe setOf(SearchSection.NOVELS, SearchSection.BOOKS)
    }

    @Test
    fun `hidden modes drop their sections and scopes`() {
        val hidden = setOf("ANIME")
        SearchScopes.sections(SearchScope.ALL, hidden) shouldBe
            setOf(
                SearchSection.LIBRARY,
                SearchSection.MOVIES,
                SearchSection.TV,
                SearchSection.MANGA,
                SearchSection.NOVELS,
                SearchSection.BOOKS,
            )
        SearchScopes.available(hidden + "NOVELS") shouldBe
            listOf(SearchScope.ALL, SearchScope.MANGA, SearchScope.MOVIES_TV)
    }

    @Test
    fun `without a books renderer a book link falls back to a visible scope and Everything excludes books`() {
        val hidden = SearchScopes.hiddenWith(setOf("MANGA", "ANIME"), mediaEnabled = true, novelsEnabled = false)
        SearchScopes.available(hidden) shouldBe listOf(SearchScope.ALL, SearchScope.MOVIES_TV)
        SearchScopes.initial(MediaMode.NOVELS, null, hidden) shouldBe SearchScope.MOVIES_TV
        SearchScopes.sections(SearchScope.ALL, hidden) shouldBe
            setOf(SearchSection.LIBRARY, SearchSection.MOVIES, SearchSection.TV)
    }

    @Test
    fun `popular rows follow the scope`() {
        SearchScopes.popular(SearchScope.ALL) shouldBe
            listOf(SearchSection.MOVIES, SearchSection.TV, SearchSection.ANIME)
        SearchScopes.popular(SearchScope.MOVIES_TV) shouldBe listOf(SearchSection.MOVIES, SearchSection.TV)
        SearchScopes.popular(SearchScope.ANIME) shouldBe listOf(SearchSection.ANIME)
        SearchScopes.popular(SearchScope.MANGA) shouldBe emptyList()
        SearchScopes.popular(SearchScope.ALL, setOf("MOVIES_TV")) shouldBe listOf(SearchSection.ANIME)
    }

    @Test
    fun `search opens on the current mode's scope, never Everything`() {
        SearchScopes.initial(MediaMode.MANGA, SearchScope.ALL) shouldBe SearchScope.MANGA
        SearchScopes.initial(MediaMode.ANIME, SearchScope.MANGA) shouldBe SearchScope.ANIME
        SearchScopes.initial(MediaMode.MOVIES_TV, null) shouldBe SearchScope.MOVIES_TV
        SearchScopes.initial(MediaMode.NOVELS, null) shouldBe SearchScope.NOVELS
        SearchScopes.initial(null, SearchScope.MANGA) shouldBe SearchScope.MANGA
        SearchScopes.initial(null, SearchScope.ALL) shouldBe SearchScope.MANGA
        SearchScopes.initial(null, null) shouldBe SearchScope.MANGA
    }

    @Test
    fun `a hidden mode's scope falls back to the first scope left`() {
        SearchScopes.initial(MediaMode.ANIME, null, setOf("ANIME")) shouldBe SearchScope.MANGA
        SearchScopes.initial(null, SearchScope.MANGA, setOf("MANGA")) shouldBe SearchScope.ANIME
        SearchScopes.initial(MediaMode.ANIME, null, setOf("MANGA", "ANIME", "MOVIES_TV", "NOVELS")) shouldBe
            SearchScope.ALL
    }

    @Test
    fun `a scope maps back to its section`() {
        SearchScope.entries.forEach { scope ->
            val mode = SearchScopes.mode(scope)
            if (scope == SearchScope.ALL) mode shouldBe null else SearchScopes.default(mode!!) shouldBe scope
        }
    }
}
