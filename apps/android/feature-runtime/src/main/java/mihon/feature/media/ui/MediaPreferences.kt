package mihon.feature.media.ui

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import mihon.feature.media.ui.search.SearchScope
import shiori.domain.media.model.MediaKind
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.preference.getEnum

/** The app-wide mode picked from the mode chip. Anime is never mixed with Movies & TV. */
enum class MediaMode(val kinds: Set<MediaKind>) {
    MANGA(emptySet()),
    ANIME(setOf(MediaKind.ANIME)),
    MOVIES_TV(setOf(MediaKind.TV, MediaKind.MOVIE)),

    /** Web novels, light novels and books; own tables and screens, behind its own switch. */
    NOVELS(emptySet()),
    ;

    /** An Anime or Movies & TV mode: one backed by the media library. */
    val isMedia: Boolean get() = this == ANIME || this == MOVIES_TV
}

/** The Shows / Movies chip of the Movies & TV library. */
enum class TvFilter { ALL, SHOWS, MOVIES }

object MediaModes {

    /** The modes the user can show or hide: Novels only while its switch is on. */
    fun offered(novelsEnabled: Boolean): List<MediaMode> =
        MediaMode.entries.filter { it != MediaMode.NOVELS || novelsEnabled }

    /**
     * The modes the chip offers; at least one always stays, so hiding everything keeps Manga. The media modes need
     * [mediaEnabled], Novels [novelsEnabled].
     */
    fun visible(hidden: Set<String>, mediaEnabled: Boolean = true, novelsEnabled: Boolean = false): List<MediaMode> =
        MediaMode.entries.filter { mode ->
            mode.name !in hidden && when (mode) {
                MediaMode.MANGA -> true
                MediaMode.NOVELS -> novelsEnabled
                else -> mediaEnabled
            }
        }.ifEmpty { listOf(MediaMode.MANGA) }

    /** The mode screens show: Manga while every feature is off, else the remembered one unless it was hidden. */
    fun effective(
        enabled: Boolean,
        remembered: MediaMode,
        hidden: Set<String>,
        novelsEnabled: Boolean = false,
    ): MediaMode {
        if (!enabled && !novelsEnabled) return MediaMode.MANGA
        val visible = visible(hidden, enabled, novelsEnabled)
        return if (remembered in visible) remembered else visible.first()
    }

    /** The three preferences behind the Modes screen: hidden modes, the media feature flag and the novels flag. */
    data class Flags(val hidden: Set<String>, val mediaEnabled: Boolean, val novelsEnabled: Boolean)

    /** The modes that are on in Settings › Modes; Manga when nothing else is (the chip's fallback). */
    fun on(flags: Flags): Set<MediaMode> =
        visible(flags.hidden, flags.mediaEnabled, flags.novelsEnabled).toSet()

    /** Whether [mode]'s switch can be turned off: the last mode that is on stays. */
    fun canTurnOff(flags: Flags, mode: MediaMode): Boolean = mode !in on(flags) || on(flags).size > 1

    /**
     * Flips [mode]'s switch. Anime or Movies & TV on means the media flag is on, both off means off; Books is the
     * novels flag; Manga is "not hidden". An on mode is never hidden. Nothing is deleted, and turning off the last
     * mode that is on changes nothing.
     */
    fun setOn(flags: Flags, mode: MediaMode, on: Boolean): Flags {
        val current = on(flags)
        if ((mode in current) == on) return flags
        if (!on && !canTurnOff(flags, mode)) return flags
        val next = if (on) current + mode else current - mode
        val media = MediaMode.ANIME in next || MediaMode.MOVIES_TV in next
        // Hide what is off, so turning the media flag on later does not bring back a mode that was off.
        val hidden = (flags.hidden - next.map { it.name }.toSet()) +
            listOf(MediaMode.MANGA, MediaMode.ANIME, MediaMode.MOVIES_TV).filter { it !in next }.map { it.name }
        return Flags(hidden, media, MediaMode.NOVELS in next)
    }

    private val mediaModes = setOf(MediaMode.ANIME, MediaMode.MOVIES_TV)

    /** Whether the "Anime, Movies & TV" switch can be turned off: some other mode must stay on. */
    fun canTurnOffMedia(flags: Flags): Boolean = (on(flags) - mediaModes).isNotEmpty()

    /**
     * The "Anime, Movies & TV" switch of What's new: both media modes on or off together. Turning it off while no
     * other mode is on changes nothing (its switch is disabled then).
     */
    fun setMediaOn(flags: Flags, on: Boolean): Flags {
        val media = mediaModes.map { it.name }.toSet()
        return when {
            on -> Flags(flags.hidden - media, true, flags.novelsEnabled)
            !canTurnOffMedia(flags) -> flags
            else -> Flags(flags.hidden + media, false, flags.novelsEnabled)
        }
    }

    /** The Books switch of What's new; turning it off as the last mode on changes nothing. */
    fun setNovelsOn(flags: Flags, on: Boolean): Flags = setOn(flags, MediaMode.NOVELS, on)

    /** Hides or shows [mode]; the last visible mode of [offered] can't be hidden. */
    fun toggleHidden(hidden: Set<String>, mode: MediaMode, offered: List<MediaMode> = offered(false)): Set<String> {
        if (mode.name in hidden) return hidden - mode.name
        val next = hidden + mode.name
        return if (offered.all { it.name in next }) hidden else next
    }
}

@Inject
@SingleIn(AppScope::class)
class MediaPreferences(
    private val preferenceStore: PreferenceStore,
) {
    /**
     * The "Anime, Movies & TV" feature switch. Off means the manga app, unchanged. On unless the user turned it off
     * (an unset preference reads as the default, so existing installs get it too).
     */
    val enabled: Preference<Boolean> = preferenceStore.getBoolean("pref_media_enabled", true)

    /** The Novels feature switch: off until the user turns it on in Settings or What's new. */
    val novelsEnabled: Preference<Boolean> = preferenceStore.getBoolean("pref_novels_enabled", false)

    /** The three mode preferences as one value (`MediaModes`). */
    fun flags() = MediaModes.Flags(hiddenModes.get(), enabled.get(), novelsEnabled.get())

    fun apply(flags: MediaModes.Flags) {
        hiddenModes.set(flags.hidden)
        enabled.set(flags.mediaEnabled)
        novelsEnabled.set(flags.novelsEnabled)
    }

    val mode: Preference<MediaMode> = preferenceStore.getEnum("pref_media_mode", MediaMode.MANGA)

    val hiddenModes: Preference<Set<String>> = preferenceStore.getStringSet("pref_media_hidden_modes", emptySet())

    val tvFilter: Preference<TvFilter> = preferenceStore.getEnum("pref_media_tv_filter", TvFilter.ALL)

    /** `status=categoryId` for the seeded Watching / Plan to watch / Completed / On hold / Dropped categories. */
    val statusCategories: Preference<Set<String>> =
        preferenceStore.getStringSet("pref_media_status_categories", emptySet())

    fun libraryTab(mode: MediaMode): Preference<Int> = preferenceStore.getInt("pref_media_library_tab_${mode.name}", 0)

    /** Library › source filter per mode: `all`, `addons` or a server's source id (see `LibraryServers`). */
    fun librarySource(mode: MediaMode): Preference<String> =
        preferenceStore.getString("pref_media_library_source_${mode.name}", "all")

    /** "sub" or "dub" for a title, from the detail page's toggle. */
    fun preferredCategory(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_category_${mediaKey.hashCode()}", "")

    /** "Watching from: Stremio add-ons" on an AniList-backed title: its streams come from the add-ons only. */
    fun addonsOnly(mediaKey: String): Preference<Boolean> =
        preferenceStore.getBoolean("pref_media_addons_only_${mediaKey.hashCode()}", false)

    /**
     * The CloudStream extension (add-on key) an anime moved to by "Watching from", kept with the entry's key. App
     * state: backups don't carry it.
     */
    fun watchExtension(mediaKey: String): Preference<String> =
        preferenceStore.getString(Preference.appStateKey("pref_media_watch_extension_${mediaKey.hashCode()}"), "")

    /**
     * The add-on (key) a Stremio title was opened from, kept with the entry's key: its stream lane is listed first.
     * App state: backups don't carry it.
     */
    fun originAddon(mediaKey: String): Preference<String> =
        preferenceStore.getString(Preference.appStateKey("pref_media_origin_addon_${mediaKey.hashCode()}"), "")

    /** The scope last searched in; Search opened from outside a section (TV Home, Library) starts there. */
    val searchScope: Preference<SearchScope> = preferenceStore.getEnum("pref_media_search_scope", SearchScope.ALL)

    /** Recent searches of the Search tab, newest first (`SearchHistory`); kept on this device only. */
    val searchHistory: Preference<String> = preferenceStore.getString("pref_media_search_history", "")

    /** Titles removed from Continue watching (`ContinueWatchingHides`). */
    val continueHidden: Preference<Set<String>> =
        preferenceStore.getStringSet("pref_media_continue_hidden", emptySet())

    /** The add-on or server downloads of a title come from (`StreamGroups.provider`); empty asks each time. */
    fun downloadSource(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_download_source_${mediaKey.hashCode()}", "")

    /** The add-on, source or server (`StreamGroups.provider`) last picked in Where to watch for a title. */
    fun playSource(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_play_source_${mediaKey.hashCode()}", "")

    /** The source name a title last played from ("Best match" then shows it on the chip). */
    fun playedFrom(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_played_from_${mediaKey.hashCode()}", "")

    /** The stream label (server) the user last ended up on for a title. */
    fun rememberedLabel(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_label_${mediaKey.hashCode()}", "")

    /** The subtitle language (or "off") the user picked for a title; empty when never picked. */
    fun subtitleLanguage(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_sub_lang_${mediaKey.hashCode()}", "")

    /** The audio language the user picked for a title; empty when never picked. */
    fun audioLanguage(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_audio_lang_${mediaKey.hashCode()}", "")

    /** A title's own Episodes tab options (`EpisodeDisplay.encode`); empty follows [episodeDisplayDefault]. */
    fun episodeDisplay(mediaKey: String): Preference<String> =
        preferenceStore.getString("pref_media_episode_display_${mediaKey.hashCode()}", "")

    val episodeDisplayDefault: Preference<String> = preferenceStore.getString("pref_media_episode_display", "")

    /** The library's display options of [mode]; they start from the app-wide values below, which are no longer written. */
    fun libraryDisplay(
        mode: MediaMode,
    ): MediaLibraryDisplayPrefs = MediaLibraryDisplayPrefs(preferenceStore, mode, this)

    val librarySort: Preference<MediaLibrarySort> =
        preferenceStore.getEnum("pref_media_library_sort", MediaLibrarySort.TITLE)

    val librarySortDescending: Preference<Boolean> =
        preferenceStore.getBoolean("pref_media_library_sort_desc", false)

    val libraryShowCounts: Preference<Boolean> = preferenceStore.getBoolean("pref_media_library_counts", true)

    val libraryShowContinue: Preference<Boolean> = preferenceStore.getBoolean("pref_media_library_continue", true)

    /** One card per anime franchise in the library (docs/anime-seasons.md, section 5). */
    val libraryGroupSeasons: Preference<Boolean> = preferenceStore.getBoolean("pref_media_library_group_seasons", false)

    /** Whether the anime season row shows the movies and specials, app-wide. */
    val animeSeasonExtras: Preference<Boolean> = preferenceStore.getBoolean("pref_media_anime_season_extras", false)

    /** Whether a show's seasons are poster cards (true) or plain text tabs, app-wide. */
    val seasonCards: Preference<Boolean> = preferenceStore.getBoolean("pref_media_season_cards", true)
}

/** How a media library category orders its titles. */
enum class MediaLibrarySort { TITLE, LAST_WATCHED, DATE_ADDED, NEW_EPISODES, UNWATCHED_EPISODES }
