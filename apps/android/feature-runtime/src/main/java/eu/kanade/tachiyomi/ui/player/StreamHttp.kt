package eu.kanade.tachiyomi.ui.player

import android.content.Context
import android.net.Uri
import androidx.annotation.OptIn
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DataSource
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.OpenSubtitlesHash
import mihon.feature.media.core.SubtitleRef
import okhttp3.Headers.Companion.toHeaders
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.io.File
import java.io.IOException

/**
 * Request headers for a stream's playlist, segments, keys and subtitles. Anime hosts answer 403 without the source's
 * Referer/Origin, so every request for a stream carries them.
 */
object StreamHeaders {
    private val canonical = listOf("Referer", "Origin", "User-Agent", "Cookie", "Accept", "Accept-Language")
        .associateBy { it.lowercase() }

    /** Hop-by-hop or computed headers a source must not set. */
    private val dropped = setOf("host", "content-length", "connection", "range", "accept-encoding")

    /**
     * Blank values and [dropped] names are removed, well-known names get their usual casing (a later duplicate in
     * another case wins), and an Origin is derived from the Referer when the source gave only a Referer.
     */
    fun build(stream: MediaStream): Map<String, String> = build(stream.headers)

    fun build(headers: Map<String, String>): Map<String, String> {
        val result = linkedMapOf<String, String>()
        for ((rawName, rawValue) in headers) {
            val name = rawName.trim()
            val value = rawValue.trim()
            if (name.isEmpty() || value.isEmpty() || name.lowercase() in dropped) continue
            val key = canonical[name.lowercase()] ?: name
            result.keys.firstOrNull { it.equals(key, ignoreCase = true) }?.let { result.remove(it) }
            result[key] = value
        }
        val referer = result["Referer"]
        if (referer != null && "Origin" !in result) {
            origin(referer)?.let { result["Origin"] = it }
        }
        return result
    }

    /** `scheme://host[:port]` of [url], or null when it has no scheme and host. */
    fun origin(url: String): String? {
        val scheme = url.substringBefore("://", "")
        if (scheme.isEmpty() || scheme.any { !it.isLetterOrDigit() && it != '+' && it != '-' && it != '.' }) return null
        val authority = url.substringAfter("://").substringBefore('/').substringBefore('?').substringBefore('#')
            .substringAfter('@')
        if (authority.isEmpty()) return null
        return "${scheme.lowercase()}://${authority.lowercase()}"
    }
}

/**
 * The User-Agent of stream requests: a stream without one gets a browser's, and a host that answers 403 or 428 to it is
 * asked once more with a plain one, then remembered for the session (`docs/streaming-reliability.md`, "Plan" 3).
 */
class StreamUserAgents(private val plain: String = PLAIN) : Interceptor {
    private val plainHosts = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()

    fun isPlain(host: String) = host in plainHosts

    override fun intercept(chain: Interceptor.Chain): Response {
        val request = chain.request()
        // A stream that names its own User-Agent keeps it, whatever the host answers.
        if (request.header("User-Agent") != null) return chain.proceed(request)
        val host = request.url.host
        val base = request.newBuilder()
        if (host in plainHosts) return chain.proceed(base.header("User-Agent", plain).build())
        val response = chain.proceed(base.header("User-Agent", BROWSER).build())
        if (response.code != 403 && response.code != 428) return response
        response.close()
        plainHosts += host
        return chain.proceed(base.header("User-Agent", plain).build())
    }

    companion object {
        const val BROWSER = "Mozilla/5.0 (Linux; Android 14; Pixel 8) AppleWebKit/537.36 (KHTML, like Gecko) " +
            "Chrome/126.0.0.0 Mobile Safari/537.36"
        const val PLAIN = "Yorin"

        /** [client] with the rule first, so it runs before the client's own default User-Agent is added. */
        fun wrap(client: OkHttpClient, agents: StreamUserAgents = StreamUserAgents()): OkHttpClient =
            client.newBuilder().apply { interceptors().add(0, agents) }.build()
    }
}

/** A Media3 data source for one stream: the app's OkHttp client with the stream's headers on every request. */
@OptIn(UnstableApi::class)
fun streamDataSourceFactory(context: Context, client: OkHttpClient, stream: MediaStream): DataSource.Factory {
    val http = OkHttpDataSource.Factory(client).setDefaultRequestProperties(StreamHeaders.build(stream))
    // DefaultDataSource adds asset://, file:// and content:// (the debug player) and delegates http(s) to OkHttp.
    return DefaultDataSource.Factory(context, http)
}

/** [MediaHttp] over the app's client, for AniSkip, AniList and add-ons. */
class OkHttpMediaHttp(private val lazyClient: Lazy<OkHttpClient>) : MediaHttp {
    constructor(client: OkHttpClient) : this(lazyOf(client))

    /** The client is built on first request, so creating this costs nothing at launch. */
    constructor(network: NetworkHelper) : this(lazy { network.client })

    private val client: OkHttpClient get() = lazyClient.value

    override suspend fun get(
        url: String,
        headers: Map<String, String>,
    ): MediaHttpResponse = withContext(Dispatchers.IO) {
        val request = Request.Builder().url(url).headers(headers.toHeaders()).build()
        client.newCall(request).execute().use { MediaHttpResponse(it.code, it.body.string()) }
    }

    override suspend fun postJson(
        url: String,
        body: String,
        headers: Map<String, String>,
    ): MediaHttpResponse = withContext(Dispatchers.IO) {
        val request = Request.Builder()
            .url(url)
            .headers(headers.toHeaders())
            .post(body.toRequestBody("application/json".toMediaType()))
            .build()
        client.newCall(request).execute().use { response ->
            val headers = response.headers.associate { (name, value) -> name.lowercase() to value }
            MediaHttpResponse(response.code, response.body.string(), headers)
        }
    }

    override suspend fun postForm(
        url: String,
        fields: List<Pair<String, String>>,
        headers: Map<String, String>,
    ): MediaHttpResponse = withContext(Dispatchers.IO) {
        val form = okhttp3.MultipartBody.Builder().setType(okhttp3.MultipartBody.FORM)
            .apply { fields.forEach { (name, value) -> addFormDataPart(name, value) } }
            .build()
        val request = Request.Builder().url(url).headers(headers.toHeaders()).post(form).build()
        client.newCall(request).execute().use { MediaHttpResponse(it.code, it.body.string()) }
    }

    override suspend fun delete(url: String, headers: Map<String, String>): MediaHttpResponse =
        withContext(Dispatchers.IO) {
            val request = Request.Builder().url(url).headers(headers.toHeaders()).delete().build()
            client.newCall(request).execute().use { MediaHttpResponse(it.code, it.body.string()) }
        }

    override suspend fun propfind(url: String, body: String, headers: Map<String, String>): MediaHttpResponse =
        withContext(Dispatchers.IO) {
            val request = Request.Builder()
                .url(url)
                .headers(headers.toHeaders())
                .method("PROPFIND", body.toRequestBody("application/xml; charset=utf-8".toMediaType()))
                .build()
            client.newCall(request).execute().use { MediaHttpResponse(it.code, it.body.string()) }
        }
}

/** Downloads an external subtitle file. Ours, so it carries the stream's headers like the video requests do. */
fun interface SubtitleFetcher {
    suspend fun fetch(ref: SubtitleRef, headers: Map<String, String>): ByteArray
}

class HttpSubtitleFetcher(
    private val context: Context,
    private val client: OkHttpClient,
) : SubtitleFetcher {
    override suspend fun fetch(
        ref: SubtitleRef,
        headers: Map<String, String>,
    ): ByteArray = withContext(Dispatchers.IO) {
        val uri = Uri.parse(ref.url)
        when (uri.scheme?.lowercase()) {
            "asset" -> context.assets.open(uri.path.orEmpty().trimStart('/')).use { it.readBytes() }
            "file" -> File(uri.path.orEmpty()).readBytes()
            "content" -> context.contentResolver.openInputStream(uri)?.use { it.readBytes() }
                ?: throw IOException("Can't open ${ref.url}")
            else -> {
                val request = Request.Builder().url(ref.url).headers(StreamHeaders.build(headers).toHeaders()).build()
                client.newCall(request).execute().use { response ->
                    if (!response.isSuccessful) throw IOException("HTTP ${response.code}")
                    response.body.bytes()
                }
            }
        }
    }
}

/** The OpenSubtitles hash of a web stream: its first and last 64 KiB, two range requests. Null when it can't be read. */
class StreamHasher(private val client: OkHttpClient) {
    suspend fun hash(stream: MediaStream): String? = withContext(Dispatchers.IO) {
        val web = stream.url.startsWith("http://", true) || stream.url.startsWith("https://", true)
        if (!web) return@withContext null
        val headers = StreamHeaders.build(stream).toHeaders()
        fun range(spec: String): Pair<ByteArray, Long?>? = try {
            val request = Request.Builder().url(stream.url).headers(headers).header("Range", "bytes=$spec").build()
            client.newCall(request).execute().use { response ->
                if (response.code != 206) return@use null
                val source = response.body.source()
                source.request(OpenSubtitlesHash.CHUNK.toLong())
                val bytes = source.buffer.readByteArray(minOf(source.buffer.size, OpenSubtitlesHash.CHUNK.toLong()))
                bytes to OpenSubtitlesHash.sizeOf(response.header("Content-Range"))
            }
        } catch (e: IOException) {
            null
        }
        val (head, size) = range("0-${OpenSubtitlesHash.CHUNK - 1}") ?: return@withContext null
        val total = size ?: stream.file?.videoSize ?: return@withContext null
        val (tail, _) = range("${total - OpenSubtitlesHash.CHUNK}-${total - 1}") ?: return@withContext null
        OpenSubtitlesHash.compute(total, head, tail)
    }
}
