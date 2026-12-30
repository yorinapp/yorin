package mihon.feature.aidoku

import android.content.Context
import androidx.core.os.LocaleListCompat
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
import logcat.LogPriority
import mihon.feature.jssources.JsFetch
import mihon.feature.jssources.JsHttp
import mihon.feature.jssources.JsRequestTag
import mihon.feature.jssources.acceptLanguage
import okhttp3.Headers
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaTypeOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import tachiyomi.core.common.util.system.logcat
import java.io.IOException
import java.io.InterruptedIOException
import java.nio.ByteBuffer
import java.util.Locale
import java.util.concurrent.TimeUnit

/**
 * What the Rust engine asks the app for: HTTP through the app's client (cookies, Cloudflare, user agent), the
 * sources' settings (`source_<id>` preferences, JSON text per key) and the log. The engine finds the public methods
 * by name (proguard keeps them), so they are not renamed.
 */
class AidokuHost(private val context: Context, private val network: NetworkHelper) {

    private val client: OkHttpClient by lazy { JsHttp.clientFor(network.client) }

    private val acceptLanguage: String by lazy {
        acceptLanguage(
            LocaleListCompat.getAdjustedDefault().let { list -> (0..<list.size()).mapNotNull(list::get) },
        )
    }

    /** [request] is the engine's request as JSON; the answer is `[u32 header length][header JSON][body]`. */
    fun fetch(request: String, body: ByteArray?): ByteArray = try {
        send(Json.parseToJsonElement(request).jsonObject, body)
    } catch (e: IOException) {
        failure(e.kind(), e.message ?: e.toString())
    } catch (e: IllegalArgumentException) {
        failure("invalidUrl", e.message ?: e.toString())
    } catch (e: Exception) {
        logcat(LogPriority.WARN, e) { "Aidoku request failed" }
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
        JsFetch.of(json.string("fetch"))?.apply(
            headers = headers,
            url = url,
            method = method,
            initiator = json.string("initiator")?.toHttpUrlOrNull(),
            site = json.string("site")?.toHttpUrlOrNull(),
            acceptLanguage = acceptLanguage,
        )
        val requestBody = when {
            body != null -> body.toRequestBody(headers["Content-Type"]?.toMediaTypeOrNull())
            method in METHODS_WITH_BODY -> ByteArray(0).toRequestBody(null)
            else -> null
        }
        val cookies = json["cookies"]?.jsonArray?.mapNotNull {
            val pair = it.jsonArray
            if (pair.size == 2) pair[0].jsonPrimitive.content to pair[1].jsonPrimitive.content else null
        }.orEmpty()
        val call = Request.Builder()
            .url(url)
            .headers(headers.build())
            .method(method, requestBody)
            .tag(JsRequestTag::class.java, JsRequestTag(cookies = cookies))
            .build()
        val configured = client.newBuilder()
            .followRedirects(json["followRedirects"]?.jsonPrimitive?.booleanOrNull ?: true)
            .apply {
                json["timeoutMs"]?.jsonPrimitive?.longOrNull?.let { callTimeout(it, TimeUnit.MILLISECONDS) }
            }
            .build()
        configured.newCall(call).execute().use { response ->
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

    private fun IOException.kind(): String = if (this is InterruptedIOException) "timeout" else "network"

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
        logcat(LogPriority.DEBUG) { line }
    }

    private fun preferences(source: Long) = context.getSharedPreferences("source_$source", Context.MODE_PRIVATE)

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull

    private companion object {
        val METHODS_WITH_BODY = setOf("POST", "PUT", "PATCH")
    }
}
