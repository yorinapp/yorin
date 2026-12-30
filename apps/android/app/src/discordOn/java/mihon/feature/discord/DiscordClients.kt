package mihon.feature.discord

import android.content.Context
import tachiyomi.core.common.preference.PreferenceStore

/** The build with the Discord Social SDK (its AAR was found at build time). */
object DiscordClients {
    fun create(context: Context, preferenceStore: PreferenceStore): DiscordClient =
        SdkDiscordClient(context.applicationContext, DiscordTokens(preferenceStore))
}
