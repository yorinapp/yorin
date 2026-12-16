package mihon.feature.media.stremio.importer

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse
import java.io.IOException
import java.net.URLEncoder
import java.net.UnknownHostException
import java.time.Instant
import java.time.format.DateTimeParseException

/** Why talking to Stremio failed; the screens turn each into a sentence. */
sealed class StremioAccountException(message: String) : IOException(message) {
    /** The session was ended on Stremio's side (or the key is wrong): sign in again. */
    class SessionEnded : StremioAccountException("The Stremio session ended")

    /** The link code ran out (10 minutes) or was refused. */
    class CodeExpired : StremioAccountException("The link code expired")

    class Offline : StremioAccountException("Offline")

    class Unreachable : StremioAccountException("Stremio could not be reached")

    /** Stremio answered with an error. */
    class Api(message: String) : StremioAccountException(message)
}

/** A code to show: the user enters it on stremio.com. */
data class StremioLinkCode(val code: String, val link: String)

/** One library item as read, with the name and time it had even when it is skipped. */
data class StremioFetchedItem(
    val item: StremioImportRules.Item,
    val name: String?,
    val mtime: Long?,
)

/**
 * What the import needs from Stremio's account API; the real one is [StremioAccountClient], tests and the debug demo
 * use stubs. Read-only: the only writes are the link code and `logout`.
 */
interface StremioAccountApi {
    suspend fun createLink(): StremioLinkCode

    /** The session key once the code is confirmed; null while the user has not confirmed yet. */
    suspend fun readLink(code: String): String?

    suspend fun email(authKey: String): String

    /** Every library item the first time ([since] null), else only items changed after [since]. */
    suspend fun libraryItems(authKey: String, since: Long?): List<StremioFetchedItem>

    suspend fun addonCollection(authKey: String): JsonObject

    suspend fun logout(authKey: String)
}

/** Stremio's API (`docs/stremio-import.md`, "Logic"): link code on `link.stremio.com`, the rest on `api.strem.io`. */
class StremioAccountClient(private val http: MediaHttp) : StremioAccountApi {

    override suspend fun createLink(): StremioLinkCode {
        val result = get("$LINK_BASE/create?type=Create")["result"] as? JsonObject
        val code = result.string("code")?.takeIf(String::isNotEmpty)
            ?: throw StremioAccountException.Api("Stremio didn't give a code.")
        return StremioLinkCode(code, result.string("link") ?: "https://link.stremio.com/")
    }

    override suspend fun readLink(code: String): String? {
        val root = get("$LINK_BASE/read?type=Read&code=${URLEncoder.encode(code, "UTF-8")}")
        val error = root["error"]
        if (error != null && error !is JsonNull) {
            // 101: not confirmed yet. Anything else ends the attempt.
            if ((error as? JsonObject)?.get("code").asInt() == NOT_CONFIRMED) return null
            throw StremioAccountException.CodeExpired()
        }
        val result = root["result"] as? JsonObject
        return (result.string("authKey") ?: result.string("auth_key"))?.takeIf(String::isNotEmpty)
    }

    override suspend fun email(authKey: String): String =
        (
            call(
                "getUser",
                buildJsonObject {
                    put("type", "GetUser")
                    put("authKey", authKey)
                },
            ) as? JsonObject
            )
            .string("email").orEmpty()

    override suspend fun libraryItems(authKey: String, since: Long?): List<StremioFetchedItem> {
        val raw = mutableListOf<JsonElement>()
        if (since != null) {
            val meta = call(
                "datastoreMeta",
                buildJsonObject {
                    put("type", "DatastoreMeta")
                    put("authKey", authKey)
                    put("collection", "libraryItem")
                },
            ) as? JsonArray
            val changed = meta.orEmpty().mapNotNull { pair ->
                val list = pair as? JsonArray ?: return@mapNotNull null
                val id = (list.getOrNull(0) as? JsonPrimitive)?.takeIf { it.isString }?.content
                    ?: return@mapNotNull null
                val time = list.getOrNull(1)?.let(::time)
                id.takeIf { time == null || time > since }
            }
            changed.chunked(CHUNK).forEach { ids ->
                val part = call(
                    "datastoreGet",
                    buildJsonObject {
                        put("type", "DatastoreGet")
                        put("authKey", authKey)
                        put("collection", "libraryItem")
                        put("ids", buildJsonArray { ids.forEach { add(JsonPrimitive(it)) } })
                        put("all", false)
                    },
                )
                raw += (part as? JsonArray).orEmpty()
            }
        } else {
            val all = call(
                "datastoreGet",
                buildJsonObject {
                    put("type", "DatastoreGet")
                    put("authKey", authKey)
                    put("collection", "libraryItem")
                    put("ids", JsonArray(emptyList()))
                    put("all", true)
                },
            )
            raw += (all as? JsonArray).orEmpty()
        }
        return raw.map { element ->
            val obj = element as? JsonObject
            StremioFetchedItem(
                item = StremioImportRules.classify(element),
                name = obj.string("name")?.takeIf(String::isNotEmpty) ?: obj.string("_id"),
                mtime = obj?.get("_mtime")?.let(::time),
            )
        }
    }

    override suspend fun addonCollection(authKey: String): JsonObject =
        call(
            "addonCollectionGet",
            buildJsonObject {
                put("type", "AddonCollectionGet")
                put("authKey", authKey)
                put("update", true)
            },
        ) as? JsonObject ?: JsonObject(emptyMap())

    override suspend fun logout(authKey: String) {
        try {
            call(
                "logout",
                buildJsonObject {
                    put("type", "Logout")
                    put("authKey", authKey)
                },
            )
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // The key is deleted either way.
        }
    }

    private suspend fun get(url: String): JsonObject = parse(request { http.get(url, emptyMap()) })

    /** One `api.strem.io` call; the answer's `result`. */
    private suspend fun call(method: String, body: JsonObject): JsonElement? {
        val root = parse(
            request {
                http.postJson("$API_BASE/$method", body.toString(), mapOf("Content-Type" to "application/json"))
            },
        )
        val error = root["error"]
        if (error != null && error !is JsonNull) {
            val obj = error as? JsonObject
            val text = obj.string("message") ?: (error as? JsonPrimitive)?.takeIf { it.isString }?.content
                ?: "Stremio refused the request."
            if (obj?.get("code").asInt() == 1 || text.contains("session", ignoreCase = true)) {
                throw StremioAccountException.SessionEnded()
            }
            throw StremioAccountException.Api(text)
        }
        return root["result"]?.takeIf { it !is JsonNull }
    }

    private suspend fun request(block: suspend () -> MediaHttpResponse): MediaHttpResponse = try {
        block()
    } catch (e: CancellationException) {
        throw e
    } catch (_: UnknownHostException) {
        throw StremioAccountException.Offline()
    } catch (_: IOException) {
        throw StremioAccountException.Unreachable()
    }

    private fun parse(response: MediaHttpResponse): JsonObject {
        if (response.status == 401 || response.status == 403) throw StremioAccountException.SessionEnded()
        return try {
            Json.parseToJsonElement(response.body) as? JsonObject
        } catch (_: IllegalArgumentException) {
            null
        } ?: throw StremioAccountException.Unreachable()
    }

    private fun JsonObject?.string(key: String): String? =
        (this?.get(key) as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.content

    private fun JsonElement?.asInt(): Int? = (this as? JsonPrimitive)?.intOrNull

    /** A change time: ISO text, or milliseconds. */
    private fun time(element: JsonElement): Long? {
        val primitive = element as? JsonPrimitive ?: return null
        if (primitive is JsonNull) return null
        if (!primitive.isString) return primitive.longOrNull
        return try {
            Instant.parse(primitive.content).toEpochMilli()
        } catch (_: DateTimeParseException) {
            null
        }
    }

    companion object {
        const val LINK_BASE = "https://link.stremio.com/api/v2"
        const val API_BASE = "https://api.strem.io/api"

        /** `datastoreGet` takes this many ids at a time. */
        const val CHUNK = 200

        /** `read` answers this until the user confirms the code. */
        private const val NOT_CONFIRMED = 101
    }
}

/** The link flow's polling: asks every interval until a key comes, the attempt ends or the timeout passes. */
object StremioLinking {
    const val INTERVAL_MS = 2_000L
    const val TIMEOUT_MS = 600_000L

    /** The session key; throws [StremioAccountException.CodeExpired] when [timeoutMs] passes first. */
    suspend fun waitForKey(
        api: StremioAccountApi,
        code: String,
        intervalMs: Long = INTERVAL_MS,
        timeoutMs: Long = TIMEOUT_MS,
        sleep: suspend (Long) -> Unit = { delay(it) },
    ): String {
        var waited = 0L
        while (waited < timeoutMs) {
            try {
                api.readLink(code)?.let { return it }
            } catch (e: CancellationException) {
                throw e
            } catch (e: StremioAccountException.CodeExpired) {
                throw e
            } catch (_: Exception) {
                // A dropped connection or a hiccup on Stremio's side: the next poll tries again.
            }
            sleep(intervalMs)
            waited += intervalMs
        }
        throw StremioAccountException.CodeExpired()
    }
}
