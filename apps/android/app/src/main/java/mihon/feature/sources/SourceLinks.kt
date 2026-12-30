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

/**
 * What [SourceLinks.detectFormat] found: [format] is the id used by `contracts/fixtures/sources/format-links.json`
 * (null when the link is none of them), [repoUrl] the address to read, [via] is `detectLink` when the older kind
 * detection answered.
 */
data class FormatLink(val format: String?, val repoUrl: String?, val via: String? = null)

object SourceLinks {

    private val linkSchemes = listOf(
        "https?", "stremios?", "cloudstreamrepo", "lnreader", "aidoku", "hayase", "paperback", "mana", "suwatte",
        "shosetsu", "aniyomi", "tachiyomi", "mihon",
    ).joinToString("|")
    private val linkPattern = Regex("^($linkSchemes)://\\S+$", RegexOption.IGNORE_CASE)
    private val aidokuDeepLink =
        Regex("^aidoku://addSourceList\\?(?:\\S*&)?url=([^&\\s]+)\\S*$", RegexOption.IGNORE_CASE)
    private val repoDeepLink =
        Regex("^(hayase|paperback|mana|suwatte|shosetsu|aniyomi|tachiyomi|mihon)://", RegexOption.IGNORE_CASE)
    private val stremio = Regex("^stremios?://", RegexOption.IGNORE_CASE)
    private val skystream = Regex("^cloudstreamrepo:", RegexOption.IGNORE_CASE)
    private val feed = Regex("<feed[\\s>]", RegexOption.IGNORE_CASE)
    private val opds = Regex("opds", RegexOption.IGNORE_CASE)
    private val serverName = Regex("jellyfin|emby", RegexOption.IGNORE_CASE)
    private val suwayomi = Regex("suwayomi", RegexOption.IGNORE_CASE)
    private val script = Regex("script", RegexOption.IGNORE_CASE)
    private val json = Json

    /**
     * The https address inside an `lnreader://` deep link (`lnreader://repo/add?url=<address>`, or the address with
     * the scheme swapped), so the link reads like a pasted plugin repository. Any other text comes back trimmed.
     */
    fun normalize(text: String): String {
        val raw = unwrap(text.trim())
        if (repoDeepLink.containsMatchIn(raw)) {
            detectFormat(raw).repoUrl?.takeIf {
                it.startsWith("http", true)
            }?.let { return it }
        }
        if (!raw.startsWith("lnreader://", ignoreCase = true)) return raw
        val rest = raw.substring("lnreader://".length)
        val query = rest.substringAfter('?', "")
        val param = query.split('&').firstOrNull { it.startsWith("url=") }?.removePrefix("url=")
        if (param != null) {
            val decoded = java.net.URLDecoder.decode(param, "UTF-8")
            if (decoded.startsWith("http", ignoreCase = true)) return decoded
        }
        return if (rest.startsWith("http", ignoreCase = true)) rest else "https://$rest"
    }

    /** True when the text is an address to look at (http(s), add-on or CloudStream scheme), not a search. */
    fun looksLikeLink(text: String): Boolean = linkPattern.matches(text.trim())

    /** `aidoku://addSourceList?url=<list>` is the list's own address; any other text is returned as it is. */
    fun unwrap(link: String): String {
        val encoded = aidokuDeepLink.matchEntire(link.trim())?.groupValues?.get(1) ?: return link
        return runCatching { java.net.URLDecoder.decode(encoded, Charsets.UTF_8) }.getOrDefault(link)
    }

    private val formatSchemes =
        setOf("aidoku", "paperback", "mana", "suwatte", "hayase", "shosetsu", "lnreader", "aniyomi")
    private val unwrapSchemes = setOf("tachiyomi", "mihon", "yorin")
    private val schemePattern = Regex("^([a-zA-Z][a-zA-Z0-9+.-]*):")

    /**
     * The format a pasted link or deep link is (`contracts/fixtures/sources/format-links.json`, rules 1 to 5). Its
     * rules run before [detect] and fall back to it.
     */
    fun detectFormat(url: String, fetched: String? = null): FormatLink {
        val scheme = schemePattern.find(url)?.groupValues?.get(1)?.lowercase()
        if (scheme != null && scheme in formatSchemes) return FormatLink(scheme, urlParameter(url))
        var link = url
        if (scheme != null && scheme in unwrapSchemes) {
            link = urlParameter(url) ?: url
        } else {
            val path = url.substringBefore('?').substringBefore('#')
            when {
                path.endsWith(".jar", ignoreCase = true) -> return FormatLink("kotatsu", url)
                path.endsWith(".eapk", ignoreCase = true) -> return FormatLink("echo", url)
                path.endsWith("/versioning.json", ignoreCase = true) ->
                    return FormatLink("paperback", path.dropLast("/versioning.json".length))
            }
            fetched?.let { formatByBody(it) }?.let { return FormatLink(it, url) }
        }
        val kind = detect(link, fetched)
        val format = when (kind) {
            SourceLinkKind.UNSUPPORTED -> apkFamily(link, fetched).name.lowercase()
            SourceLinkKind.AIDOKU_LIST -> "aidoku"
            SourceLinkKind.NOVEL_REPO -> "lnreader"
            SourceLinkKind.NUVIO_REPO -> "nuvio"
            SourceLinkKind.STREMIO_ADDON -> "stremio"
            SourceLinkKind.SKYSTREAM_REPO -> "cloudstream"
            SourceLinkKind.MANGA_REPO, SourceLinkKind.MEDIA_REPO -> "yorin-js"
            SourceLinkKind.JELLYFIN_SERVER, SourceLinkKind.OPDS_SERVER, SourceLinkKind.SUWAYOMI_SERVER -> "server"
            SourceLinkKind.UNKNOWN -> null
        }
        return FormatLink(format, if (format != null) link else null, "detectLink")
    }

    /** The `url` query parameter, decoded; null when there is none. */
    private fun urlParameter(url: String): String? {
        val query = url.substringAfter('?', "").takeIf { it.isNotEmpty() } ?: return null
        val part = query.split('&').firstOrNull { it.startsWith("url=") || it.startsWith("list=") }
            ?: return null
        return runCatching { java.net.URLDecoder.decode(part.substringAfter('='), "UTF-8") }.getOrNull()
    }

    private fun formatByBody(body: String): String? {
        val root = try {
            json.parseToJsonElement(body.trim())
        } catch (_: Exception) {
            return null
        }
        if (root is JsonArray) {
            val list = root.filterIsInstance<JsonObject>()
            if (list.isNotEmpty() && list.size == root.size &&
                list.all { "type" in it && "code" in it }
            ) {
                return "hayase"
            }
            // A Seanime marketplace: a list of manifests (`id`, `type` and `manifestURI` or `payloadURI`).
            if (list.isNotEmpty() && list.size == root.size &&
                list.all { "id" in it && "type" in it } && list.any { "manifestURI" in it || "payloadURI" in it }
            ) {
                return "seanime"
            }
            val mihon = list.filter { "pkg" in it && "apk" in it }
            if (mihon.isEmpty()) return null
            fun name(o: JsonObject) = o.string("name").orEmpty()
            if (mihon.any {
                    "jar" in it || name(it).startsWith("IReader:") || it.string("pkg").orEmpty().startsWith("ireader.")
                }
            ) {
                return "ireader"
            }
            val novel = mihon.any { o ->
                name(o).startsWith("Tsundoku:") ||
                    (o["sources"] as? JsonArray).orEmpty().any {
                        ((it as? JsonObject)?.get("isNovelSource") as? JsonPrimitive)?.contentOrNull == "true"
                    }
            }
            return if (novel) "tsundoku" else null
        }
        val o = root as? JsonObject ?: return null
        return when {
            "sourceName" in o && ("scriptUrl" in o || "searchBaseUrl" in o) -> "sora"
            o["extensions"] is JsonArray && "manifestVersion" in o -> "hayase"
            "builtWith" in o && o["sources"] is JsonArray -> "paperback"
            "repositoryName" in o && o["sources"] is JsonArray -> "mana"
            "manifestURI" in o && o.string("type").orEmpty().endsWith("-provider") -> "seanime"
            o["runners"] is JsonArray -> "suwatte"
            o["sources"] is JsonArray && ("listName" in o || "catalogVersion" in o) -> "suwatte"
            o["scripts"] is JsonArray && o["libraries"] is JsonArray -> "shosetsu"
            else -> null
        }
    }

    /** [fetched] is the response text of the address (JSON or XML), when the caller has it. */
    fun detect(url: String, fetched: String? = null): SourceLinkKind {
        val raw = unwrap(url)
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
