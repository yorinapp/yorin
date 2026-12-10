package mihon.feature.novels.runtime

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.BindingContainer
import dev.zacsweers.metro.ContributesTo
import dev.zacsweers.metro.Provides
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.interceptor.CloudflareInterceptor
import kotlinx.coroutines.CoroutineScope
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import shiori.domain.novel.model.NovelIds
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
        @AppCoroutineScope scope: CoroutineScope,
    ): NovelSourceManager {
        // The app's client (cookie jar shared with the WebView, cache, DoH) without the Cloudflare solver: a challenge
        // must reach the plugin's caller and the user, never be solved automatically.
        val client = network.client.newBuilder()
            .apply { interceptors().removeAll { it is CloudflareInterceptor } }
            .build()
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
        val scripts = lazy { NovelScripts.fromAssets(context) }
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
        )
    }
}
