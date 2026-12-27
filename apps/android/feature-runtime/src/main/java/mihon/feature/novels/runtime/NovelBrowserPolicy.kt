package mihon.feature.novels.runtime

import android.webkit.JavascriptInterface
import kotlinx.coroutines.CompletableDeferred
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import tachiyomi.core.common.preference.Preference
import java.io.IOException
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import java.util.Locale
import java.util.concurrent.ConcurrentHashMap

/** The hosts that load through a browser (docs/NOVELS_PLAN.md, "Browser mode"). Kept on the device only. */
interface NovelBrowserHosts {
    fun contains(host: String): Boolean
    fun add(host: String)
    fun remove(host: String)
}

class MemoryBrowserHosts : NovelBrowserHosts {
    private val hosts = ConcurrentHashMap.newKeySet<String>()
    override fun contains(host: String) = host in hosts
    override fun add(host: String) {
        hosts += host
    }
    override fun remove(host: String) {
        hosts -= host
    }
}

/** The set lives in one preference (not in backup or sync: only the app's own settings keys are). */
class PreferenceBrowserHosts(private val preference: Preference<Set<String>>) : NovelBrowserHosts {
    override fun contains(host: String) = host in preference.get()
    override fun add(host: String) = preference.set(preference.get() + host)
    override fun remove(host: String) = preference.set(preference.get() - host)
}

/** What a WebView download needs to be repeated natively: its final url, User-Agent and cookies. */
class NovelBrowserGrant(val url: String, val userAgent: String, val cookie: String?)

/** The page side: runs plugin requests and book-file downloads inside a real web view. */
interface NovelBrowserTransport {
    /** [parkUrl] is the page to run from (the one that showed the check); the host's origin when null. */
    suspend fun fetch(request: NovelHttpRequest, parkUrl: String?): NovelHttpResponse

    /**
     * Loads [url] in the host's hidden web view and waits up to 15 s for a page that is no longer a check; true when
     * it passed by itself (the site's own script ran; nothing is clicked or typed).
     */
    suspend fun passesByItself(url: String): Boolean

    /** The User-Agent of the web view (the check window's). */
    val userAgent: String

    /** Loads [url] in the host's web view and returns what its download listener saw. */
    suspend fun grant(url: String, parkUrl: String?): NovelBrowserGrant
}

/** Browser mode for plugin requests: the stored hosts, the transport and the decisions between them. */
class NovelBrowser(val policy: NovelBrowserPolicy, val transport: NovelBrowserTransport)

/**
 * When a host loads through the browser. A host enters on its own only when the check shows again for the first
 * plugin request after the user passed one ([challengePassed], then [afterReplay]); the user may also switch it by
 * hand. OPDS servers do not reach this (their client never asks), and every decision is per host.
 */
class NovelBrowserPolicy(val hosts: NovelBrowserHosts) {
    private val solved = ConcurrentHashMap.newKeySet<String>()
    private val parkUrls = ConcurrentHashMap<String, String>()

    fun useBrowser(host: String, viaPlugin: Boolean = true): Boolean =
        viaPlugin && hosts.contains(normalise(host))

    fun setEnabled(host: String, enabled: Boolean) {
        val key = normalise(host)
        if (enabled) {
            hosts.add(key)
        } else {
            hosts.remove(key)
            parkUrls.remove(key)
        }
    }

    /** The user closed the check window for [host]: the next replayed request decides. */
    fun challengePassed(host: String) {
        solved += normalise(host)
    }

    fun parkUrl(host: String): String? = parkUrls[normalise(host)]

    /**
     * A plugin request to [host] was just replayed natively. When a check window was passed since the last one and
     * this answer is a check page again (any 403/429/503 the runtime would report as a browser check, not only
     * Cloudflare's), the host enters browser mode and true is returned: the caller repeats the request
     * through the browser. The pass is used up either way.
     */
    fun afterReplay(host: String, url: String, status: Int, headers: Map<String, String>, bodyBase64: String): Boolean {
        val key = normalise(host)
        if (!solved.remove(key) || hosts.contains(key)) return false
        val check = NovelBookFileDownloader.isCheckPage(
            status,
            headers["cf-mitigated"],
            headers["server"],
            headers["content-type"],
            sample(bodyBase64),
        )
        if (!check) return false
        hosts.add(key)
        parkUrls[key] = url
        return true
    }

    companion object {
        fun normalise(host: String) = host.trimEnd('.').lowercase(Locale.ROOT)

        /** The first bytes of a base64 body as text, enough to recognise a check page. */
        fun sample(bodyBase64: String): String = runCatching {
            String(Base64.getDecoder().decode(bodyBase64.take(5464)), Charsets.UTF_8)
        }.getOrDefault("")
    }
}

/** One in-page request's token and result: only the result sent with that token is taken. */
class NovelBrowserSlot(val token: String = newToken()) {
    val result = CompletableDeferred<String>()

    fun offer(candidate: String, json: String): Boolean {
        if (!MessageDigest.isEqual(candidate.toByteArray(), token.toByteArray())) return false
        return result.complete(json)
    }

    companion object {
        private val random = SecureRandom()

        fun newToken(): String = ByteArray(24).also(random::nextBytes).joinToString("") { "%02x".format(it) }
    }
}

/** The only object the page can reach: it delivers a result for the request in flight, and nothing else. */
class NovelBrowserBridge(private val current: () -> NovelBrowserSlot?) {
    @JavascriptInterface
    fun deliver(token: String?, json: String?) {
        if (token == null || json == null) return
        current()?.offer(token, json)
    }
}

/** Judges the hidden web view's page while a check may be running. */
internal object NovelCheckProbe {
    const val WAIT_MS = 15_000L

    /**
     * [text] is the page's title and visible text. It passed when the page finished loading and no longer carries the
     * check's markers, or the site set a clearance cookie that [cookiesBefore] did not have.
     */
    fun passed(text: String, ready: Boolean, cookiesBefore: String?, cookiesNow: String?): Boolean {
        if (!ready) return false
        if (!NovelBookFileDownloader.hasCheckMarkers(text)) return text.isNotBlank()
        val before = names(cookiesBefore)
        return names(cookiesNow).any { it !in before && (it.contains("clearance") || it.startsWith("ddg")) }
    }

    private fun names(cookies: String?): Set<String> =
        cookies.orEmpty().split(';').map { it.substringBefore('=').trim().lowercase(Locale.ROOT) }
            .filter { it.isNotEmpty() }.toSet()
}

/** Reads the page's `{status,url,headers,bodyBase64}` (or `{error}`) reply. */
internal object NovelBrowserResult {
    const val MAX_BYTES = 20L * 1024 * 1024

    fun decode(json: String, maxBytes: Long = MAX_BYTES): NovelHttpResponse {
        if (json.length > maxBytes / 3 * 4 + 64 * 1024) throw IOException("response too large")
        val element = try {
            novelJson.parseToJsonElement(json) as? JsonObject
        } catch (e: Exception) {
            null
        } ?: throw IOException("the page sent an unreadable answer")
        (element["error"] as? JsonPrimitive)?.contentOrNull?.let { throw IOException(it) }
        val status = (element["status"] as? JsonPrimitive)?.intOrNull ?: throw IOException("the page sent no status")
        val body = (element["bodyBase64"] as? JsonPrimitive)?.contentOrNull.orEmpty()
        val padding = body.takeLast(2).count { it == '=' }
        if (body.length / 4L * 3 - padding > maxBytes) throw IOException("response too large")
        val headers = (element["headers"] as? JsonObject)
            ?.mapNotNull { (name, value) ->
                (value as? JsonPrimitive)?.contentOrNull?.let { name.lowercase(Locale.ROOT) to it }
            }
            ?.toMap().orEmpty()
        return NovelHttpResponse(
            status = status,
            url = (element["url"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
            headers = headers,
            bodyBase64 = body,
        )
    }
}
