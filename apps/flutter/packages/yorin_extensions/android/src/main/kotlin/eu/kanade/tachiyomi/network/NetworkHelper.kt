// Adapted from https://github.com/mihonapp/mihon
// Copyright The Mihon Open Source Project, Apache-2.0
package eu.kanade.tachiyomi.network

import android.content.Context
import eu.kanade.tachiyomi.network.interceptor.CloudflareInterceptor
import eu.kanade.tachiyomi.network.interceptor.UncaughtExceptionInterceptor
import eu.kanade.tachiyomi.network.interceptor.UserAgentInterceptor
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import okhttp3.Cache
import okhttp3.OkHttpClient
import java.io.File
import kotlin.time.Duration.Companion.minutes
import kotlin.time.Duration.Companion.seconds

/**
 * The network every extension's `HttpSource.client` starts from: the same public shape as Mihon's
 * (apps/android/core/common/.../NetworkHelper.kt), which extensions link against, without the app's Metro graph and
 * preferences. `client` is native's: the same interceptors in the same order, ending with [CloudflareInterceptor],
 * which solves a Cloudflare challenge in a WebView (extensions built on Keiyoushi's lib refuse to start without it).
 */
class NetworkHelper(
    private val context: Context,
    private val userAgent: (() -> String)? = null,
    /**
     * Whether the interceptor solves a Cloudflare check in its own WebView. Off: the Dart challenge gate owns checks
     * (hidden WebView, then the sheet) and hands the cookies and User-Agent over through the shared cookie manager.
     */
    private val solveChallenges: () -> Boolean = { false },
) {

    val cookieJar = AndroidCookieJar()

    /** Native's `@AppCoroutineScope`: where the interceptor shows its toasts. */
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)

    val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .cookieJar(cookieJar)
            .connectTimeout(30.seconds)
            .readTimeout(30.seconds)
            .callTimeout(2.minutes)
            .cache(Cache(directory = File(context.cacheDir, "network_cache"), maxSize = 5L * 1024 * 1024))
            .addInterceptor(app.yorin.yorin_extensions.host.HostFailureInterceptor())
            .addInterceptor(UncaughtExceptionInterceptor())
            .addInterceptor(UserAgentInterceptor(::defaultUserAgentProvider))
            .addInterceptor(CloudflareInterceptor(context, cookieJar, scope, ::defaultUserAgentProvider, solveChallenges))
            .build()
    }

    /**
     * @deprecated Since extension-lib 1.5
     */
    @Deprecated("The regular client handles Cloudflare by default")
    @Suppress("UNUSED")
    val cloudflareClient: OkHttpClient get() = client

    private val defaultUserAgent: String by lazy { webViewUserAgent() }

    fun defaultUserAgentProvider() = (userAgent?.invoke() ?: defaultUserAgent).trim()

    companion object {
        /** Mihon's floor (WebViewUtil.MINIMUM_USER_AGENT_CHROME_VERSION). */
        const val MINIMUM_CHROME_VERSION = 149

        /**
         * Mihon's default (WebViewUtil.getDefaultUserAgent): Chrome at the installed WebView's major version, never
         * below [MINIMUM_CHROME_VERSION]. A fixed old version is turned away by sites behind bot protection, often
         * as a 404.
         */
        fun userAgentFor(webViewVersionName: String?): String {
            val webView = webViewVersionName?.substringBefore('.')?.toIntOrNull()
            val chrome = maxOf(webView ?: 0, MINIMUM_CHROME_VERSION)
            return "Mozilla/5.0 (Linux; Android 10; K) AppleWebKit/537.36 (KHTML, like Gecko) " +
                "Chrome/$chrome.0.0.0 Mobile Safari/537.36"
        }

        private fun webViewUserAgent(): String = userAgentFor(
            try {
                android.webkit.WebView.getCurrentWebViewPackage()?.versionName
            } catch (_: Throwable) {
                null
            },
        )
    }
}
