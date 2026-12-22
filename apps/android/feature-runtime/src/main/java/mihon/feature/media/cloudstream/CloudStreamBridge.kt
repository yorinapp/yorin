package mihon.feature.media.cloudstream

import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import java.io.IOException

/** The companion isn't installed, or didn't answer the handshake. */
class CompanionUnavailableException(message: String = "The CloudStream add-on is not available") : IOException(message)

/** The companion answered with an error; [message] is its own short text when it sent one. */
class BridgeException(val status: Int, message: String) : IOException(message)

/** Reads the handshake: null when the companion is missing, refuses (permission) or doesn't answer. */
fun interface HandshakeSource {
    suspend fun read(): Handshake?
}

/**
 * Yorin's side of bridge interface v1: HTTP admin calls to the companion on `127.0.0.1`. The port and token come from
 * the handshake and change whenever the companion restarts: a refused connection or a 404 (the old token) asks for a
 * new handshake and repeats the call once. [onHandshake] hears each new handshake, so add-on URLs can be refreshed.
 */
class CloudStreamBridge(
    private val client: OkHttpClient,
    private val handshakes: HandshakeSource,
    private val onHandshake: suspend (Handshake) -> Unit = {},
    private val json: Json = Json { ignoreUnknownKeys = true },
) {
    private val lock = Mutex()
    private var current: Handshake? = null

    /** The handshake in use, if any call (or [connect]) has made one. */
    val handshake: Handshake? get() = current

    /** Reads a fresh handshake; throws [CompanionUnavailableException] when there is none. */
    suspend fun connect(): Handshake = renew()

    // onHandshake runs after the lock is let go: it makes bridge calls of its own, which take the lock
    private suspend fun renew(): Handshake {
        val (fresh, changed) = lock.withLock {
            val fresh = handshakes.read() ?: throw CompanionUnavailableException()
            if (fresh.apiVersion != CloudStreamContract.API_VERSION) {
                throw CompanionUnavailableException("The CloudStream add-on needs an update")
            }
            val changed = fresh != current
            current = fresh
            fresh to changed
        }
        if (changed) onHandshake(fresh)
        return fresh
    }

    private suspend fun ensure(): Handshake = current ?: renew()

    private suspend fun send(method: String, path: String, body: String? = null): String {
        var shake = ensure()
        var retried = false
        while (true) {
            val result = try {
                attempt(shake, method, path, body)
            } catch (e: CancellationException) {
                throw e
            } catch (e: CompanionUnavailableException) {
                throw e
            } catch (e: BridgeException) {
                throw e
            } catch (e: IOException) {
                if (retried) throw e
                null
            }
            if (result != null && (result.first != 404 || retried)) return finish(result.first, result.second)
            retried = true
            val renewed = renew()
            // The same token answering 404 is a real 404, not a companion that restarted
            if (result != null && renewed == shake) return finish(result.first, result.second)
            shake = renewed
        }
    }

    private suspend fun attempt(shake: Handshake, method: String, path: String, body: String?): Pair<Int, String> =
        withContext(Dispatchers.IO) { call(shake, method, path, body) }

    private suspend fun call(shake: Handshake, method: String, path: String, body: String?): Pair<Int, String> {
        val url = (shake.base + path).toHttpUrl()
        val request = Request.Builder().url(url)
            .method(method, body?.toRequestBody(JSON) ?: if (method == "POST") "".toRequestBody(JSON) else null)
            .header("Accept", "application/json")
            .build()
        return client.newCall(request).await().use { it.code to it.body.string() }
    }

    private fun finish(status: Int, text: String): String {
        if (status in 200..299) return text
        throw BridgeException(status, errorOf(text) ?: "HTTP $status")
    }

    private fun errorOf(text: String): String? = runCatching {
        ((json.parseToJsonElement(text) as? JsonObject)?.get("error") as? JsonPrimitive)?.contentOrNull
    }.getOrNull()

    private fun query(name: String, value: String) =
        okhttp3.HttpUrl.Builder().scheme("http").host("h").addQueryParameter(name, value).build().encodedQuery

    suspend fun status(): CloudStreamStatus = json.decodeFromString(send("GET", "status"))

    suspend fun repos(): List<CloudStreamRepo> =
        json.decodeFromString(ListSerializer(CloudStreamRepo.serializer()), send("GET", "repos"))

    suspend fun addRepo(url: String): CloudStreamRepo =
        json.decodeFromString(send("POST", "repos", buildJsonObject { put("url", url) }.toString()))

    suspend fun removeRepo(url: String) {
        send("DELETE", "repos?${query("url", url)}")
    }

    suspend fun install(repoUrl: String, internalName: String): CloudStreamExtension =
        json.decodeFromString(send("POST", "extensions/install", target(repoUrl, internalName)))

    suspend fun update(repoUrl: String, internalName: String): CloudStreamExtension =
        json.decodeFromString(send("POST", "extensions/update", target(repoUrl, internalName)))

    suspend fun uninstall(internalName: String) {
        val segment = okhttp3.HttpUrl.Builder().scheme("http").host("h").addPathSegment(internalName).build()
            .encodedPath.removePrefix("/")
        send("DELETE", "extensions/$segment")
    }

    suspend fun addons(): List<CloudStreamAddon> =
        json.decodeFromString(ListSerializer(CloudStreamAddon.serializer()), send("GET", "addons"))

    private fun target(repoUrl: String, internalName: String) = buildJsonObject {
        put("repoUrl", repoUrl)
        put("internalName", internalName)
    }.toString()

    private companion object {
        val JSON = "application/json; charset=utf-8".toMediaType()
    }
}
