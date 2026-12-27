package mihon.feature.novels.runtime

import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.job
import kotlinx.coroutines.withContext
import okhttp3.Headers
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Response
import java.io.File
import java.io.IOException
import kotlin.coroutines.coroutineContext

/** Why a book file was not kept, besides the plugin error kinds. */
class NovelBookFileException(
    val reason: Reason,
    message: String,
    /** For [Reason.WebPage]: the final host and HTTP status. */
    val host: String? = null,
    val status: Int? = null,
) : IOException(message) {
    enum class Reason { TooLarge, WebPage, Archive, Unknown }
}

/** A checked temporary file and the format its content showed. */
internal class DownloadedBook(val file: File, val format: String)

/**
 * Downloads one plugin book file natively, never through JS (docs/NOVELS_PLAN.md, "Book files", Download): a streamed
 * GET to a temporary file in [tempDir], the entry's headers, a `Referer` of the plugin's site when it has none, the
 * site's cookies only to the site's host and its subdomains, at most 5 redirects each checked by the network guard,
 * `authorization` dropped on a cross-origin hop, 500 MiB at most, and the format detected from the finished file (the hint is never trusted).
 * A failure or cancel deletes the temporary file.
 *
 * [base] is the app's client (its cookie jar is read for the site's cookies, never written) without the Cloudflare
 * solver.
 */
internal class NovelBookFileDownloader(
    private val base: OkHttpClient,
    private val tempDir: File,
    private val maxBytes: Long = MAX_BYTES,
    private val browser: NovelBrowser? = null,
) {
    private val client = NovelGuardedHttp.client(base, cookies = false)

    /** Deletes the temporary files a crash or kill left behind. */
    fun deleteStale() {
        tempDir.listFiles { file -> file.name.endsWith(SUFFIX) }?.forEach { it.delete() }
    }

    /** [onProgress] gets the bytes so far and the total when the server said it. */
    suspend fun download(
        entry: NovelBookFile,
        site: String,
        onProgress: (bytes: Long, total: Long?) -> Unit = { _, _ -> },
    ): DownloadedBook = try {
        downloadOnce(entry, site, onProgress)
    } catch (e: NovelRuntimeException.Challenge) {
        // The file's address answered with a check or waiting page: let the web view open it and wait for the file,
        // as a browser would. Only when that fails does the check go back to the download flow (the visible window).
        if (browser?.transport == null) throw e
        try {
            downloadOnce(entry, site, onProgress, forceBrowser = true)
        } catch (c: kotlinx.coroutines.CancellationException) {
            throw c
        } catch (_: Exception) {
            throw e
        }
    } catch (e: NovelRuntimeException.Http) {
        // 401/403/429 without a check page: many file hosts only serve the browser that visited the site. Once more
        // through the web view's download (its cookies and User-Agent) with the same cap, signature and import; the
        // host does not enter browser mode, and a failed retry reports the browser path's error.
        val host = entry.url.toHttpUrlOrNull()?.host
        if (e.status !in REFUSED || browser?.transport == null || host == null) throw e
        downloadOnce(entry, site, onProgress, forceBrowser = true)
    }

    private suspend fun downloadOnce(
        entry: NovelBookFile,
        site: String,
        onProgress: (bytes: Long, total: Long?) -> Unit,
        forceBrowser: Boolean = false,
    ): DownloadedBook = withContext(Dispatchers.IO) {
        val url = entry.url.toHttpUrlOrNull() ?: throw IOException("invalid URL")
        entry.size?.takeIf { it > maxBytes }?.let { throw tooLarge() }
        tempDir.mkdirs()
        val temp = File.createTempFile("plugin-", SUFFIX, tempDir)
        try {
            // A browser-mode host: its web view fetches the file's address, then the download is repeated natively with
            // the web view's cookies and User-Agent.
            val grant = browser?.takeIf { forceBrowser || it.policy.useBrowser(url.host) }
                ?.transport?.grant(entry.url, browser.policy.parkUrl(url.host))
            val start = grant?.url?.toHttpUrlOrNull() ?: url
            val response = NovelGuardedHttp.get(client, start, MAX_REDIRECTS) { hop, crossOrigin ->
                headersFor(entry, site, hop, crossOrigin, grant, start)
            }
            val cancel = coroutineContext.job.invokeOnCompletion(onCancelling = true) { response.close() }
            try {
                response.use { stream(it, temp, onProgress) }
            } finally {
                cancel.dispose()
            }
            coroutineContext.ensureActive()
            val format = when (val detected = NovelBookDetector.detect(temp)) {
                is NovelBookDetector.Result.Format -> detected.format
                NovelBookDetector.Result.Html -> throw NovelBookFileException(
                    NovelBookFileException.Reason.WebPage,
                    "web page",
                    response.request.url.host,
                    response.code,
                )
                NovelBookDetector.Result.Archive -> throw NovelBookFileException(
                    NovelBookFileException.Reason.Archive,
                    "an archive that is not a book",
                )
                NovelBookDetector.Result.Unknown -> throw NovelBookFileException(
                    NovelBookFileException.Reason.Unknown,
                    "unknown file type",
                )
            }
            DownloadedBook(temp, format)
        } catch (e: Throwable) {
            temp.delete()
            throw e
        }
    }

    private suspend fun stream(response: Response, temp: File, onProgress: (Long, Long?) -> Unit) {
        val body = response.body
        if (!response.isSuccessful) {
            val page = runCatching {
                val source = body.source()
                source.request(PAGE_SNIFF_BYTES)
                source.buffer.snapshot(minOf(PAGE_SNIFF_BYTES, source.buffer.size).toInt()).utf8()
            }.getOrDefault("")
            // Any 403/503 web page is a check (a waiting or ad page too), as on desktop: the flow passes it in the
            // web view and retries with its cookies.
            if (isCheckPage(
                    response.code,
                    response.header("cf-mitigated"),
                    response.header("server"),
                    response.header("content-type"),
                    page,
                )
            ) {
                throw NovelRuntimeException.Challenge("HTTP ${response.code}", response.request.url.toString())
            }
            // Not Cloudflare's origin errors (520 to 527, the site is down): their pages carry a block mark too.
            if (response.code !in 520..527 && isBlockPage(response.header("cf-mitigated"), page)) {
                throw NovelRuntimeException.Blocked(
                    NovelRuntimeException.BLOCKED_MESSAGE,
                    response.request.url.toString(),
                )
            }
            throw NovelRuntimeException.Http("HTTP ${response.code}", response.code)
        }
        val total = body.contentLength().takeIf { it >= 0 }
        if (total != null && total > maxBytes) throw tooLarge()
        var received = 0L
        body.source().use { source ->
            temp.outputStream().buffered().use { out ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    coroutineContext.ensureActive()
                    val read = source.read(buffer)
                    if (read < 0) break
                    received += read
                    if (received > maxBytes) throw tooLarge()
                    out.write(buffer, 0, read)
                    onProgress(received, total)
                }
            }
        }
        onProgress(received, total ?: received)
    }

    private fun headersFor(
        entry: NovelBookFile,
        site: String,
        url: HttpUrl,
        crossOrigin: Boolean,
        grant: NovelBrowserGrant? = null,
        start: HttpUrl? = null,
    ): Headers {
        val builder = Headers.Builder()
        entry.headers.forEach { (name, value) ->
            if (crossOrigin && name.equals("authorization", ignoreCase = true)) return@forEach
            if (name.equals("cookie", ignoreCase = true) || name.equals("host", ignoreCase = true)) return@forEach
            builder.set(name, value)
        }
        if (entry.headers.keys.none { it.equals("referer", ignoreCase = true) } && site.isNotBlank()) {
            builder.set("Referer", site)
        }
        val siteHost = site.toHttpUrlOrNull()?.host
        if (siteHost != null && (url.host == siteHost || url.host.endsWith(".$siteHost"))) {
            val cookies = base.cookieJar.loadForRequest(url)
            if (cookies.isNotEmpty()) builder.set("Cookie", cookies.joinToString("; ") { "${it.name}=${it.value}" })
        }
        if (grant != null && start != null && url.host == start.host) {
            builder.set("User-Agent", grant.userAgent)
            grant.cookie?.takeIf { it.isNotBlank() }?.let { builder.set("Cookie", it) }
        }
        return builder.build()
    }

    private fun tooLarge() = NovelBookFileException(NovelBookFileException.Reason.TooLarge, "file is too large")

    companion object {
        const val MAX_BYTES = 500L * 1024 * 1024
        const val MAX_REDIRECTS = 5
        private val REFUSED = setOf(401, 403, 429)
        private const val SUFFIX = ".part"
        private const val PAGE_SNIFF_BYTES = 4096L

        private val CHALLENGE_PAGE = Regex(
            "just a moment|cf-chl|challenge-platform|attention required|captcha|ddos-guard|" +
                "enable javascript and cookies",
        )

        private val CHECK_MARKS = listOf("just a moment", "cf-chl", "challenge-platform", "turnstile")
        private val BLOCK_MARKS = listOf(
            "sorry, you have been blocked",
            "you are unable to access",
            "cf-error-details",
            "error code: 1020",
            "access denied | ",
        )

        /**
         * Cloudflare's refusal page ("Sorry, you have been blocked", error 1020): titled "Attention Required!" like a
         * check, but nothing passes it. Never with `cf-mitigated: challenge` or a check's marks
         * (contracts/fixtures/novels/cloudflare, `isBlockPage` in runtime.js).
         */
        internal fun isBlockPage(mitigated: String?, page: String): Boolean {
            if (mitigated.equals("challenge", ignoreCase = true)) return false
            val head = page.take(16384).lowercase()
            if (CHECK_MARKS.any { it in head }) return false
            return BLOCK_MARKS.any { it in head }
        }

        /** True when [text] (a page's title and visible text) carries a check's markers, and is no block page. */
        internal fun hasCheckMarkers(text: String): Boolean =
            CHALLENGE_PAGE.containsMatchIn(text.take(4000).lowercase()) && !isBlockPage(null, text)

        /** A browser check: the same test as the runtime's (403/429/503 with a challenge header, page or server). */
        internal fun looksLikeChallenge(status: Int, mitigated: String?, server: String?, page: String): Boolean {
            if (status != 403 && status != 429 && status != 503) return false
            if (mitigated != null) return true
            if (isBlockPage(mitigated, page)) return false
            return CHALLENGE_PAGE.containsMatchIn(page.take(4000).lowercase()) ||
                (server.orEmpty().lowercase().contains("cloudflare") && status != 429)
        }

        /**
         * The runtime's own test for a plugin's request (`looksLikeChallenge` in runtime.js): [looksLikeChallenge], or
         * any other 403/503 that answers with a web page, which is a protection page and not an API's error. The native
         * download uses it too (`judge_native` on desktop).
         */
        internal fun isCheckPage(
            status: Int,
            mitigated: String?,
            server: String?,
            contentType: String?,
            page: String,
        ): Boolean {
            if (looksLikeChallenge(status, mitigated, server, page)) return true
            if ((status != 403 && status != 503) || isBlockPage(mitigated, page)) return false
            val head = page.take(4000).trimStart().lowercase()
            return contentType.orEmpty().lowercase().contains("text/html") ||
                head.startsWith("<!doctype html") || head.startsWith("<html")
        }
    }
}
