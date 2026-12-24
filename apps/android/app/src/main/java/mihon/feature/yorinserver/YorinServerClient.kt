package mihon.feature.yorinserver

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.put
import mihon.feature.media.cloudstream.CloudStreamAddon
import mihon.feature.media.cloudstream.CloudStreamExtension
import mihon.feature.media.cloudstream.CloudStreamRepo
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.core.MediaHttpResponse
import mihon.feature.yorinserver.YorinServerRules.Answer
import mihon.feature.yorinserver.YorinServerRules.ServerInfo
import mihon.feature.yorinserver.YorinServerRules.State
import java.io.IOException

/** The server answered a call with an error ([status] 0 for an error of the Mihon extension host). */
class YorinServerException(val status: Int, message: String, val code: String? = null) : IOException(message)

/** A repository of the server's Mihon extension host: its signer and the extensions it offers. */
@Serializable
data class MihonRepo(val store: MihonStore, val extensions: List<MihonAvailable> = emptyList())

@Serializable
data class MihonStore(val indexUrl: String = "", val name: String = "", val signingKey: String = "")

@Serializable
data class MihonAvailable(
    val name: String,
    val pkg: String,
    val apkUrl: String,
    val versionName: String = "",
    val lang: String = "",
)

/** An extension installed on the server's Mihon host. */
@Serializable
data class MihonInstalled(
    val pkgName: String,
    val name: String,
    val versionName: String = "",
    val lang: String = "",
    val sources: List<YorinMihonSourceRecord> = emptyList(),
)

/**
 * Talks to one Yorin server: the connection check (`yorin.json` then one probe under the token), Bridge v1 for
 * CloudStream repositories and extensions, and the Mihon host's `mihon/call`. Suwayomi has its own client.
 */
class YorinServerClient(private val http: MediaHttp) {

    private val json = Json { ignoreUnknownKeys = true }

    /** [info] is null unless the server was read. */
    class Check(val state: State, val info: ServerInfo.Read?)

    suspend fun check(baseUrl: String, token: String?, savedRemoteId: String?): Check {
        val urls = YorinServerRules.Urls(baseUrl, token.orEmpty())
        val info = answer { http.get(urls.info, ACCEPT) }
        val read = if (info.status == 200) YorinServerRules.parseInfo(info.body) as? ServerInfo.Read else null
        val sameServer = savedRemoteId == null || read?.remoteId == null || savedRemoteId == read.remoteId
        val probe = if (read != null && !read.needsUpdate && token != null && sameServer) {
            YorinServerRules.probeEngine(read)?.let { probe(urls, it) }
        } else {
            null
        }
        return Check(YorinServerRules.state(savedRemoteId, token != null, info, probe), read)
    }

    private suspend fun probe(urls: YorinServerRules.Urls, engine: String): Answer = answer {
        when (engine) {
            YorinServerRules.CLOUDSTREAM -> http.get(urls.bridgeStatus, ACCEPT)
            YorinServerRules.SUWAYOMI -> http.postJson(
                urls.suwayomiGraphql,
                """{"query":"{ aboutServer { version } }"}""",
                ACCEPT,
            )
            else -> http.postJson(urls.mihonCall, """{"method":"installed","args":{}}""", ACCEPT)
        }
    }

    private suspend fun answer(block: suspend () -> MediaHttpResponse): Answer = try {
        withTimeout(CHECK_TIMEOUT_MS) { block() }.let { Answer(it.status, it.body) }
    } catch (e: CancellationException) {
        if (e is TimeoutCancellationException) Answer(null) else throw e
    } catch (_: IOException) {
        Answer(null)
    }

    private suspend fun call(block: suspend () -> MediaHttpResponse): String {
        val response = try {
            withTimeout(CALL_TIMEOUT_MS) { block() }
        } catch (_: TimeoutCancellationException) {
            throw IOException("The server did not answer")
        }
        if (response.status !in 200..299) {
            throw YorinServerException(response.status, errorOf(response.body) ?: "HTTP ${response.status}")
        }
        return response.body
    }

    private fun errorOf(text: String): String? = runCatching {
        ((json.parseToJsonElement(text) as? JsonObject)?.get("error") as? JsonPrimitive)?.contentOrNull
    }.getOrNull()

    /** The text a repository address answers (not a call to the server). */
    suspend fun fetchText(url: String): String = call { http.get(url, ACCEPT) }

    suspend fun repos(urls: YorinServerRules.Urls): List<CloudStreamRepo> = json.decodeFromString(
        ListSerializer(CloudStreamRepo.serializer()),
        call { http.get(urls.bridgeRepos, ACCEPT) },
    )

    suspend fun addRepo(urls: YorinServerRules.Urls, url: String): CloudStreamRepo = json.decodeFromString(
        call { http.postJson(urls.bridgeRepos, buildJsonObject { put("url", url) }.toString(), ACCEPT) },
    )

    suspend fun removeRepo(urls: YorinServerRules.Urls, url: String) {
        call { http.delete(urls.bridgeRepos + "?url=" + encode(url), ACCEPT) }
    }

    suspend fun install(urls: YorinServerRules.Urls, repoUrl: String, internalName: String): CloudStreamExtension =
        json.decodeFromString(
            call {
                http.postJson(
                    urls.bridge("extensions/install"),
                    buildJsonObject {
                        put("repoUrl", repoUrl)
                        put("internalName", internalName)
                    }.toString(),
                    ACCEPT,
                )
            },
        )

    suspend fun uninstall(urls: YorinServerRules.Urls, internalName: String) {
        call { http.delete(urls.bridge("extensions/" + encode(internalName)), ACCEPT) }
    }

    /** The installed extensions that loaded, each with its "use for other titles" setting when the engine has one. */
    suspend fun addonList(urls: YorinServerRules.Urls): List<CloudStreamAddon> = json.decodeFromString(
        ListSerializer(CloudStreamAddon.serializer()),
        call { http.get(urls.bridgeAddons, ACCEPT) },
    )

    /** The `internalName`s of the installed extensions that loaded. */
    suspend fun addons(urls: YorinServerRules.Urls): List<String> = addonList(urls).map { it.internalName }.distinct()

    /** Sets whether an extension answers streams of regular titles; null goes back to the engine's default. */
    suspend fun setUseForOtherTitles(urls: YorinServerRules.Urls, internalName: String, value: Boolean?) {
        call {
            http.postJson(
                urls.bridge("extensions/" + encode(internalName) + "/settings"),
                buildJsonObject { put("useForOtherTitles", value?.let(::JsonPrimitive) ?: JsonNull) }.toString(),
                ACCEPT,
            )
        }
    }

    /** One call of the Mihon host (`mihon/call`); its `result`, or [YorinServerException] with the host's error. */
    suspend fun mihon(
        urls: YorinServerRules.Urls,
        method: String,
        args: JsonObject = JsonObject(emptyMap()),
    ): JsonElement {
        val body = buildJsonObject {
            put("method", method)
            put("args", args)
        }.toString()
        val answer = json.parseToJsonElement(call { http.postJson(urls.mihonCall, body, ACCEPT) }) as? JsonObject
            ?: throw IOException("The Mihon host answered with something else")
        (answer["error"] as? JsonObject)?.let {
            val code = (it["code"] as? JsonPrimitive)?.contentOrNull
            throw YorinServerException(0, (it["message"] as? JsonPrimitive)?.contentOrNull ?: code.orEmpty(), code)
        }
        return answer["result"] ?: throw IOException("The Mihon host sent no result")
    }

    suspend fun mihonRepo(urls: YorinServerRules.Urls, url: String): MihonRepo =
        json.decodeFromJsonElement(
            MihonRepo.serializer(),
            mihon(urls, "repo", buildJsonObject { put("url", url) }),
        )

    suspend fun mihonInstalled(urls: YorinServerRules.Urls): List<MihonInstalled> = json.decodeFromJsonElement(
        ListSerializer(MihonInstalled.serializer()),
        mihon(urls, "installed"),
    )

    suspend fun mihonSources(urls: YorinServerRules.Urls): List<YorinMihonSourceRecord> = json.decodeFromJsonElement(
        ListSerializer(YorinMihonSourceRecord.serializer()),
        mihon(urls, "sources"),
    )

    suspend fun mihonInstall(urls: YorinServerRules.Urls, extension: MihonAvailable, signingKey: String) {
        mihon(
            urls,
            "install",
            buildJsonObject {
                put("apkUrl", extension.apkUrl)
                put("pkgName", extension.pkg)
                put("signingKeys", kotlinx.serialization.json.JsonArray(listOf(JsonPrimitive(signingKey))))
            },
        )
    }

    suspend fun mihonUninstall(urls: YorinServerRules.Urls, pkgName: String) {
        mihon(urls, "uninstall", buildJsonObject { put("pkgName", pkgName) })
    }

    private fun encode(s: String): String = java.net.URLEncoder.encode(s, "UTF-8").replace("+", "%20")

    private companion object {
        val ACCEPT = mapOf("Accept" to "application/json")
        const val CHECK_TIMEOUT_MS = 8_000L
        const val CALL_TIMEOUT_MS = 180_000L
    }
}
