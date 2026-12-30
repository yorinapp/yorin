package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import okhttp3.Cookie
import okhttp3.Headers
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import okhttp3.Response
import java.util.Base64
import java.util.Locale

/**
 * A JavaScript source's HTTP request, sent through the app's OkHttp client, the one extensions use: the same cookie jar
 * (shared with the WebView) and the Cloudflare interceptor, as the native Android app's JS runtime does
 * (apps/android/app/src/main/java/mihon/feature/jssources/JsHttp.kt: `buildRequest`, `send` and `JsInterceptor`).
 *
 * `http` `{url, method, headers, bodyBase64?, cookies: [[name, value]]}` answers one hop (redirects are not followed, so
 * the caller can check every address): `{status, url, headers, bodyBase64}` with lower-case header names.
 */
class HostHttp(private val network: NetworkHelper) {

    fun send(args: JsonObject): JsonElement {
        val request = buildRequest(args)
        val cookies = cookiesOf(args)
        if (cookies.isNotEmpty()) {
            // JsInterceptor: the script's cookie rules are stored for the host, so they win over older values.
            network.cookieJar.saveFromResponse(request.url, cookies.mapNotNull { (name, value) -> cookie(request.url.host, name, value) })
        }
        return client()
            .newCall(request).execute().use(::encode)
    }

    /** The app's client without redirects, built once: a new builder per request cost time and gave each its own state. */
    private var plain: Pair<OkHttpClient, OkHttpClient>? = null

    @Synchronized
    private fun client(): OkHttpClient {
        val base = network.client
        plain?.let { (from, built) -> if (from === base) return built }
        return base.newBuilder().followRedirects(false).followSslRedirects(false).build().also { plain = base to it }
    }

    /** `cookies` `{url, set?: [[name, value]]}`: stores the cookies, answers the `Cookie` header the jar has for [url]. */
    fun cookies(args: JsonObject): JsonElement {
        val url = args.string("url").toHttpUrlOrNull() ?: throw HostException("badRequest", "bad url")
        val set = cookiesOf(args, "set")
        if (set.isNotEmpty()) network.cookieJar.saveFromResponse(url, set.mapNotNull { (name, value) -> cookie(url.host, name, value) })
        return JsonPrimitive(network.cookieJar.loadForRequest(url).joinToString("; ") { "${it.name}=${it.value}" })
    }

    /**
     * Native `ExtensionDetailsViewModel.clearCookies`: removes the cookies the app's jar holds for each of [urls] (a
     * source's address) and answers how many it removed. An address that does not parse or fails counts none.
     */
    fun clearCookies(urls: List<String>): Int = urls.filter { it.isNotEmpty() }.distinct().sumOf { address ->
        val url = address.toHttpUrlOrNull() ?: return@sumOf 0
        try {
            network.cookieJar.remove(url)
        } catch (e: Exception) {
            0
        }
    }

    companion object {
        private val METHODS_WITH_BODY = setOf("POST", "PUT", "PATCH")

        private fun cookie(host: String, name: String, value: String): Cookie? =
            runCatching { Cookie.Builder().domain(host).path("/").name(name).value(value).build() }.getOrNull()

        private fun cookiesOf(args: JsonObject, key: String = "cookies"): List<Pair<String, String>> =
            (args[key] as? JsonArray).orEmpty().mapNotNull { pair ->
                val list = pair as? JsonArray ?: return@mapNotNull null
                val name = (list.getOrNull(0) as? JsonPrimitive)?.content
                val value = (list.getOrNull(1) as? JsonPrimitive)?.content
                if (name != null && value != null) name to value else null
            }

        /** JsHttp.buildRequest without the fetch metadata, which the Dart side has already added to the headers. */
        fun buildRequest(args: JsonObject): Request {
            val urlText = args.string("url")
            val url = urlText.toHttpUrlOrNull() ?: throw HostException("badRequest", "Invalid URL: $urlText")
            val headers = Headers.Builder()
            (args["headers"] as? JsonObject)?.forEach { (name, value) ->
                val text = (value as? JsonPrimitive)?.content ?: return@forEach
                headers.removeAll(name)
                headers.addUnsafeNonAscii(name, text)
            }
            val bytes = args.stringOrNull("bodyBase64")?.let { Base64.getMimeDecoder().decode(it) }
            val method = (args.stringOrNull("method") ?: "GET").uppercase(Locale.ROOT)
            val body = when {
                bytes != null -> bytes.toRequestBody(headers["Content-Type"]?.toMediaTypeOrNull())
                method in METHODS_WITH_BODY -> ByteArray(0).toRequestBody(null)
                else -> null
            }
            return Request.Builder().url(url).headers(headers.build()).method(method, body).build()
        }

        /** JsHttp.send's answer: the status, the final address, the headers (first value, lower case) and the body. */
        fun encode(response: Response): JsonObject = buildJsonObject {
            put("status", response.code)
            put("url", response.request.url.toString())
            put(
                "headers",
                buildJsonObject {
                    for (name in response.headers.names()) {
                        put(name.lowercase(Locale.ROOT), response.headers.values(name).first())
                    }
                },
            )
            put("bodyBase64", Base64.getEncoder().encodeToString(response.body.bytes()))
        }
    }
}
