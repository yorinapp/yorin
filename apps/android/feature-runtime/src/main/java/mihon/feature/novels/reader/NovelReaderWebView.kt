package mihon.feature.novels.reader

import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.ApplicationInfo
import android.graphics.Color
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.util.Log
import android.view.View
import android.webkit.ConsoleMessage
import android.webkit.JavascriptInterface
import android.webkit.MimeTypeMap
import android.webkit.WebChromeClient
import android.webkit.WebResourceError
import android.webkit.WebResourceRequest
import android.webkit.WebResourceResponse
import android.webkit.WebSettings
import android.webkit.WebView
import android.webkit.WebViewClient
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import mihon.core.archive.EpubBook
import mihon.feature.novels.NovelWebHost
import mihon.feature.novels.runtime.NovelGuardedHttp
import okhttp3.Headers
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.OkHttpClient
import java.io.ByteArrayInputStream
import java.io.InputStream

/** The logcat tag of everything the reader's web view reports (console, load errors, missing bridge). */
internal const val READER_LOG_TAG = "NovelReaderWeb"

/**
 * `window.NovelHost.post(json)`: the reader's messages, handed to the main thread. R8 would drop or merge this class
 * (nothing in Kotlin calls `post`), leaving `NovelHost` without `post`: the reader then never says `ready` and the page
 * stays blank, so `proguard-rules.pro` keeps every `@JavascriptInterface` method.
 */
internal class NovelHostBridge(private val onMessage: (String) -> Unit) {
    private val main = Handler(Looper.getMainLooper())

    @JavascriptInterface
    fun post(json: String) {
        main.post { onMessage(json) }
    }
}

/**
 * Serves what the reader page asks for: its own files, the bundled fonts from assets, the imported font, an EPUB's files by zip path,
 * and a plugin's images over HTTPS with the plugin's site as referer. Everything else is refused.
 */
internal class NovelResourceServer(
    private val context: Context,
    private val client: OkHttpClient,
    private val book: () -> EpubBook?,
    private val novelId: () -> Long,
    private val site: () -> String,
    private val customFont: () -> java.io.File?,
) {
    private val guarded = NovelGuardedHttp.client(client)

    fun intercept(request: WebResourceRequest): WebResourceResponse? {
        val url = request.url
        return when {
            url.host == NovelWebHost.HOST -> local(url)
            url.scheme == "https" && request.method == "GET" -> remote(url)
            else -> notFound()
        }
    }

    private fun local(url: Uri): WebResourceResponse {
        val path = url.path.orEmpty()
        return when {
            path.startsWith("/app/") -> asset("${NovelWebHost.ASSET_DIR}/${path.removePrefix("/app/")}")
            path.startsWith("/fonts/") -> asset("${NovelWebHost.FONT_DIR}/${path.removePrefix("/fonts/")}")
            path.startsWith("/custom-font/") -> {
                val file = customFont()?.takeIf { it.name == path.removePrefix("/custom-font/") }
                if (file == null) notFound() else respond(mimeOf(file.name), file.inputStream())
            }
            path.startsWith("/book/") -> {
                val parsed = NovelWebHost.parseBook(url.toString().substringBefore('#'))
                val bytes = parsed?.takeIf { it.first == novelId() }?.let { book()?.read(it.second) }
                if (bytes == null) notFound() else respond(mimeOf(parsed.second), ByteArrayInputStream(bytes))
            }
            else -> notFound()
        }
    }

    private fun asset(path: String): WebResourceResponse = try {
        respond(mimeOf(path), context.assets.open(path))
    } catch (_: Exception) {
        notFound()
    }

    private fun remote(url: Uri): WebResourceResponse = try {
        val start = url.toString().toHttpUrl()
        val referer = site().takeIf { it.startsWith("http") }
        // Through the network guard: no loopback, private or local address, at any redirect hop
        val response = runBlocking {
            NovelGuardedHttp.get(guarded, start, MAX_REDIRECTS) { _, _ ->
                Headers.Builder().apply { referer?.let { add("Referer", it) } }.build()
            }
        }
        val body = response.body
        if (!response.isSuccessful || body == null) {
            response.close()
            notFound()
        } else {
            respond(
                body.contentType()?.let {
                    "${it.type}/${it.subtype}"
                } ?: "application/octet-stream",
                body.byteStream(),
            )
        }
    } catch (_: Exception) {
        notFound()
    }

    private companion object {
        const val MAX_REDIRECTS = 5
    }

    private fun respond(mime: String, stream: InputStream) = WebResourceResponse(
        mime,
        if (mime.startsWith("text/") || mime.contains("xml") || mime.contains("javascript")) "utf-8" else null,
        200,
        "OK",
        mapOf("Cache-Control" to "no-store"),
        stream,
    )

    private fun notFound() = WebResourceResponse(
        "text/plain",
        "utf-8",
        404,
        "Not Found",
        emptyMap(),
        ByteArrayInputStream(ByteArray(0)),
    )

    private fun mimeOf(path: String): String {
        val extension = path.substringAfterLast('.', "").lowercase()
        return when (extension) {
            "html", "htm" -> "text/html"
            "xhtml" -> "application/xhtml+xml"
            "js" -> "application/javascript"
            "css" -> "text/css"
            "svg" -> "image/svg+xml"
            "ttf" -> "font/ttf"
            "otf" -> "font/otf"
            "woff" -> "font/woff"
            "woff2" -> "font/woff2"
            else -> MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "application/octet-stream"
        }
    }
}

/** The web view that hosts `reader.html`: scripts only for that page, no file or content access, no mixed content. */
@SuppressLint("SetJavaScriptEnabled")
internal fun createReaderWebView(
    context: Context,
    server: NovelResourceServer,
    bridge: NovelHostBridge,
    highlightLabel: String,
    onHighlight: () -> Unit,
): WebView = object : WebView(context) {
    // A long press selects text with the system's menu; Highlight is added to it (the reader's own bar is off).
    override fun startActionMode(
        callback: android.view.ActionMode.Callback?,
        type: Int,
    ): android.view.ActionMode? =
        super.startActionMode(callback?.let { withHighlight(it, highlightLabel, onHighlight) }, type)

    override fun startActionMode(callback: android.view.ActionMode.Callback?): android.view.ActionMode? =
        super.startActionMode(callback?.let { withHighlight(it, highlightLabel, onHighlight) })
}.apply {
    setBackgroundColor(Color.TRANSPARENT)
    isVerticalScrollBarEnabled = false
    isHorizontalScrollBarEnabled = false
    overScrollMode = WebView.OVER_SCROLL_NEVER
    settings.apply {
        javaScriptEnabled = true
        allowFileAccess = false
        allowContentAccess = false
        mixedContentMode = WebSettings.MIXED_CONTENT_NEVER_ALLOW
        domStorageEnabled = false
        setSupportZoom(false)
        builtInZoomControls = false
        javaScriptCanOpenWindowsAutomatically = false
        setGeolocationEnabled(false)
        cacheMode = WebSettings.LOAD_NO_CACHE
    }
    if (context.applicationInfo.flags and ApplicationInfo.FLAG_DEBUGGABLE != 0) {
        WebView.setWebContentsDebuggingEnabled(true)
    }
    // The page's console, in every build: a script error or a missing bridge shows in logcat under READER_LOG_TAG.
    webChromeClient = object : WebChromeClient() {
        override fun onConsoleMessage(message: ConsoleMessage): Boolean {
            val priority = when (message.messageLevel()) {
                ConsoleMessage.MessageLevel.ERROR -> Log.ERROR
                ConsoleMessage.MessageLevel.WARNING -> Log.WARN
                else -> Log.DEBUG
            }
            Log.println(
                priority,
                READER_LOG_TAG,
                "${message.message()} (${message.sourceId()}:${message.lineNumber()})",
            )
            return true
        }
    }
    addJavascriptInterface(bridge, "NovelHost")
    webViewClient = object : WebViewClient() {
        override fun shouldInterceptRequest(view: WebView, request: WebResourceRequest) = server.intercept(request)

        override fun onPageFinished(view: WebView, url: String?) {
            // The reader's messages go through NovelHost.post; say so loudly when it is not there.
            view.evaluateJavascript("typeof (window.NovelHost && window.NovelHost.post)") {
                if (it != "\"function\"") {
                    Log.e(READER_LOG_TAG, "NovelHost.post is missing ($it) on $url: the reader cannot talk to the app")
                }
            }
        }

        override fun onReceivedError(view: WebView, request: WebResourceRequest, error: WebResourceError) {
            Log.e(READER_LOG_TAG, "${request.url} failed: ${error.errorCode} ${error.description}")
        }

        override fun onReceivedHttpError(
            view: WebView,
            request: WebResourceRequest,
            errorResponse: WebResourceResponse,
        ) {
            Log.w(READER_LOG_TAG, "${request.url} answered ${errorResponse.statusCode}")
        }

        // The reader never navigates; anything that tries is refused.
        override fun shouldOverrideUrlLoading(view: WebView, request: WebResourceRequest) = true
    }
    loadUrl(NovelWebHost.READER_URL)
}

/**
 * Keeps the system back gesture off both edges of the page's middle, so a page swipe that starts at the screen edge
 * turns the page. The system honours at most 200 dp of height per edge. Returns the undo.
 */
internal fun WebView.excludeSwipeEdges(): () -> Unit {
    if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return {}
    val density = resources.displayMetrics.density
    fun apply() {
        val edge = (EDGE_EXCLUSION_DP * density).toInt()
        val half = (MAX_EXCLUSION_DP * density / 2).toInt()
        val middle = height / 2
        val top = (middle - half).coerceAtLeast(0)
        val bottom = (middle + half).coerceAtMost(height)
        systemGestureExclusionRects = if (width > 2 * edge && bottom > top) {
            listOf(android.graphics.Rect(0, top, edge, bottom), android.graphics.Rect(width - edge, top, width, bottom))
        } else {
            emptyList()
        }
    }
    val listener = View.OnLayoutChangeListener { _, _, _, _, _, _, _, _, _ -> apply() }
    addOnLayoutChangeListener(listener)
    apply()
    return {
        removeOnLayoutChangeListener(listener)
        systemGestureExclusionRects = emptyList()
    }
}

private const val EDGE_EXCLUSION_DP = 32
private const val MAX_EXCLUSION_DP = 200

/** `window.novelReader.receive(message)`. */
internal fun WebView.sendToReader(message: JsonObject) {
    val literal = org.json.JSONObject.quote(message.toString())
    evaluateJavascript("window.novelReader && window.novelReader.receive($literal)", null)
}

private const val HIGHLIGHT_ID = 0x4C48

/**
 * The system's selection menu (copy, share, select all, translate or define from the system) with a Highlight item
 * in front, which [onHighlight] answers.
 */
private fun withHighlight(
    inner: android.view.ActionMode.Callback,
    label: String,
    onHighlight: () -> Unit,
): android.view.ActionMode.Callback = object : android.view.ActionMode.Callback2() {
    override fun onCreateActionMode(mode: android.view.ActionMode, menu: android.view.Menu): Boolean {
        val created = inner.onCreateActionMode(mode, menu)
        menu.add(android.view.Menu.NONE, HIGHLIGHT_ID, android.view.Menu.FIRST - 1, label)
            .setShowAsAction(android.view.MenuItem.SHOW_AS_ACTION_IF_ROOM)
        return created
    }

    override fun onPrepareActionMode(mode: android.view.ActionMode, menu: android.view.Menu): Boolean =
        inner.onPrepareActionMode(mode, menu)

    override fun onActionItemClicked(mode: android.view.ActionMode, item: android.view.MenuItem): Boolean {
        if (item.itemId != HIGHLIGHT_ID) return inner.onActionItemClicked(mode, item)
        onHighlight()
        mode.finish()
        return true
    }

    override fun onDestroyActionMode(mode: android.view.ActionMode) = inner.onDestroyActionMode(mode)

    override fun onGetContentRect(
        mode: android.view.ActionMode,
        view: android.view.View,
        outRect: android.graphics.Rect,
    ) {
        (inner as? android.view.ActionMode.Callback2)?.onGetContentRect(mode, view, outRect)
            ?: super.onGetContentRect(mode, view, outRect)
    }
}
