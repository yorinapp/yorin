package mihon.feature.media.runtime

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.CoroutineScope
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.discover.AniListCatalogClient
import mihon.feature.media.discover.AnimeLookup
import mihon.feature.media.discover.DiscoverPreferences
import mihon.feature.media.hayase.HayaseSourceManager
import shiori.domain.media.repository.MediaSourceRepoRepository
import tachiyomi.core.common.util.system.logcat
import java.io.File

@ContributesTo(AppScope::class)
@BindingContainer
object MediaRuntimeBindings {

    @Provides
    @SingleIn(AppScope::class)
    fun providesMediaSourceManager(
        context: Context,
        network: NetworkHelper,
        repos: MediaSourceRepoRepository,
        @AppCoroutineScope scope: CoroutineScope,
        aniyomi: AniyomiExtensionManager,
        catalog: AniListCatalogClient,
        discoverPreferences: DiscoverPreferences,
    ): MediaSourceManager {
        // The app's client: cookie jar shared with the WebView, cache, DoH, default User-Agent, and the shared
        // site-check gate.
        val client = network.pluginClient
        val environment = MediaHostEnvironment(
            client = client,
            scope = scope,
            log = { level, message ->
                val priority = when (level) {
                    "error" -> LogPriority.ERROR
                    "warn" -> LogPriority.WARN
                    "info" -> LogPriority.INFO
                    else -> LogPriority.DEBUG
                }
                logcat(priority) { message }
            },
        )
        val prelude = lazy { MediaPrelude.fromAssets(context) }
        val soraShim = lazy { MediaShims.soraFromAssets(context) }
        val seanimeScripts = lazy { MediaShims.seanimeScripts(context) }
        val tsStrip = lazy { "ts-strip.js" to MediaShims.fromAssets(context, "seanime/ts-strip.js") }
        return MediaSourceManager(
            directory = File(context.filesDir, "media-sources"),
            repos = repos,
            fetcher = OkHttpMediaRepoFetcher(client),
            environment = environment,
            prelude = { prelude.value },
            settings = { id ->
                SharedPreferencesMediaSettingsStore(
                    context.getSharedPreferences("media_source_$id", Context.MODE_PRIVATE),
                    AndroidKeystoreSecretCipher,
                )
            },
            scope = scope,
            aniyomi = aniyomi,
            soraShim = { soraShim.value },
            seanimeScripts = { seanimeScripts.value },
            tsStrip = { tsStrip.value },
            seanimeSearchMedia = { query ->
                AnimeLookup.searchMedia(query) { catalog.search(it, discoverPreferences.adult.get()) }
            },
        )
    }

    /** Hayase torrent, subtitle and web-seed extensions: one context each, with the pinned `hayase-shim.js`. */
    @Provides
    @SingleIn(AppScope::class)
    fun providesHayaseSourceManager(
        context: Context,
        network: NetworkHelper,
        @AppCoroutineScope scope: CoroutineScope,
    ): HayaseSourceManager {
        val client = network.pluginClient
        val environment = MediaHostEnvironment(
            client = client,
            scope = scope,
            log = { level, message ->
                val priority = when (level) {
                    "error" -> LogPriority.ERROR
                    "warn" -> LogPriority.WARN
                    "info" -> LogPriority.INFO
                    else -> LogPriority.DEBUG
                }
                logcat(priority) { message }
            },
        )
        val prelude = lazy { MediaPrelude.fromAssets(context) }
        val shim = lazy { MediaShims.hayaseFromAssets(context) }
        val seanimeScripts = lazy { MediaShims.seanimeScripts(context) }
        val tsStrip = lazy { "ts-strip.js" to MediaShims.fromAssets(context, "seanime/ts-strip.js") }
        return HayaseSourceManager(
            directory = File(context.filesDir, "hayase-sources"),
            fetcher = OkHttpMediaRepoFetcher(client),
            environment = environment,
            prelude = { prelude.value },
            shim = { shim.value },
            settings = { id ->
                SharedPreferencesMediaSettingsStore(
                    context.getSharedPreferences("hayase_source_$id", Context.MODE_PRIVATE),
                    AndroidKeystoreSecretCipher,
                )
            },
            scope = scope,
            seanimeScripts = { seanimeScripts.value },
            tsStrip = { tsStrip.value },
        )
    }
}
