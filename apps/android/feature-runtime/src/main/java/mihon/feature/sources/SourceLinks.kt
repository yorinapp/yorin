package mihon.feature.sources

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** What a pasted link is (`contracts/fixtures/sources/detect-cases.json`). */
enum class SourceLinkKind {
    MANGA_REPO,
    AIDOKU_LIST,
    MEDIA_REPO,
    NOVEL_REPO,
    NUVIO_REPO,
    SKYSTREAM_REPO,
    STREMIO_ADDON,
    JELLYFIN_SERVER,
    OPDS_SERVER,
    SUWAYOMI_SERVER,

    /** Aniyomi or Mihon extensions (Android APKs; [SourceLinks.apkFamily] says whose). */
    UNSUPPORTED,
    UNKNOWN,
    ;

    /** The name the shared fixtures use. */
    val fixtureName: String
        get() = when (this) {
            MANGA_REPO -> "mangaRepo"
            AIDOKU_LIST -> "aidokuList"
            MEDIA_REPO -> "mediaRepo"
            NOVEL_REPO -> "novelRepo"
            NUVIO_REPO -> "nuvioRepo"
            SKYSTREAM_REPO -> "skystreamRepo"
            STREMIO_ADDON -> "stremioAddon"
            JELLYFIN_SERVER -> "jellyfinServer"
            OPDS_SERVER -> "opdsServer"
            SUWAYOMI_SERVER -> "suwayomiServer"
            UNSUPPORTED -> "unsupported"
            UNKNOWN -> "unknown"
        }

    /** Repositories with a pick list; an Aidoku list is handled like one. */
    val isRepo: Boolean get() = this == MANGA_REPO || this == AIDOKU_LIST || this == MEDIA_REPO || this == NOVEL_REPO

    val isPluginRepo: Boolean get() = this == NUVIO_REPO || this == SKYSTREAM_REPO

    val isServer: Boolean get() = this == JELLYFIN_SERVER || this == OPDS_SERVER || this == SUWAYOMI_SERVER
}

/** Whose APK extensions an [SourceLinkKind.UNSUPPORTED] link has. */
enum class ApkFamily { MIHON, ANIYOMI }

object SourceLinks {

    private val linkPattern = Regex("^(https?|stremios?|cloudstreamrepo)://\\S+$", RegexOption.IGNORE_CASE)
    private val stremio = Regex("^stremios?://", RegexOption.IGNORE_CASE)
    private val skystream = Regex("^cloudstreamrepo:", RegexOption.IGNORE_CASE)
    private val feed = Regex("<feed[\\s>]", RegexOption.IGNORE_CASE)
    private val opds = Regex("opds", RegexOption.IGNORE_CASE)
    private val serverName = Regex("jellyfin|emby", RegexOption.IGNORE_CASE)
    private val suwayomi = Regex("suwayomi", RegexOption.IGNORE_CASE)
    private val script = Regex("script", RegexOption.IGNORE_CASE)
    private val json = Json

    /** True when the text is an address to look at (http(s), add-on or CloudStream scheme), not a search. */
    fun looksLikeLink(text: String): Boolean = linkPattern.matches(text.trim())

    /** [fetched] is the response text of the address (JSON or XML), when the caller has it. */
    fun detect(url: String, fetched: String? = null): SourceLinkKind {
        val raw = url.trim()
        if (stremio.containsMatchIn(raw)) return SourceLinkKind.STREMIO_ADDON
        if (skystream.containsMatchIn(raw)) return SourceLinkKind.SKYSTREAM_REPO
        val parsed = raw.toHttpUrlOrNull() ?: return SourceLinkKind.UNKNOWN
        if (parsed.host.isEmpty()) return SourceLinkKind.UNKNOWN

        val parts = parsed.encodedPath.lowercase().split('/').filter { it.isNotEmpty() }
        if (parts.lastOrNull() == "index.pb" || isAniyomiRepository(parts)) return SourceLinkKind.UNSUPPORTED
        val body = fetched?.trim()
        if (!body.isNullOrEmpty()) detectBody(body)?.let { return it }
        return detectAddress(parsed, parts)
    }

    /**
     * Whose extensions an unsupported link has: Aniyomi only by its own signs (a repository named after it, or an
     * anime extension package in [fetched]); anything else, `index.pb` and a `repo.json` with `index_v2` included,
     * is Mihon's (`contracts/fixtures/sources/detect-cases.json`, `apk`).
     */
    fun apkFamily(url: String, fetched: String? = null): ApkFamily {
        val parts = url.trim().toHttpUrlOrNull()?.encodedPath?.lowercase()?.split('/')?.filter { it.isNotEmpty() }
        if (parts != null && isAniyomiRepository(parts)) return ApkFamily.ANIYOMI
        if (fetched != null && ANIME_PACKAGE in fetched) return ApkFamily.ANIYOMI
        return ApkFamily.MIHON
    }

    /** owner/repository[/…]: the repository's name says Aniyomi. */
    private fun isAniyomiRepository(parts: List<String>) = parts.getOrNull(1)?.contains("aniyomi") == true

    private const val ANIME_PACKAGE = "animeextension"

    private fun detectAddress(url: HttpUrl, parts: List<String>): SourceLinkKind {
        val file = parts.lastOrNull().orEmpty()
        val path = "/" + parts.joinToString("/")
        when (file) {
            "manifest.json" -> return SourceLinkKind.STREMIO_ADDON
            "index.min.json" -> return SourceLinkKind.AIDOKU_LIST
            "media.json" -> return SourceLinkKind.MEDIA_REPO
            "repo.json" -> return SourceLinkKind.SKYSTREAM_REPO
            "plugins.json", "plugins.min.json" -> return SourceLinkKind.NOVEL_REPO
            "index.json" -> return SourceLinkKind.MANGA_REPO
        }
        if (file.endsWith(".cs3") || file.endsWith(".sky")) return SourceLinkKind.SKYSTREAM_REPO
        if ("opds" in parts) return SourceLinkKind.OPDS_SERVER
        // HttpUrl reports a scheme's default port when none is written, which is never one of these
        val port = url.port
        if (port == 4567 || path.endsWith("/api/graphql")) return SourceLinkKind.SUWAYOMI_SERVER
        if (port == 8096 || port == 8920 || serverName.containsMatchIn(url.host)) {
            return SourceLinkKind.JELLYFIN_SERVER
        }
        return SourceLinkKind.UNKNOWN
    }

    /** What a fetched body shows on its own, or null when it settles nothing (the address then decides). */
    private fun detectBody(body: String): SourceLinkKind? {
        if (feed.containsMatchIn(body) && opds.containsMatchIn(body)) return SourceLinkKind.OPDS_SERVER
        val root = try {
            json.parseToJsonElement(body)
        } catch (_: Exception) {
            return null
        }
        return when (root) {
            is JsonArray -> detectList(root.filterIsInstance<JsonObject>())
            is JsonObject -> detectObject(root)
            else -> null
        }
    }

    private fun detectList(list: List<JsonObject>): SourceLinkKind? {
        fun has(vararg keys: String) = list.any { o -> keys.all { it in o } }
        return when {
            has("pkg", "apk") -> SourceLinkKind.UNSUPPORTED
            list.any { (it["kind"] as? JsonPrimitive)?.contentOrNull == "media" } -> SourceLinkKind.MEDIA_REPO
            has("pkg", "file") -> SourceLinkKind.MANGA_REPO
            has("internalName") || has("packageName") || has("apiVersion") -> SourceLinkKind.SKYSTREAM_REPO
            has("id", "url", "site") -> SourceLinkKind.NOVEL_REPO
            else -> null
        }
    }

    private fun detectObject(root: JsonObject): SourceLinkKind? {
        if ("scrapers" in root) return SourceLinkKind.NUVIO_REPO
        if (isMihonRepo(root)) return SourceLinkKind.UNSUPPORTED
        if ("pluginLists" in root) return SourceLinkKind.SKYSTREAM_REPO
        (root["sources"] as? JsonArray)?.let { array ->
            val sources = array.filterIsInstance<JsonObject>()
            if (sources.isEmpty() || sources.any { "downloadURL" in it }) return SourceLinkKind.AIDOKU_LIST
            if (sources.any { s -> s.keys.any { script.containsMatchIn(it) } }) return SourceLinkKind.MEDIA_REPO
        }
        if ("id" in root && "version" in root && "name" in root && ("resources" in root || "catalogs" in root)) {
            return SourceLinkKind.STREMIO_ADDON
        }
        val product = root.string("ProductName")
        if ((product != null && serverName.containsMatchIn(product)) ||
            ("ServerName" in root && "Id" in root && "Version" in root)
        ) {
            return SourceLinkKind.JELLYFIN_SERVER
        }
        if ("publications" in root || "navigation" in root || ("metadata" in root && "links" in root)) {
            return SourceLinkKind.OPDS_SERVER
        }
        val name = root.string("name")
        if (name != null && suwayomi.containsMatchIn(name)) return SourceLinkKind.SUWAYOMI_SERVER
        return null
    }

    /** A Mihon `repo.json` (`index_v2`, or `meta` with a signing key) or a store index in JSON. */
    private fun isMihonRepo(root: JsonObject): Boolean {
        if ("index_v2" in root) return true
        if ((root["meta"] as? JsonObject)?.containsKey("signingKeyFingerprint") == true) return true
        return "signingKey" in root && ("extensionList" in root || "extensionListUrl" in root)
    }

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.content
}
