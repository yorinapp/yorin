package mihon.feature.media.ui

import io.kotest.matchers.shouldBe
import io.kotest.matchers.shouldNotBe
import mihon.feature.library.CategoryLayout
import org.junit.jupiter.api.Test
import tachiyomi.core.common.preference.InMemoryPreferenceStore
import tachiyomi.core.common.preference.InMemoryPreferenceStore.InMemoryPreference

class MediaLibraryDisplayPrefsTest {

    private fun prefs(
        vararg stored: InMemoryPreference<*>,
        mode: MediaMode = MediaMode.ANIME,
    ): MediaLibraryDisplayPrefs {
        val store = InMemoryPreferenceStore(sequenceOf(*stored))
        return MediaPreferences(store).libraryDisplay(mode)
    }

    @Test
    fun `untouched settings keep today's library look`() {
        val display = prefs()
        display.sort.get() shouldBe MediaLibrarySort.TITLE
        display.descending.get() shouldBe false
        display.showContinue.get() shouldBe true
        display.showNumberOfItems.get() shouldBe true
        display.groupSeasons.get() shouldBe false
        display.displayMode.get() shouldBe MediaDisplayMode.COMFORTABLE_GRID
        display.portraitColumns.get() shouldBe 0
        display.landscapeColumns.get() shouldBe 0
        display.categoryLayout.get() shouldBe CategoryLayout.Tabs
        display.showTabs.get() shouldBe true
        display.unwatchedBadge.get() shouldBe true
        display.downloadBadge.get() shouldBe false
        display.languageBadge.get() shouldBe false
    }

    @Test
    fun `the old app-wide values are the starting value of both modes`() {
        val old = arrayOf(
            InMemoryPreference("pref_media_library_sort", MediaLibrarySort.DATE_ADDED, MediaLibrarySort.TITLE),
            InMemoryPreference("pref_media_library_sort_desc", true, false),
            InMemoryPreference("pref_media_library_counts", false, true),
            InMemoryPreference("pref_media_library_continue", false, true),
            InMemoryPreference("pref_media_library_group_seasons", true, false),
        )
        MediaMode.entries.filter { it.isMedia }.forEach { mode ->
            val display = prefs(*old, mode = mode)
            display.sort.get() shouldBe MediaLibrarySort.DATE_ADDED
            display.descending.get() shouldBe true
            display.showNumberOfItems.get() shouldBe false
            display.showContinue.get() shouldBe false
            display.groupSeasons.get() shouldBe true
        }
    }

    @Test
    fun `a mode's own value wins over the old one`() {
        val display = prefs(
            InMemoryPreference("pref_media_library_counts", false, true),
            InMemoryPreference("pref_media_library_counts_ANIME", true, true),
        )
        display.showNumberOfItems.get() shouldBe true
    }

    @Test
    fun `anime and movies keep separate keys`() {
        val anime = prefs(mode = MediaMode.ANIME)
        val movies = prefs(mode = MediaMode.MOVIES_TV)
        listOf(
            anime.sort to movies.sort,
            anime.displayMode to movies.displayMode,
            anime.portraitColumns to movies.portraitColumns,
            anime.landscapeColumns to movies.landscapeColumns,
            anime.categoryLayout to movies.categoryLayout,
            anime.showTabs to movies.showTabs,
            anime.downloadBadge to movies.downloadBadge,
        ).forEach { (a, m) -> a.key() shouldNotBe m.key() }
        anime.sort.key() shouldBe "pref_media_library_sort_ANIME"
        movies.sort.key() shouldBe "pref_media_library_sort_MOVIES_TV"
    }
}
