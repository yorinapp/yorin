package mihon.feature.novels.runtime

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.feature.hosts.HostedNovelSources
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.hosts.legacyNovelIdMoves
import mihon.feature.hosts.moveLegacyNovelIds
import mihon.feature.novels.NovelPreferences
import mihon.feature.novels.tsundoku.TsundokuNovelSources
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelSourceRepoRepository
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat
import java.io.File

@ContributesTo(AppScope::class)
@BindingContainer
object NovelRuntimeBindings {

    /** Browser mode: the hosts (this device only) and the hidden web views behind them. */
    @Provides
    @SingleIn(AppScope::class)
    fun providesNovelBrowser(
        context: Context,
        store: PreferenceStore,
        @AppCoroutineScope scope: CoroutineScope,
    ): NovelBrowser = NovelBrowser(
        NovelBrowserPolicy(
            PreferenceBrowserHosts(store.getStringSet(Preference.appStateKey("pref_novels_browser_hosts"), emptySet())),
        ),
        NovelBrowserFetcher(context, scope),
    )

    @Provides
    @SingleIn(AppScope::class)
    fun providesNovelSourceManager(
        context: Context,
        network: NetworkHelper,
        repos: NovelSourceRepoRepository,
        browser: NovelBrowser,
        tsundoku: TsundokuNovelSources,
        hosted: HostedNovelSources,
        // Created here so the installed Shosetsu and IReader sources are loaded and listed from the start
        @Suppress("UNUSED_PARAMETER") shosetsu: ShosetsuManager,
        ireader: IReaderManager,
        extensions: ExtensionManager,
        novels: NovelRepository,
        sourcePreferences: SourcePreferences,
        novelPreferences: NovelPreferences,
        jsExtensions: mihon.feature.jssources.JsExtensionManager,
        @AppCoroutineScope scope: CoroutineScope,
    ): NovelSourceManager {
        // The app's client: cookie jar shared with the WebView, cache, DoH, the shared rate-limit pause, and no
        // automatic site check: a check goes back to the plugin's caller and the user.
        val client = network.pluginClient
        val environment = NovelHostEnvironment(
            client = client,
            scope = scope,
            browser = browser,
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
        scope.launch {
            // Waits for the extensions: a Tsundoku source that has a legacy id keeps what is saved under it
            combine(extensions.loadedExtensionsFlow, hosted.all) { loaded, byFormat ->
                val owned = loaded.flatMapTo(HashSet()) { e -> (e.sources + e.novelSources).map { it.id } }
                legacyNovelIdMoves(byFormat.values.flatten().map { it.plugin }, owned)
            }.collect { moves ->
                try {
                    moveLegacyNovelIds(moves, novels, sourcePreferences, novelPreferences)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    logcat(LogPriority.ERROR, e) { "Couldn't move saved novels to their source's new id" }
                }
            }
        }
        val scripts = lazy { NovelScripts.fromAssets(context) }
        val ireaderShim = lazy { mihon.feature.media.runtime.MediaShims.fromAssets(context, "ireader/ireader-shim.js") }
        val manaShim = lazy {
            mihon.feature.media.runtime.MediaShims.fromAssets(context, "common/shim-base.js") to
                mihon.feature.media.runtime.MediaShims.fromAssets(context, "mana/mana-shim.js")
        }
        return NovelSourceManager(
            repos = repos,
            store = NovelPluginStore(File(context.filesDir, "novel-plugins")),
            fetcher = NovelRepoFetcher(client),
            scripts = { scripts.value },
            storage = { pluginId ->
                FileNovelPluginStorage(
                    File(context.filesDir, "novel-plugin-storage/${NovelIds.lnReaderSourceId(pluginId)}.json"),
                )
            },
            environment = environment,
            tsundoku = tsundoku,
            hosted = hosted,
            ireaderShim = { ireaderShim.value },
            manaShim = { manaShim.value },
            // An IReader index restored with the LNReader repos (an older backup's field 6) moves to the IReader lists.
            onIReaderIndex = { url ->
                jsExtensions.addShimRepository(mihon.feature.jssources.ShimFormat.IREADER, url)
                ireader.restoreRepositories(listOf(url).filter { it !in ireader.repositories.value })
            },
        )
    }

    /** The novel sources of the loaded Mihon extensions, kept current from the extension manager. */
    @Provides
    @SingleIn(AppScope::class)
    fun providesTsundokuNovelSources(
        extensions: ExtensionManager,
        @AppCoroutineScope scope: CoroutineScope,
    ): TsundokuNovelSources = TsundokuNovelSources().also { sources ->
        scope.launch { extensions.loadedExtensionsFlow.collect { sources.update(it) } }
    }
}
