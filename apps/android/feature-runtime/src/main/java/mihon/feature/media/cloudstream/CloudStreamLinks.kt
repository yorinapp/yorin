package mihon.feature.media.cloudstream

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import java.util.Locale

/** What a link read as a CloudStream repository says about itself. */
data class CloudStreamRepoInfo(val url: String, val name: String, val extensions: Int)

/**
 * Telling CloudStream repositories (`.cs3` extensions) from SkyStream ones, which share the `repo.json` shape. Pure:
 * the caller fetches. The shared link fixtures keep treating both as "skystreamRepo"; this decides after.
 */
object CloudStreamLinks {
    private const val SCHEME = "cloudstreamrepo:"
    private const val MAX_LISTS = 10

    fun isCloudStreamLink(link: String) = link.trim().lowercase(Locale.ROOT).startsWith(SCHEME)

    /** `cloudstreamrepo://host/path` is the https address of the repository file; an http(s) link stays. */
    fun httpUrl(link: String): String? {
        val text = link.trim()
        if (!isCloudStreamLink(text)) return text.takeIf { it.toHttpUrlOrNull() != null }
        val rest = text.substring(SCHEME.length).trimStart('/')
        return "https://$rest".takeIf { rest.isNotEmpty() && it.toHttpUrlOrNull() != null }
    }

    private fun pathEndsWith(url: String, suffix: String) =
        url.substringBefore('?').substringBefore('#').lowercase(Locale.ROOT).endsWith(suffix)

    /** A plugin list entry made for CloudStream: a `.cs3` file, or CloudStream's own keys. */
    fun isCloudStreamEntry(entry: JsonObject): Boolean {
        val url = (entry["url"] as? JsonPrimitive)?.contentOrNull
        return (url != null && pathEndsWith(url, ".cs3")) || "internalName" in entry
    }

    /** Whether a plugin list (`plugins.json`) holds CloudStream extensions. */
    fun isCloudStreamList(body: String): Boolean = entries(body)?.let { list ->
        list.any(::isCloudStreamEntry)
    } == true

    private fun entries(body: String): List<JsonObject>? = (parse(body) as? JsonArray)?.filterIsInstance<JsonObject>()

    private fun parse(body: String) = try {
        Json.parseToJsonElement(body)
    } catch (_: Exception) {
        null
    }

    /** The plugin list URLs of a `repo.json`, resolved against [url]. */
    fun pluginLists(url: String, body: String): List<String> {
        val root = parse(body) as? JsonObject ?: return emptyList()
        val lists = root["pluginLists"] as? JsonArray ?: return emptyList()
        val base = url.toHttpUrlOrNull()
        return lists.mapNotNull { (it as? JsonPrimitive)?.takeIf(JsonPrimitive::isString)?.content?.trim() }
            .mapNotNull { if (base != null) base.resolve(it)?.toString() else it.toHttpUrlOrNull()?.toString() }
            .take(MAX_LISTS)
    }

    /**
     * Reads a repository the link points at with [fetch] (null for a file that can't be read): the repository when it
     * lists `.cs3` extensions, null when it is something else (a Nuvio or SkyStream repository, or no repository).
     */
    suspend fun read(link: String, fetch: suspend (String) -> String?): CloudStreamRepoInfo? {
        val url = httpUrl(link) ?: return null
        val body = fetch(url) ?: return null
        val root = parse(body)
        if (root is JsonArray) {
            val list = entries(body).orEmpty()
            return list.filter(::isCloudStreamEntry).takeIf { it.isNotEmpty() }
                ?.let { CloudStreamRepoInfo(url, hostOf(url), it.size) }
        }
        if (root !is JsonObject) return null
        val lists = pluginLists(url, body)
        if (lists.isEmpty()) return null
        var count = 0
        for (list in lists) {
            val text = fetch(list) ?: continue
            count += entries(text).orEmpty().count(::isCloudStreamEntry)
        }
        if (count == 0) return null
        val name = (root["name"] as? JsonPrimitive)?.contentOrNull?.takeIf(String::isNotBlank) ?: hostOf(url)
        return CloudStreamRepoInfo(url, name, count)
    }

    private fun hostOf(url: String) = url.toHttpUrlOrNull()?.host ?: url
}
