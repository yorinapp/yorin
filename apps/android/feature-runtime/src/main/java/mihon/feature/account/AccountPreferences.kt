package mihon.feature.account

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

@Inject
@SingleIn(AppScope::class)
class AccountPreferences(preferenceStore: PreferenceStore) {

    /** Settings › Yorin account (beta): accounts and sync are off until this is on. */
    val enabled: Preference<Boolean> = preferenceStore.getBoolean("yorin_account_beta", false)

    /** Settings › Account › "Sources and extensions": repos, extensions, add-ons and servers follow the account. */
    val syncSetup: Preference<Boolean> = preferenceStore.getBoolean("yorin_account_sync_setup", true)

    /** "Share what I'm playing with my devices" (Continue on): on by default, per device. */
    val shareNowPlaying: Preference<Boolean> = preferenceStore.getBoolean("yorin_continue_on_share", true)

    /**
     * "Show what my other devices are playing": on by default, per device (an app-state key, so not in backups).
     * Off: no Continue on cards or title-page hints, and no Realtime subscription or polling.
     */
    val showContinueOn: Preference<Boolean> = preferenceStore.getBoolean(
        Preference.appStateKey("continue_on_show"),
        true,
    )

    /** Cards the user hid, as `<device id>|<record time>`; a newer record from that device shows again. */
    val continueOnDismissed: Preference<Set<String>> = preferenceStore.getStringSet(
        "yorin_continue_on_dismissed",
        emptySet(),
    )

    /** Recommendation ids the user swiped away in Friends › For you; kept on this device, the backend is untouched. */
    val dismissedRecommendations: Preference<Set<String>> = preferenceStore.getStringSet(
        "yorin_recommendations_dismissed",
        emptySet(),
    )
}
