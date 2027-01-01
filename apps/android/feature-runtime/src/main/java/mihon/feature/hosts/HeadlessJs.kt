package mihon.feature.hosts

import android.annotation.SuppressLint
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.suspendCancellableCoroutine
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonPrimitive
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.coroutines.resume

/**
 * Runs a script in a hidden WebView for a Kotatsu parser's `evaluateJs`: a blank page on the source's own origin
 * (so its cookies, shared with the app's client, and the app's user agent apply), the script's result as text, null
 * when it has none or [timeoutMs] passes. The WebView is created, used and destroyed on the main thread.
 */
class HeadlessJs(private val context: Context, private val userAgent: () -> String) {

    @SuppressLint("SetJavaScriptEnabled")
    suspend fun evaluate(script: String, origin: String? = null, timeoutMs: Long = TIMEOUT_MS): String? =
        suspendCancellableCoroutine { continuation ->
            val main = Handler(Looper.getMainLooper())
            val done = AtomicBoolean(false)
            var view: WebView? = null
            fun finish(value: String?) {
                if (!done.compareAndSet(false, true)) return
                main.post {
                    view?.destroy()
                    view = null
                }
                if (continuation.isActive) continuation.resume(value)
            }
            main.post {
                try {
                    val web = WebView(context)
                    view = web
                    web.settings.javaScriptEnabled = true
                    web.settings.userAgentString = userAgent()
                    web.webViewClient = object : WebViewClient() {
                        override fun onPageFinished(page: WebView, url: String?) {
                            if (done.get()) return
                            page.evaluateJavascript(script) { finish(unwrap(it)) }
                        }
                    }
                    web.loadDataWithBaseURL(origin, "<html><body></body></html>", "text/html", "utf-8", null)
                    main.postDelayed({ finish(null) }, timeoutMs)
                } catch (e: Exception) {
                    finish(null)
                }
            }
            continuation.invokeOnCancellation { finish(null) }
        }

    companion object {
        const val TIMEOUT_MS = 20_000L

        /** `evaluateJavascript` answers JSON: a string is unquoted, `null` and nothing are null. */
        fun unwrap(raw: String?): String? {
            if (raw == null || raw == "null") return null
            return try {
                when (val element = Json.parseToJsonElement(raw)) {
                    is JsonNull -> null
                    is JsonPrimitive -> element.content
                    else -> raw
                }
            } catch (_: Exception) {
                raw
            }
        }
    }
}
