package eu.kanade.tachiyomi.network.interceptor

import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.webkit.RenderProcessGoneDetail
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import android.widget.Toast
import eu.kanade.tachiyomi.network.AndroidCookieJar
import eu.kanade.tachiyomi.network.resilience.ChallengeEnvironment
import eu.kanade.tachiyomi.network.resilience.ResilienceMessages
import eu.kanade.tachiyomi.network.resilience.SheetResult
import eu.kanade.tachiyomi.network.resilience.SourceResilience
import eu.kanade.tachiyomi.util.system.DeviceUtil
import eu.kanade.tachiyomi.util.system.WebViewUtil
import eu.kanade.tachiyomi.util.system.isOutdated
import eu.kanade.tachiyomi.util.system.setDefaultSettings
import eu.kanade.tachiyomi.util.system.setUserAgent
import eu.kanade.tachiyomi.util.system.toast
import logcat.LogPriority
import okhttp3.HttpUrl.Companion.toHttpUrl
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.i18n.MR
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit

/**
 * The WebViews behind the source check gate. The cookie jar is the WebView's own, so a clearance earned here is sent
 * by OkHttp at once, and the WebView loads the request's User-Agent so the two agree.
 */
class WebViewChallengeEnvironment(
    private val context: Context,
    private val cookieJar: AndroidCookieJar,
    private val defaultUserAgentProvider: () -> String,
) : ChallengeEnvironment {

    private val main = Handler(Looper.getMainLooper())

    private val initWebView by lazy {
        // Crashes on some devices; the only cost of skipping is a slower first WebView
        // See https://bugs.chromium.org/p/chromium/issues/detail?id=1279562
        if (DeviceUtil.isMiui || (Build.VERSION.SDK_INT == Build.VERSION_CODES.S && DeviceUtil.isSamsung)) {
            return@lazy
        }
        try {
            WebSettings.getDefaultUserAgent(context)
        } catch (_: Exception) {
            // Chrome/WebView may be updating
        }
    }

    override fun nowSeconds() = System.currentTimeMillis() / 1000

    override fun clock() = System.nanoTime() / 1e9

    override fun clearance(url: String): String? =
        url.toHttpUrl().let { u -> cookieJar.get(u).firstOrNull { it.name == "cf_clearance" }?.value }

    override fun solved(url: String, before: String?): Boolean {
        val u = url.toHttpUrl()
        val cookies = cookieJar.get(u).map {
            SourceResilience.ClearanceCookie(it.name, it.value, u.host, null)
        }
        return SourceResilience.challengeSolved(cookies, u.host, before, nowSeconds())
    }

    private fun prepare(): Boolean {
        if (!WebViewUtil.supportsWebView(context)) {
            main.post { context.toast(MR.strings.information_webview_required, Toast.LENGTH_LONG) }
            return false
        }
        initWebView
        return true
    }

    override fun hidden(
        url: String,
        userAgent: String?,
        headers: Map<String, String>,
        seconds: Double,
        solved: () -> Boolean,
    ): Boolean {
        if (!prepare()) return false
        val challengeUrl = url
        val done = CountDownLatch(1)
        var noCheck = false
        var webView: WebView? = null
        var outdated = false
        main.post {
            val view = WebView(context).apply {
                setDefaultSettings()
                setUserAgent(userAgent ?: defaultUserAgentProvider())
            }
            webView = view
            var sawCheck = false
            view.webViewClient = object : WebViewClient() {
                override fun onReceivedHttpError(v: WebView?, r: WebResourceRequest?, e: WebResourceResponse?) {
                    if (r?.isForMainFrame == true &&
                        e?.responseHeaders?.entries?.any {
                            it.key.equals("cf-mitigated", true) && it.value.equals("challenge", true)
                        } == true
                    ) {
                        sawCheck = true
                    }
                }

                override fun onPageFinished(v: WebView, finished: String) {
                    // The page loaded without a check page: nothing for the WebView to solve
                    if (!sawCheck && finished == challengeUrl && v.progress >= 100) {
                        noCheck = true
                        done.countDown()
                    }
                }

                override fun onRenderProcessGone(v: WebView, detail: RenderProcessGoneDetail): Boolean {
                    logcat(LogPriority.ERROR) { "WebView renderer gone during a site check: ${detail.didCrash()}" }
                    done.countDown()
                    return true
                }
            }
            view.loadUrl(challengeUrl, headers)
        }
        val deadline = System.nanoTime() + (seconds * 1e9).toLong()
        while (System.nanoTime() < deadline && !solved() && !done.await(250, TimeUnit.MILLISECONDS)) {
            // Polling the cookie jar: the clearance lands while the check page is still loading
        }
        val ok = solved()
        val latch = CountDownLatch(1)
        main.post {
            webView?.run {
                if (!ok) outdated = runCatching { isOutdated() }.getOrDefault(false)
                runCatching { stopLoading() }
                destroy()
            }
            latch.countDown()
        }
        latch.await(2, TimeUnit.SECONDS)
        if (outdated) main.post { context.toast(MR.strings.information_webview_outdated, Toast.LENGTH_LONG) }
        return ok || noCheck
    }

    override fun sheet(
        url: String,
        userAgent: String?,
        headers: Map<String, String>,
        solved: () -> Boolean,
    ): SheetResult {
        val launcher = ChallengeSheetHost.launcher ?: return SheetResult.Unsolved
        val pending = ChallengeSheetHost.Pending(url, userAgent, headers, solved)
        ChallengeSheetHost.pending = pending
        try {
            main.post { launcher(pending) }
            val started = System.nanoTime()
            while (true) {
                if (solved()) return SheetResult.Cleared
                if (pending.result.isDone) return pending.result.get()
                val seconds = (System.nanoTime() - started) / 1e9
                // Nothing on screen after a few seconds: the app is in the background and cannot show it
                if (!pending.shown && seconds > SHOW_WITHIN_SECONDS) return SheetResult.Unsolved
                if (seconds > SHEET_TIMEOUT_SECONDS) return SheetResult.Unsolved
                Thread.sleep(250)
            }
        } finally {
            pending.closeRequested = true
            if (ChallengeSheetHost.pending === pending) ChallengeSheetHost.pending = null
        }
    }

    companion object {
        private const val SHOW_WITHIN_SECONDS = 8.0
        private const val SHEET_TIMEOUT_SECONDS = 180.0
    }
}

class CloudflareBypassException : Exception()

internal class AndroidResilienceMessages(private val context: Context) : ResilienceMessages {
    override fun blocked(host: String) = context.stringResource(MR.strings.source_error_blocked, host)
    override fun rateLimited(seconds: Int) = context.stringResource(MR.strings.source_error_rate_limited, seconds)
    override fun challengeDismissed(host: String) =
        context.stringResource(MR.strings.source_error_challenge_dismissed, host)
}
