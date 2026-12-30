package mihon.app.di

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.CoroutineExceptionHandler
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.core.metro.IsDebugBuild
import mihon.feature.discord.AniListCovers
import mihon.feature.discord.DiscordClients
import mihon.feature.discord.DiscordPreferences
import mihon.feature.discord.DiscordPresence
import nl.adaptivity.xmlutil.XmlDeclMode
import nl.adaptivity.xmlutil.core.XmlVersion
import nl.adaptivity.xmlutil.serialization.XML
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat

@BindingContainer
object AppBindings {

    @Provides
    @SingleIn(AppScope::class)
    @AppCoroutineScope
    fun providesAppCoroutineScope(@IsDebugBuild isDebugBuild: Boolean): CoroutineScope {
        // Work here outlives the screen that started it, so a failure would crash the app on whatever screen is open
        // by then. Debug builds still crash so the bug gets noticed.
        val handler = CoroutineExceptionHandler { _, throwable ->
            if (isDebugBuild) {
                val thread = Thread.currentThread()
                thread.uncaughtExceptionHandler?.uncaughtException(thread, throwable)
            } else {
                logcat(LogPriority.ERROR, throwable) { "Uncaught exception in the app scope" }
            }
        }
        return CoroutineScope(SupervisorJob() + Dispatchers.IO + handler)
    }

    /** Discord presence: its calls and the SDK's callbacks run on the main looper. */
    @Provides
    @SingleIn(AppScope::class)
    fun providesDiscordPresence(
        context: Context,
        preferenceStore: PreferenceStore,
        preferences: DiscordPreferences,
        network: NetworkHelper,
        json: Json,
    ): DiscordPresence {
        val handler = CoroutineExceptionHandler { _, throwable ->
            logcat(LogPriority.ERROR, throwable) { "Discord presence failed" }
        }
        return DiscordPresence(
            preferences = preferences,
            client = DiscordClients.create(context, preferenceStore),
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Main + handler),
            covers = AniListCovers(network.client, json),
        )
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesJson(): Json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesXML(): XML = XML.v1 {
        policy {
            ignoreUnknownChildren()
            autoPolymorphic = true
        }
        xmlDeclMode = XmlDeclMode.Charset
        xmlVersion = XmlVersion.XML10
        setIndent(2)
    }

    @Provides
    @SingleIn(AppScope::class)
    fun providesProtoBuf(): ProtoBuf = ProtoBuf
}
