package mihon.feature.media.ui

import dev.icerock.moko.resources.StringResource
import mihon.feature.library.CategoryLayout
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.preference.getEnum
import tachiyomi.i18n.MR

/** How the Anime and Movies & TV libraries lay out their titles; the same four choices as the manga library. */
enum class MediaDisplayMode(val title: StringResource) {
    COMPACT_GRID(MR.strings.action_display_grid),
    COMFORTABLE_GRID(MR.strings.action_display_comfortable_grid),
    COVER_ONLY_GRID(MR.strings.action_display_cover_only_grid),
    LIST(MR.strings.action_display_list),
}

/**
 * One media mode's library display options (Anime and Movies & TV each keep their own). A mode that never changed
 * an option starts from the old app-wide value in [legacy], so nothing moves for people who change nothing.
 */
class MediaLibraryDisplayPrefs(store: PreferenceStore, mode: MediaMode, legacy: MediaPreferences) {

    private val suffix = mode.name

    val sort: Preference<MediaLibrarySort> =
        store.getEnum("pref_media_library_sort_$suffix", legacy.librarySort.get())

    /** Whether the order is flipped from its natural one (A to Z, most recent first, most first). */
    val descending: Preference<Boolean> =
        store.getBoolean("pref_media_library_sort_desc_$suffix", legacy.librarySortDescending.get())

    val showContinue: Preference<Boolean> =
        store.getBoolean("pref_media_library_continue_$suffix", legacy.libraryShowContinue.get())

    /** The old "Group anime seasons"; only Anime offers it. */
    val groupSeasons: Preference<Boolean> =
        store.getBoolean("pref_media_library_group_seasons_$suffix", legacy.libraryGroupSeasons.get())

    val displayMode: Preference<MediaDisplayMode> =
        store.getEnum("pref_media_library_display_$suffix", MediaDisplayMode.COMFORTABLE_GRID)

    /** Items per row in portrait and landscape; 0 is automatic, as in the manga library. */
    val portraitColumns: Preference<Int> = store.getInt("pref_media_library_columns_portrait_$suffix", 0)

    val landscapeColumns: Preference<Int> = store.getInt("pref_media_library_columns_landscape_$suffix", 0)

    /** Tabs or Sections; Title only is a manga layout and not offered here. */
    val categoryLayout: Preference<CategoryLayout> =
        store.getEnum("pref_media_library_category_layout_$suffix", CategoryLayout.Tabs)

    val showTabs: Preference<Boolean> = store.getBoolean("pref_media_library_tabs_$suffix", true)

    /** The old "Show counts": the number of titles beside each category. */
    val showNumberOfItems: Preference<Boolean> =
        store.getBoolean("pref_media_library_counts_$suffix", legacy.libraryShowCounts.get())

    /** The new-episodes count on a poster, which is what the library has always shown there. */
    val unwatchedBadge: Preference<Boolean> = store.getBoolean("pref_media_library_badge_unwatched_$suffix", true)

    val downloadBadge: Preference<Boolean> = store.getBoolean("pref_media_library_badge_downloads_$suffix", false)

    val languageBadge: Preference<Boolean> = store.getBoolean("pref_media_library_badge_language_$suffix", false)
}
