package mihon.feature.discord

import android.content.Context
import tachiyomi.core.common.preference.PreferenceStore

/** The build without the Discord Social SDK: presence compiles out. The SDK's own is in `src/discordOn`. */
object DiscordClients {
    @Suppress("UNUSED_PARAMETER")
    fun create(context: Context, preferenceStore: PreferenceStore): DiscordClient = NoDiscordClient
}
