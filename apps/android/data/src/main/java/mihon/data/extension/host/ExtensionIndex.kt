package mihon.data.extension.host

import eu.kanade.tachiyomi.extension.model.Extension
import kotlinx.serialization.decodeFromByteArray
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.model.BaseNetworkExtensionStore
import mihon.data.extension.model.NetworkExtensionStore
import mihon.data.extension.model.NetworkLegacyExtension
import mihon.data.extension.model.NetworkLegacyExtensionRepo
import mihon.data.extension.model.toAvailableExtensions
import mihon.domain.extension.model.ExtensionStore
import java.io.ByteArrayInputStream
import java.io.IOException
import java.util.zip.GZIPInputStream

/**
 * Reads an extension repository: legacy `repo.json` (with `meta.signingKeyFingerprint`), the legacy
 * `index.min.json` list, and the store index with its extension list, in JSON or as Mihon's protobuf `index_v2`
 * (`index.pb`, usually gzipped). Pure apart from the fetch it is given, so the shared extension host and
 * [mihon.data.extension.service.ExtensionStoreService] read them the same way; golden cases in
 * `contracts/fixtures/extension-host` (`repo-index.json`, `repo-index-v2.json`, `repo-resolve.json`).
 */
object ExtensionIndex {

    sealed interface Result {
        /** A store; [extensionList] is set when the store index carries its extensions inline. */
        data class Store(
            val store: ExtensionStore,
            val extensionList: NetworkExtensionStore.ExtensionList?,
        ) : Result

        /** A legacy `repo.json` with `index_v2`: the store at [url] replaces it. */
        data class Follow(val url: String) : Result

        /** A legacy `index.min.json` list: the store is the `repo.json` at [repoUrl]. */
        data class LegacyList(val repoUrl: String) : Result
    }

    /** What the address [url] answered with [body]. Throws [IllegalArgumentException] for anything else. */
    fun read(json: Json, url: String, body: String): Result {
        return when (body.firstOrNull()) {
            '[' -> Result.LegacyList(legacyRepoUrl(url))
            '{' -> {
                val store = decodeObject(json, body)
                if (store is NetworkLegacyExtensionRepo && store.indexV2 != null) {
                    Result.Follow(store.indexV2)
                } else {
                    Result.Store(store.toExtensionStore(url), (store as? NetworkExtensionStore)?.extensionList)
                }
            }
            else -> throw IllegalArgumentException("Not a JSON extension index")
        }
    }

    /**
     * What the address [url] answered with [bytes]: gunzipped first when it is gzip, then JSON ([read] above) when
     * it starts with `[` or `{`, otherwise a protobuf store index. Throws [IllegalArgumentException] for anything
     * else.
     */
    fun read(json: Json, protoBuf: ProtoBuf, url: String, bytes: ByteArray): Result {
        val body = gunzip(bytes)
        if (isJson(body)) return read(json, url, body.decodeToString().trimStart('\uFEFF').trimStart())
        val store = decodeProto<NetworkExtensionStore>(protoBuf, body)
        return Result.Store(store.toExtensionStore(url), store.extensionList)
    }

    /** The extensions of a store from its separate extension list [bytes], JSON or protobuf, gzipped or not. */
    fun storeExtensions(
        json: Json,
        protoBuf: ProtoBuf,
        store: ExtensionStore,
        bytes: ByteArray,
    ): List<Extension.Available> {
        val body = gunzip(bytes)
        if (isJson(body)) return storeExtensions(json, store, body.decodeToString().trimStart('\uFEFF').trimStart())
        return decodeProto<NetworkExtensionStore.ExtensionList>(protoBuf, body).toAvailableExtensions(store)
    }

    /**
     * The store the user's [url] leads to: a legacy list leads to its `repo.json`, whose `index_v2` (when set) leads
     * to the store that replaces it, so `index_v2` wins over `index.min.json`. Each fetch follows [RepoRedirects]
     * through [get]. The store keeps the address asked for, not where its redirects ended.
     */
    suspend fun resolveStore(
        json: Json,
        protoBuf: ProtoBuf,
        url: String,
        get: suspend (String) -> RepoRedirects.Answer,
    ): Result.Store {
        var address = url
        repeat(MAX_INDEX_HOPS) {
            when (val read = read(json, protoBuf, address, RepoRedirects.fetch(address, get))) {
                is Result.Follow -> address = read.url
                is Result.LegacyList -> address = read.repoUrl
                is Result.Store -> return read
            }
        }
        throw IllegalArgumentException("Too many hops between repository indexes from $url")
    }

    /** The extensions of [store]: from its separate list, its own store index, or the legacy `index.min.json`. */
    suspend fun extensions(
        json: Json,
        protoBuf: ProtoBuf,
        store: ExtensionStore,
        get: suspend (String) -> RepoRedirects.Answer,
    ): List<Extension.Available> {
        val listUrl = store.extensionListUrl
        return when {
            listUrl != null -> storeExtensions(json, protoBuf, store, RepoRedirects.fetch(listUrl, get))
            !store.isLegacy -> {
                val read = read(json, protoBuf, store.indexUrl, RepoRedirects.fetch(store.indexUrl, get))
                val list = (read as? Result.Store)?.extensionList
                    ?: throw IllegalArgumentException("${store.indexUrl} has no extension list")
                list.toAvailableExtensions(store)
            }
            else -> {
                val body = RepoRedirects.fetch("${legacyBaseUrl(store)}/index.min.json", get)
                legacyExtensions(json, store, body.decodeToString().trimStart('\uFEFF').trimStart())
            }
        }
    }

    /** [resolveStore] and then its extensions (the inline ones when the store index has them). */
    suspend fun resolve(
        json: Json,
        protoBuf: ProtoBuf,
        url: String,
        get: suspend (String) -> RepoRedirects.Answer,
    ): Pair<ExtensionStore, List<Extension.Available>> {
        val read = resolveStore(json, protoBuf, url, get)
        val extensions = read.extensionList?.toAvailableExtensions(read.store)
            ?: extensions(json, protoBuf, read.store, get)
        return read.store to extensions
    }

    /** [bytes] unpacked when they start with the gzip magic `1f 8b`. */
    fun gunzip(bytes: ByteArray): ByteArray {
        if (bytes.size < 2 || bytes[0] != 0x1F.toByte() || bytes[1] != 0x8B.toByte()) return bytes
        return try {
            GZIPInputStream(ByteArrayInputStream(bytes)).use { it.readBytes() }
        } catch (e: IOException) {
            throw IllegalArgumentException("Broken gzip body", e)
        }
    }

    private fun isJson(bytes: ByteArray): Boolean {
        val bom = bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()
        var i = if (bom) 3 else 0
        while (i < bytes.size && bytes[i].toInt().toChar() in " \t\r\n") i++
        return i < bytes.size && (bytes[i] == '['.code.toByte() || bytes[i] == '{'.code.toByte())
    }

    private inline fun <reified T> decodeProto(protoBuf: ProtoBuf, bytes: ByteArray): T = try {
        protoBuf.decodeFromByteArray<T>(bytes)
    } catch (e: IllegalArgumentException) {
        throw e
    } catch (e: Exception) {
        // Truncated input surfaces as other exceptions from the protobuf reader
        throw IllegalArgumentException("Not a protobuf extension index", e)
    }

    private const val MAX_INDEX_HOPS = 5

    /** The `repo.json` next to a legacy `index.min.json`. */
    fun legacyRepoUrl(indexUrl: String): String {
        if (!indexUrl.endsWith("/index.min.json")) {
            throw IllegalArgumentException("Provided legacy store url is not valid")
        }
        return indexUrl.replace("/index.min.json", "/repo.json")
    }

    /** A JSON object: legacy `repo.json` when it has `meta`, otherwise a store index. */
    fun decodeObject(json: Json, body: String): BaseNetworkExtensionStore {
        return try {
            json.decodeFromString<NetworkLegacyExtensionRepo>(body)
        } catch (_: IllegalArgumentException) {
            json.decodeFromString<NetworkExtensionStore>(body)
        }
    }

    /** The extensions of a legacy [store] from its `index.min.json` [body]. */
    fun legacyExtensions(json: Json, store: ExtensionStore, body: String): List<Extension.Available> {
        val storeBaseUrl = legacyBaseUrl(store)
        return json.decodeFromString<List<NetworkLegacyExtension>>(body)
            .map { it.toAvailableExtension(store, storeBaseUrl) }
    }

    /** The extensions of a store from its separate extension list [body] (`{"extensions": [...]}`). */
    fun storeExtensions(json: Json, store: ExtensionStore, body: String): List<Extension.Available> {
        return json.decodeFromString<NetworkExtensionStore.ExtensionList>(body).toAvailableExtensions(store)
    }

    fun legacyBaseUrl(store: ExtensionStore): String = store.indexUrl.removeSuffix("/repo.json")
}
