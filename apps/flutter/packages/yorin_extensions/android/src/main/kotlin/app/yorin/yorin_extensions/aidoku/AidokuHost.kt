package app.yorin.yorin_extensions.aidoku

import android.content.Context
import android.util.Log
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonObjectBuilder
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import okhttp3.Cookie
import okhttp3.Headers
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException
import java.io.InterruptedIOException
import java.nio.ByteBuffer
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * What the Rust engine asks the app for: HTTP through the app's client (cookies shared with the WebView, Cloudflare,
 * user agent), the sources' settings (`source_<id>` preferences, JSON text per key) and the log. The engine finds these
 * public methods by name over JNI (`fetch`, `get`, `set`, `log`), so they are not renamed (consumer-rules.pro).
 *
 * Mirrors apps/android/app/src/main/java/mihon/feature/aidoku/AidokuHost.kt. The request side (the script's cookies
 * stored for the host, the fetch metadata a browser sends) is that app's `JsHttp` in a smaller form, as
 * [app.yorin.yorin_extensions.host.HostHttp] does for JS sources.
 */
class AidokuHost(private val context: Context, private val network: NetworkHelper) {

    private val acceptLanguage: String by lazy {
        acceptLanguageOf(
            android.os.LocaleList.getAdjustedDefault().let { list -> (0 until list.size()).map(list::get) },
        )
    }

    /** [request] is the engine's request as JSON; the answer is `[u32 header length][header JSON][body]`. */
    fun fetch(request: String, body: ByteArray?): ByteArray = try {
        send(Json.parseToJsonElement(request).jsonObject, body)
    } catch (e: IOException) {
        failure(if (e is InterruptedIOException) "timeout" else "network", e.message ?: e.toString())
    } catch (e: IllegalArgumentException) {
        failure("invalidUrl", e.message ?: e.toString())
    } catch (e: Exception) {
        Log.w(TAG, "Aidoku request failed", e)
        failure("network", e.message ?: e.toString())
    }

    private fun send(json: JsonObject, body: ByteArray?): ByteArray {
        val url = json.string("url")?.toHttpUrlOrNull()
            ?: throw IllegalArgumentException("Invalid URL: ${json.string("url")}")
        val method = (json.string("method") ?: "GET").uppercase(Locale.ROOT)
        val headers = Headers.Builder()
        json["headers"]?.jsonArray?.forEach {
            val pair = it.jsonArray
            headers.removeAll(pair[0].jsonPrimitive.content)
            headers.addUnsafeNonAscii(pair[0].jsonPrimitive.content, pair[1].jsonPrimitive.content)
        }
        applyFetchMetadata(
            headers = headers,
            kind = json.string("fetch"),
            url = url,
            method = method,
            initiator = json.string("initiator")?.toHttpUrlOrNull(),
            site = json.string("site")?.toHttpUrlOrNull(),
        )
        val requestBody = when {
            body != null -> body.toRequestBody(headers["Content-Type"]?.toMediaTypeOrNull())
            method in METHODS_WITH_BODY -> ByteArray(0).toRequestBody(null)
            else -> null
        }
        // The script's cookie rules are stored for the host, so they win over older values (and the WebView sees them).
        val cookies = json["cookies"]?.jsonArray?.mapNotNull {
            val pair = it.jsonArray
            if (pair.size == 2) pair[0].jsonPrimitive.content to pair[1].jsonPrimitive.content else null
        }.orEmpty()
        if (cookies.isNotEmpty()) {
            network.cookieJar.saveFromResponse(
                url,
                cookies.mapNotNull { (name, value) ->
                    runCatching { Cookie.Builder().domain(url.host).path("/").name(name).value(value).build() }.getOrNull()
                },
            )
        }
        val call = Request.Builder().url(url).headers(headers.build()).method(method, requestBody).build()
        val client: OkHttpClient = network.client.newBuilder()
            .followRedirects(json["followRedirects"]?.jsonPrimitive?.booleanOrNull ?: true)
            .apply { json["timeoutMs"]?.jsonPrimitive?.longOrNull?.let { callTimeout(it, TimeUnit.MILLISECONDS) } }
            .build()
        client.newCall(call).execute().use { response ->
            val bytes = response.body.bytes()
            if (json["ensureSuccess"]?.jsonPrimitive?.booleanOrNull == true && !response.isSuccessful) {
                return failure("status", "HTTP ${response.code} from ${url.host}") {
                    put("status", response.code)
                    put("host", url.host)
                    put("url", url.toString())
                }
            }
            val header = buildJsonObject {
                put("status", response.code)
                put("url", response.request.url.toString())
                put(
                    "headers",
                    buildJsonArray {
                        response.headers.names().filter { !it.equals("Set-Cookie", true) }.forEach { name ->
                            add(
                                buildJsonArray {
                                    add(JsonPrimitive(name.lowercase(Locale.ROOT)))
                                    add(JsonPrimitive(response.headers.values(name).joinToString(", ")))
                                },
                            )
                        }
                    },
                )
                put("setCookie", JsonArray(response.headers.values("Set-Cookie").map(::JsonPrimitive)))
            }
            return encode(header, bytes)
        }
    }

    /** How a browser would make the request (JsFetch in the native app); headers already set win. */
    private fun applyFetchMetadata(
        headers: Headers.Builder,
        kind: String?,
        url: HttpUrl,
        method: String,
        initiator: HttpUrl?,
        site: HttpUrl?,
    ) {
        val (accept, mode, destination, priority) = when (kind) {
            "document" -> listOf(
                "text/html,application/xhtml+xml,application/xml;q=0.9,image/avif,image/webp,image/apng,*/*;q=0.8",
                "navigate", "document", "u=0, i",
            )
            "xhr" -> listOf("*/*", "cors", "empty", "u=1, i")
            "image" -> listOf("image/avif,image/webp,image/apng,image/svg+xml,image/*,*/*;q=0.8", "no-cors", "image", "i")
            else -> return
        }
        fun fill(name: String, value: String?) {
            if (value != null && headers[name] == null) headers[name] = value
        }
        val from = initiator ?: headers["Referer"]?.toHttpUrlOrNull() ?: site
        fill("Accept-Language", acceptLanguage.ifEmpty { null })
        fill("Accept", accept)
        if (url.isHttps) {
            fill("Sec-Fetch-Site", from?.let { relation(it, url) } ?: "none")
            fill("Sec-Fetch-Mode", mode)
            fill("Sec-Fetch-Dest", destination)
        }
        if (kind == "document") fill("Upgrade-Insecure-Requests", "1")
        fill("Priority", priority)
        if (from != null && headers["Origin"] == null) {
            val crossOriginXhr = kind == "xhr" && origin(from) != origin(url)
            if ((method != "GET" && method != "HEAD") || crossOriginXhr) headers["Origin"] = origin(from)
        }
    }

    private fun failure(kind: String, message: String, extra: (JsonObjectBuilder.() -> Unit)? = null) =
        encode(
            buildJsonObject {
                put(
                    "error",
                    buildJsonObject {
                        put("kind", kind)
                        put("message", message)
                        extra?.invoke(this)
                    },
                )
            },
            ByteArray(0),
        )

    private fun encode(header: JsonObject, body: ByteArray): ByteArray {
        val head = header.toString().toByteArray()
        return ByteBuffer.allocate(4 + head.size + body.size).putInt(head.size).put(head).put(body).array()
    }

    fun get(source: Long, key: String): String? = preferences(source).getString(key, null)

    fun set(source: Long, key: String, json: String?) {
        preferences(source).edit().apply { if (json == null) remove(key) else putString(key, json) }.apply()
    }

    fun log(line: String) {
        Log.d(TAG, line)
    }

    private fun preferences(source: Long) = context.getSharedPreferences("source_$source", Context.MODE_PRIVATE)

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

    companion object {
        private const val TAG = "YorinAidoku"
        private val METHODS_WITH_BODY = setOf("POST", "PUT", "PATCH")

        private fun relation(initiator: HttpUrl, target: HttpUrl): String = when {
            origin(initiator) == origin(target) -> "same-origin"
            registrableDomain(initiator.host) == registrableDomain(target.host) -> "same-site"
            else -> "cross-site"
        }

        private fun origin(url: HttpUrl): String =
            if (url.port == HttpUrl.defaultPort(url.scheme)) "${url.scheme}://${url.host}" else "${url.scheme}://${url.host}:${url.port}"

        /** The last two labels, as on iOS; hosts such as example.co.uk would need a public-suffix list. */
        private fun registrableDomain(host: String): String = host.split('.').takeLast(2).joinToString(".")

        /** `Accept-Language` from the preferred languages, as browsers send it: `en-US,en;q=0.9,de;q=0.8`. */
        fun acceptLanguageOf(languages: List<Locale>): String {
            val tags = mutableListOf<String>()
            languages.forEach { locale ->
                val tag = locale.toLanguageTag()
                if (tag !in tags) tags += tag
                val base = locale.language
                if (base.isNotEmpty() && base != tag && base !in tags) tags += base
            }
            return tags.take(5).mapIndexed { index, tag -> if (index == 0) tag else "$tag;q=0.${10 - index}" }.joinToString(",")
        }
    }
}
