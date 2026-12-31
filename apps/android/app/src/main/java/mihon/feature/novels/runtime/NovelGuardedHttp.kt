package mihon.feature.novels.runtime

import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.media.runtime.MediaNetworkGuard
import mihon.feature.media.runtime.MediaRepoFetcher
import okhttp3.CookieJar
import okhttp3.Headers
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.IOException

/**
 * Plugin traffic outside the JS bridge (images, book files, repository files) on [MediaNetworkGuard]: the URL is
 * checked before every hop and names resolving to a private address are refused. Redirects are followed here so each
 * hop is checked; OPDS servers are user-added and do not use this.
 */
internal object NovelGuardedHttp {

    /** [base] with its own redirects off and the DNS guard on. */
    fun client(base: OkHttpClient, cookies: Boolean = true): OkHttpClient = base.newBuilder()
        .followRedirects(false)
        .followSslRedirects(false)
        .dns(MediaNetworkGuard.dns(base.dns))
        .apply { if (!cookies) cookieJar(CookieJar.NO_COOKIES) }
        .build()

    /**
     * GET [start] on a client from [client], following at most [maxRedirects] redirects. [headers] builds each hop's
     * headers from the ones the previous hop used (so it can drop some on a cross-origin hop). The caller closes the
     * response.
     */
    suspend fun get(
        client: OkHttpClient,
        start: HttpUrl,
        maxRedirects: Int,
        headers: (url: HttpUrl, crossOrigin: Boolean) -> Headers,
    ): Response {
        var url = start
        var crossOrigin = false
        for (hop in 0..maxRedirects) {
            MediaNetworkGuard.check(url)
            val response = client.newCall(Request.Builder().url(url).headers(headers(url, crossOrigin)).build()).await()
            val location = if (response.isRedirect) response.header("Location") else null
            if (location == null) return response
            val next = url.resolve(location)
            response.close()
            if (next == null) throw IOException("redirect to an address that is not http or https")
            if (!crossOrigin) crossOrigin = !sameOrigin(start, next)
            url = next
        }
        throw IOException("too many redirects")
    }

    fun sameOrigin(a: HttpUrl, b: HttpUrl): Boolean =
        a.scheme == b.scheme && a.host == b.host && a.port == b.port
}

/** Repository indexes, plugin scripts and icons: the media fetcher's, with every redirect hop checked. */
internal class NovelRepoFetcher(base: OkHttpClient) : MediaRepoFetcher {
    private val client = NovelGuardedHttp.client(base)

    override suspend fun fetch(url: String): ByteArray = withContext(Dispatchers.IO) {
        val start = url.toHttpUrlOrNull() ?: throw IOException("invalid URL $url")
        val busted = start.newBuilder().addQueryParameter("_", System.currentTimeMillis().toString()).build()
        NovelGuardedHttp.get(client, busted, 5) { _, _ -> Headers.Builder().add("Cache-Control", "no-cache").build() }
            .use { response ->
                if (!response.isSuccessful) {
                    val address = response.request.url.newBuilder().removeAllQueryParameters("_").build()
                    throw checkError(
                        address,
                        response.code,
                        response.header("cf-mitigated"),
                        response.header("server"),
                        response.peekBody(PAGE_SNIFF_BYTES).string(),
                    ) ?: IOException("HTTP ${response.code}")
                }
                response.body.bytes()
            }
    }

    companion object {
        private const val PAGE_SNIFF_BYTES = 16384L

        /**
         * A repository or script address that answers with a browser check is a `Challenge` at that address (the app
         * offers its web view), and one that answers with the site's block page is `Blocked`; any other status is a
         * plain error (null).
         */
        internal fun checkError(
            address: HttpUrl,
            status: Int,
            mitigated: String?,
            server: String?,
            page: String,
        ): NovelRuntimeException? = when {
            status !in 520..527 && NovelBookFileDownloader.isBlockPage(mitigated, page) ->
                NovelRuntimeException.Blocked("${address.host} refused the request.", address.toString())
            NovelBookFileDownloader.looksLikeChallenge(status, mitigated, server, page) ->
                NovelRuntimeException.Challenge("Blocked by a browser check at $address", address.toString())
            else -> null
        }
    }
}
