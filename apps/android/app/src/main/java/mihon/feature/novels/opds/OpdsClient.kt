package mihon.feature.novels.opds

import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import java.io.File
import java.io.IOException

/**
 * Fetches OPDS pages, covers and books. A server's credentials go only to its own origin (scheme, host and port): every
 * redirect is followed here, one hop at a time, and a hop to another origin goes without them. Nothing is logged.
 */
class OpdsClient(client: OkHttpClient) {
    private val http = client.newBuilder().followRedirects(false).followSslRedirects(false).build()

    /** A catalog page; the answer's final address is the base its links resolve against. */
    suspend fun feed(url: String, access: OpdsAccess?, userAgent: String? = null): OpdsFeed =
        open(url, access, FEED_ACCEPT, userAgent).use { response ->
            val body = readText(response)
            Opds.parseFeed(body, response.request.url.toString())
        }

    /** The search template of [feed]: its own, else the one in its OpenSearch description. Null when it has none. */
    suspend fun searchTemplate(feed: OpdsFeed, access: OpdsAccess?): String? {
        val search = feed.search ?: return null
        search.template?.let { return it }
        val description = search.description ?: return null
        return open(
            description,
            access,
            "application/opensearchdescription+xml, application/xml;q=0.8, */*;q=0.1",
            null,
        )
            .use { response -> Opds.parseOpenSearch(readText(response), response.request.url.toString()) }
    }

    /** A cover or other image. */
    suspend fun image(url: String, access: OpdsAccess?, userAgent: String? = null): ByteArray =
        open(url, access, "image/*", userAgent).use { response ->
            withContext(Dispatchers.IO) { response.body.bytes() }
        }

    /** Streams a book to [target], refusing anything over 1 GB. */
    suspend fun download(url: String, access: OpdsAccess?, target: File, userAgent: String? = null) {
        open(url, access, "application/epub+zip, application/pdf, */*;q=0.5", userAgent).use { response ->
            withContext(Dispatchers.IO) {
                val body = response.body
                if (body.contentLength() > MAX_BOOK) throw OpdsException.TooLarge()
                var written = 0L
                target.outputStream().use { out ->
                    body.byteStream().use { input ->
                        val buffer = ByteArray(64 * 1024)
                        while (true) {
                            val read = input.read(buffer)
                            if (read < 0) break
                            written += read
                            if (written > MAX_BOOK) throw OpdsException.TooLarge()
                            out.write(buffer, 0, read)
                        }
                    }
                }
            }
        }
    }

    private suspend fun readText(response: Response): String = withContext(Dispatchers.IO) {
        val body = response.body
        if (body.contentLength() > MAX_FEED) throw OpdsException.Invalid("the page is too large")
        body.string()
    }

    private suspend fun open(url: String, access: OpdsAccess?, accept: String, userAgent: String?): Response {
        var target = url
        repeat(MAX_REDIRECTS + 1) {
            val parsed = target.toHttpUrlOrNull() ?: throw OpdsException.Invalid("not a URL")
            val request = Request.Builder().url(parsed).header("Accept", accept).apply {
                userAgent?.let { header("User-Agent", it) }
                access?.headerFor(target)?.let { header("Authorization", it) }
            }.build()
            val response = try {
                http.newCall(request).await()
            } catch (e: OpdsException) {
                throw e
            } catch (e: IOException) {
                throw OpdsException.Offline(parsed.host, e)
            }
            val location = response.header("Location")
            if (response.code in REDIRECTS && location != null) {
                val next = response.request.url.resolve(location)?.toString()
                response.close()
                target = next ?: throw OpdsException.Invalid("a redirect to nowhere")
                return@repeat
            }
            if (response.isSuccessful) return response
            response.close()
            throw when (response.code) {
                401, 403 -> OpdsException.Unauthorized(parsed.host)
                404 -> OpdsException.NotFound(parsed.host)
                else -> OpdsException.Http(parsed.host, response.code)
            }
        }
        throw OpdsException.Invalid("too many redirects")
    }

    companion object {
        const val FEED_ACCEPT =
            "application/atom+xml, application/opds+json, application/json;q=0.8, application/xml;q=0.5, */*;q=0.1"
        const val MAX_BOOK = 1L shl 30
        private const val MAX_FEED = 16L shl 20
        private const val MAX_REDIRECTS = 8
        private val REDIRECTS = setOf(301, 302, 303, 307, 308)
    }
}
