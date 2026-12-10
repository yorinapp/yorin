package mihon.feature.novels.runtime

import android.annotation.SuppressLint
import android.content.Context
import android.webkit.CookieManager
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import mihon.feature.media.runtime.MediaNetworkGuard
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.io.IOException
import java.util.concurrent.ConcurrentHashMap

/**
 * Browser mode's page side (docs/NOVELS_PLAN.md, "Browser mode"): one hidden web view per host, on the app's cookie
 * store and default User-Agent, which are the check window's. Kept thin: everything that can be decided without a
 * web view is in [NovelBrowserPolicy], [NovelBrowserSlot] and [NovelBrowserResult].
 */
internal class NovelBrowserFetcher(
    context: Context,
    private val scope: CoroutineScope,
    private val timeoutMs: Long = 60_000,
    private val idleMs: Long = 5 * 60_000,
) : NovelBrowserTransport {

    private val context = context.applicationContext
    private val browsers = ConcurrentHashMap<String, HostBrowser>()

    override suspend fun fetch(request: NovelHttpRequest, parkUrl: String?): NovelHttpResponse {
        val url = request.url.toHttpUrlOrNull() ?: throw IOException("invalid URL ${request.url}")
        MediaNetworkGuard.check(url)
        return browser(url).fetch(request, url, parkUrl)
    }

    override val userAgent: String by lazy { WebSettings.getDefaultUserAgent(context) }

    override suspend fun passesByItself(url: String): Boolean {
        val target = url.toHttpUrlOrNull() ?: return false
        MediaNetworkGuard.check(target)
        return browser(target).passesByItself(target)
    }

    override suspend fun grant(url: String, parkUrl: String?): NovelBrowserGrant {
        val target = url.toHttpUrlOrNull() ?: throw IOException("invalid URL $url")
        MediaNetworkGuard.check(target)
        return browser(target).grant(target, parkUrl)
    }

    private fun browser(url: HttpUrl) =
        browsers.getOrPut(NovelBrowserPolicy.normalise(url.host)) { HostBrowser() }

    private inner class HostBrowser {
        private val mutex = Mutex()
        private var web: WebView? = null
        private var parkedHost: String? = null
        private var idle: Job? = null

        @Volatile
        private var slot: NovelBrowserSlot? = null

        /** Completed by the first page end or download of the load in flight (main thread sets and reads it). */
        private var loadOutcome: CompletableDeferred<NovelBrowserGrant?>? = null

        /** Set while [grant] waits: only a download completes it, never a page finishing. */
        private var grantDownload: CompletableDeferred<NovelBrowserGrant>? = null

        suspend fun fetch(request: NovelHttpRequest, url: HttpUrl, parkUrl: String?): NovelHttpResponse =
            serial {
                val current = NovelBrowserSlot()
                slot = current
                try {
                    val web = park(url, parkUrl)
                    val script = script(current.token, request)
                    withContext(Dispatchers.Main) { web.evaluateJavascript(script, null) }
                    val response = NovelBrowserResult.decode(current.result.await())
                    // Redirects ran inside the page: the final address is checked once it is known.
                    val final = response.url.toHttpUrlOrNull() ?: throw IOException("the page sent no address")
                    MediaNetworkGuard.check(final)
                    response
                } finally {
                    slot = null
                }
            }

        suspend fun passesByItself(url: HttpUrl): Boolean = try {
            serial {
                val web = web ?: withContext(Dispatchers.Main) { create().also { web = it } }
                val before = CookieManager.getInstance().getCookie(url.toString())
                withContext(Dispatchers.Main) {
                    parkedHost = null
                    web.loadUrl(url.toString())
                }
                var passed = false
                withTimeoutOrNull(NovelCheckProbe.WAIT_MS) {
                    while (!passed) {
                        delay(500)
                        val page = withContext(Dispatchers.Main) { probe(web) }
                        passed = page != null && NovelCheckProbe.passed(
                            page.first,
                            page.second,
                            before,
                            CookieManager.getInstance().getCookie(url.toString()),
                        )
                    }
                }
                passed
            }
        } catch (e: IOException) {
            false
        }

        /** The page's title and visible text, and whether it finished loading; null while nothing is there yet. */
        private suspend fun probe(web: WebView): Pair<String, Boolean>? {
            val answer = CompletableDeferred<String?>()
            web.evaluateJavascript(
                "(document.title + '\\n' + (document.body ? document.body.innerText.slice(0, 4000) : '') + " +
                    "'\\n' + document.readyState)",
            ) { answer.complete(it) }
            val text =
                answer.await()?.let { runCatching { Json.decodeFromString(String.serializer(), it) }.getOrNull() }
                    ?: return null
            return text.substringBeforeLast('\n') to (text.substringAfterLast('\n') == "complete")
        }

        /**
         * Loads the file's address and waits for the web view to start a download, as a browser would: a waiting or
         * ad page may count down and then hand over the file. Gives up when a finished page stops changing for
         * [GRANT_STILL_MS] without check markers (a plain page, not a file), or after [GRANT_WAIT_MS].
         */
        suspend fun grant(url: HttpUrl, parkUrl: String?): NovelBrowserGrant = serial {
            val web = park(url, parkUrl)
            val download = CompletableDeferred<NovelBrowserGrant>()
            withContext(Dispatchers.Main) {
                grantDownload = download
                parkedHost = null
                web.loadUrl(url.toString())
            }
            try {
                var lastText: String? = null
                var stillSince = System.currentTimeMillis()
                val got = withTimeoutOrNull(GRANT_WAIT_MS) {
                    var found: NovelBrowserGrant? = null
                    while (found == null) {
                        found = withTimeoutOrNull(GRANT_POLL_MS) { download.await() }
                        if (found != null) break
                        val page = withContext(Dispatchers.Main) { probe(web) } ?: continue
                        val now = System.currentTimeMillis()
                        if (page.first != lastText) {
                            lastText = page.first
                            stillSince = now
                        } else if (page.second && now - stillSince >= GRANT_STILL_MS &&
                            !NovelBookFileDownloader.hasCheckMarkers(page.first)
                        ) {
                            break
                        }
                    }
                    found
                }
                got ?: throw NovelRuntimeException.Challenge("the site showed a page, not a file", url.toString())
            } finally {
                withContext(Dispatchers.Main) {
                    grantDownload = null
                    web.stopLoading()
                }
            }
        }

        private suspend fun <T> serial(block: suspend () -> T): T {
            idle?.cancel()
            return mutex.withLock {
                try {
                    withTimeout(timeoutMs) { block() }
                } catch (e: TimeoutCancellationException) {
                    throw IOException("timeout after $timeoutMs ms")
                } finally {
                    idle = scope.launch {
                        delay(idleMs)
                        mutex.withLock { destroy() }
                    }
                }
            }
        }

        /** The host's web view, loaded on the page that showed the check (else the origin) unless it already is. */
        private suspend fun park(url: HttpUrl, parkUrl: String?): WebView {
            val host = NovelBrowserPolicy.normalise(url.host)
            val target = parkUrl?.toHttpUrlOrNull()?.takeIf { NovelBrowserPolicy.normalise(it.host) == host }
                ?: url.newBuilder().encodedPath("/").query(null).fragment(null).build()
            val ready = CompletableDeferred<NovelBrowserGrant?>()
            val web = withContext(Dispatchers.Main) {
                val view = web ?: create().also { web = it }
                if (parkedHost != host) {
                    loadOutcome = ready
                    view.loadUrl(target.toString())
                } else {
                    ready.complete(null)
                }
                view
            }
            try {
                ready.await()
            } finally {
                withContext(Dispatchers.Main) { loadOutcome = null }
            }
            parkedHost = host
            return web
        }

        private suspend fun destroy() = withContext(Dispatchers.Main) {
            web?.let {
                it.stopLoading()
                it.removeJavascriptInterface(BRIDGE)
                it.destroy()
            }
            web = null
            parkedHost = null
        }

        @SuppressLint("SetJavaScriptEnabled")
        private fun create(): WebView = WebView(context).apply {
            settings.javaScriptEnabled = true
            settings.domStorageEnabled = true
            // The check window's User-Agent: the WebView default, never a custom one.
            settings.userAgentString = WebSettings.getDefaultUserAgent(context)
            settings.allowFileAccess = false
            settings.allowContentAccess = false
            CookieManager.getInstance().setAcceptCookie(true)
            addJavascriptInterface(NovelBrowserBridge { slot }, BRIDGE)
            setDownloadListener { downloadUrl, userAgent, _, _, _ ->
                val grant =
                    NovelBrowserGrant(downloadUrl, userAgent, CookieManager.getInstance().getCookie(downloadUrl))
                grantDownload?.complete(grant)
                loadOutcome?.complete(grant)
            }
            webViewClient = object : WebViewClient() {
                override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest): Boolean =
                    !allowed(request.url.toString())

                override fun onPageFinished(view: WebView, url: String?) {
                    loadOutcome?.complete(null)
                }

                override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
                    if (request.isForMainFrame) {
                        loadOutcome?.completeExceptionally(IOException("${error.description}"))
                        grantDownload?.completeExceptionally(IOException("${error.description}"))
                    }
                }
            }
        }

        private fun allowed(url: String): Boolean {
            val parsed = url.toHttpUrlOrNull() ?: return false
            return runCatching { MediaNetworkGuard.check(parsed) }.isSuccess
        }
    }

    companion object {
        private const val BRIDGE = "__yorinBrowser"

        /** How long a file's page may take to hand over the download (waiting pages count down first). */
        private const val GRANT_WAIT_MS = 45_000L
        private const val GRANT_POLL_MS = 1_000L

        /** A finished page that has not changed for this long and shows no check is a page, not a file. */
        private const val GRANT_STILL_MS = 15_000L

        /** Header names a page may not set or that belong to the browser. */
        private val BROWSER_HEADERS = setOf("cookie", "host", "content-length", "user-agent", "origin", "referer")

        /** The in-page `fetch`: the result goes to the bridge with [token] only, as `{status,url,headers,bodyBase64}`. */
        internal fun script(token: String, request: NovelHttpRequest): String {
            val headers = request.headers.filterKeys { it.lowercase() !in BROWSER_HEADERS }
            val spec = Json.encodeToString(
                MapSerializer(String.serializer(), String.serializer()),
                mapOf(
                    "token" to token,
                    "url" to request.url,
                    "method" to request.method.uppercase(),
                    "headers" to Json.encodeToString(MapSerializer(String.serializer(), String.serializer()), headers),
                    "body" to (request.body ?: ""),
                    "bodyBase64" to (request.bodyBase64 ?: ""),
                    "hasBody" to (request.body != null || request.bodyBase64 != null).toString(),
                ),
            )
            return """
                (async () => {
                  const spec = $spec;
                  const bridge = window.$BRIDGE;
                  const send = (value) => bridge.deliver(spec.token, JSON.stringify(value));
                  try {
                    const init = {
                      method: spec.method,
                      headers: JSON.parse(spec.headers),
                      credentials: "include",
                      redirect: "follow",
                    };
                    if (spec.hasBody === "true" && spec.method !== "GET" && spec.method !== "HEAD") {
                      init.body = spec.bodyBase64
                        ? Uint8Array.from(atob(spec.bodyBase64), (c) => c.charCodeAt(0))
                        : spec.body;
                    }
                    const response = await fetch(spec.url, init);
                    const blob = await response.blob();
                    if (blob.size > ${NovelBrowserResult.MAX_BYTES}) throw new Error("response too large");
                    const dataUrl = await new Promise((resolve, reject) => {
                      const reader = new FileReader();
                      reader.onload = () => resolve(String(reader.result));
                      reader.onerror = () => reject(reader.error);
                      reader.readAsDataURL(blob);
                    });
                    const headers = {};
                    response.headers.forEach((value, name) => { headers[name] = value; });
                    send({
                      status: response.status,
                      url: response.url,
                      headers,
                      bodyBase64: dataUrl.slice(dataUrl.indexOf(",") + 1),
                    });
                  } catch (e) {
                    send({ error: String(e && e.message ? e.message : e) });
                  }
                })();
            """.trimIndent()
        }
    }
}
