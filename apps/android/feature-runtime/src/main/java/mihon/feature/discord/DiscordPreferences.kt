package mihon.feature.discord

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

/** Settings › Discord: per device, off by default, never synced or backed up. */
@Inject
@SingleIn(AppScope::class)
class DiscordPreferences(preferenceStore: PreferenceStore) {

    val enabled: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_enabled"), false)
    val showTitles: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_titles"), true)
    val showCovers: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_covers"), true)
    val anilistButton: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_button"), true)
    val hideAdult: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_hide_adult"), true)
    val shareVideo: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_share_video"), true)
    val shareManga: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_share_manga"), true)
    val shareBooks: Preference<Boolean> = preferenceStore.getBoolean(Preference.privateKey("discord_share_books"), true)

    fun settings() = PresenceSettings(
        enabled = enabled.get(),
        showTitles = showTitles.get(),
        showCovers = showCovers.get(),
        anilistButton = anilistButton.get(),
        hideAdult = hideAdult.get(),
        shareVideo = shareVideo.get(),
        shareManga = shareManga.get(),
        shareBooks = shareBooks.get(),
    )
}
