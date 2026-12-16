package mihon.data.extension.host

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonArrayBuilder
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject
import java.text.SimpleDateFormat
import java.util.Base64
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.concurrent.ConcurrentHashMap

/**
 * Installed Aniyomi extensions as Stremio add-ons, one per extension: the mapping Yorin Server serves them with
 * (yorin-server `AniyomiAddons`), kept here as the reference with its golden cases in
 * `contracts/fixtures/extension-host/aniyomi-stremio.json`. Everything goes through the extension host's JSON calls
 * ([call]: `installed` and the `anime.*` methods, answering `{result}` or `{error: {code, message}}`).
 *
 * Paths, after `aniyomi/`: `<pkg>/manifest.json`, `<pkg>/catalog/<type>/<id>[/<extra>].json`,
 * `<pkg>/meta/<type>/<id>.json`, `<pkg>/stream/<type>/<id>.json`, `<pkg>/subtitles/<type>/<id>.json`.
 * Ids are `aniyomi:<pkg>:<sourceId>:<base64url of the url>`; everything is of type `series`.
 */
class AniyomiStremio(
    private val call: (method: String, args: String) -> String,
    private val clock: () -> Long = System::currentTimeMillis,
) {

    /** An answer: an HTTP status and its JSON body. */
    data class Reply(val status: Int, val body: JsonElement)

    private class CallException(val status: Int, message: String) : Exception(message)

    private val pageSizes = ConcurrentHashMap<String, Int>()
    private val videoCache = ConcurrentHashMap<String, Pair<Long, JsonArray>>()

    /** A GET of [path] (after `aniyomi/`); [query] holds the query string's values. */
    fun handle(path: String, query: Map<String, String>): Reply {
        val pkg = path.substringBefore('/')
        val resource = path.substringAfter('/', "")
        return try {
            val ext = animeExtensions().firstOrNull { it.str("pkgName") == pkg }
                ?: return notFound("no Aniyomi extension $pkg")
            if (resource == "manifest.json") return Reply(200, manifest(pkg, ext))
            val match = RESOURCE.matchEntire(resource) ?: return notFound("not found")
            val (kind, _, id, extra) = match.destructured
            when (kind) {
                "catalog" -> catalog(pkg, ext, id, parseExtra(extra, query))
                "meta" -> meta(pkg, ext, id)
                "stream" -> streams(pkg, ext, id)
                else -> subtitles(pkg, ext, id)
            }
        } catch (e: CallException) {
            Reply(e.status, buildJsonObject { put("error", e.message) })
        }
    }

    // ---- manifest ----------------------------------------------------------------------------------------

    private fun manifest(pkg: String, ext: JsonObject): JsonObject {
        val sources = sourcesOf(ext)
        val multi = sources.size > 1
        return buildJsonObject {
            put("id", "app.yorin.aniyomi.$pkg")
            put("version", semver(ext.str("versionName").orEmpty()))
            put("name", ext.str("name"))
            put("description", "Aniyomi extension ${ext.str("name")}, served by Yorin Server.")
            putJsonArray("resources") { RESOURCES.forEach { add(it) } }
            putJsonArray("types") { add(SERIES) }
            putJsonArray("idPrefixes") { add(prefix(pkg)) }
            putJsonArray("catalogs") {
                for (source in sources) {
                    val id = source.str("id")!!
                    val label = if (multi) {
                        "${source.str("name")} (${source.str("lang").orEmpty().uppercase(Locale.ROOT)})"
                    } else {
                        source.str("name")
                    }
                    catalog("$id-popular", "$label: Popular", search = false)
                    if (source.bool("supportsLatest")) catalog("$id-latest", "$label: Latest", search = false)
                    catalog("$id-search", "$label: Search", search = true)
                }
            }
        }
    }

    private fun JsonArrayBuilder.catalog(id: String, name: String, search: Boolean) = addJsonObject {
        put("type", SERIES)
        put("id", id)
        put("name", name)
        putJsonArray("extra") {
            if (search) {
                addJsonObject {
                    put("name", "search")
                    put("isRequired", true)
                }
            }
            addJsonObject { put("name", "skip") }
        }
    }

    // ---- catalog -----------------------------------------------------------------------------------------

    private fun catalog(pkg: String, ext: JsonObject, catalogId: String, extra: Map<String, String>): Reply {
        val sourceId = catalogId.substringBeforeLast('-')
        val kind = catalogId.substringAfterLast('-', "")
        if (sourcesOf(ext).none { it.str("id") == sourceId } || kind !in CATALOG_KINDS) {
            return notFound("unknown catalog $catalogId")
        }
        val query = extra["search"]
        if (kind == "search" && query.isNullOrBlank()) return Reply(200, buildJsonObject { putJsonArray("metas") {} })
        val skip = extra["skip"]?.toIntOrNull()?.coerceAtLeast(0) ?: 0

        fun fetch(page: Int): List<JsonObject> {
            val args = buildJsonObject {
                put("source", sourceId)
                put("page", page)
                if (kind == "search") put("query", query)
            }
            return (hostCall("anime.$kind", args) as JsonObject)["animes"]!!.objects()
        }

        val sizeKey = "$pkg/$catalogId/${query.orEmpty()}"
        val page = if (skip == 0) {
            1
        } else {
            val size = pageSizes[sizeKey] ?: fetch(1).size.also { if (it > 0) pageSizes[sizeKey] = it }
            page(skip, size)
        }
        val animes = fetch(page)
        if (page == 1 && animes.isNotEmpty()) pageSizes[sizeKey] = animes.size
        return Reply(
            200,
            buildJsonObject {
                putJsonArray("metas") {
                    for (anime in animes) {
                        val url = anime.str("url") ?: continue
                        addJsonObject {
                            put("id", encode(pkg, sourceId, url))
                            put("type", SERIES)
                            put("name", anime.str("title"))
                            anime.str("thumbnailUrl")?.let { put("poster", it) }
                            put("posterShape", "poster")
                        }
                    }
                }
            },
        )
    }

    // ---- meta --------------------------------------------------------------------------------------------

    private fun meta(pkg: String, ext: JsonObject, id: String): Reply {
        val (sourceId, url) = decode(pkg, ext, id) ?: return notFound("unknown id")
        val details = hostCall(
            "anime.details",
            buildJsonObject {
                put("source", sourceId)
                putJsonObject("anime") { put("url", url) }
            },
        ) as JsonObject
        val episodes = hostCall(
            "anime.episodes",
            buildJsonObject {
                put("source", sourceId)
                put("anime", details)
            },
        ).objects()
        val season = details.number("seasonNumber")?.takeIf { it > 0 }?.toInt() ?: 1
        val meta = buildJsonObject {
            put("id", id)
            put("type", SERIES)
            put("name", details.str("title"))
            details.str("thumbnailUrl")?.let { put("poster", it) }
            (details.str("backgroundUrl") ?: details.str("thumbnailUrl"))?.let { put("background", it) }
            details.str("description")?.let { put("description", it) }
            details.str("genre")
                ?.split(',')
                ?.map { it.trim() }
                ?.filter { it.isNotEmpty() }
                ?.takeIf { it.isNotEmpty() }
                ?.let { genres -> putJsonArray("genres") { genres.forEach { add(it) } } }
            putJsonArray("videos") {
                episodes.forEachIndexed { index, e ->
                    val epUrl = e.str("url") ?: return@forEachIndexed
                    addJsonObject {
                        put("id", encode(pkg, sourceId, epUrl))
                        put("title", e.str("name"))
                        put("season", season)
                        put("episode", episodeNumber(e.number("episodeNumber"), episodes.size - index))
                        e.long("dateUpload")?.takeIf { it > 0 }?.let { put("released", isoDate(it)) }
                        e.str("previewUrl")?.let { put("thumbnail", it) }
                        e.str("summary")?.let { put("overview", it) }
                    }
                }
            }
        }
        return Reply(200, buildJsonObject { put("meta", meta) })
    }

    /** The episode's own number when it has one (whole numbers as integers), else its place in the list. */
    private fun episodeNumber(number: Double?, position: Int): JsonPrimitive = when {
        number == null || number <= 0 -> JsonPrimitive(position)
        number == Math.floor(number) -> JsonPrimitive(number.toLong())
        else -> JsonPrimitive(number)
    }

    // ---- streams and subtitles ---------------------------------------------------------------------------

    private fun videosOf(pkg: String, sourceId: String, episodeUrl: String): JsonArray {
        val key = "$pkg/$sourceId/$episodeUrl"
        val now = clock()
        videoCache[key]?.let { (at, videos) -> if (now - at < CACHE_VIDEOS_MS) return videos }
        val videos = hostCall(
            "anime.videos",
            buildJsonObject {
                put("source", sourceId)
                putJsonObject("episode") { put("url", episodeUrl) }
            },
        ) as JsonArray
        videoCache[key] = now to videos
        return videos
    }

    private fun streams(pkg: String, ext: JsonObject, id: String): Reply {
        val (sourceId, url) = decode(pkg, ext, id) ?: return notFound("unknown id")
        val sourceName = sourcesOf(ext).firstOrNull { it.str("id") == sourceId }?.str("name") ?: ext.str("name")
        val streams = buildJsonArray {
            for (video in videosOf(pkg, sourceId, url).objects()) {
                val streamUrl = video.str("url")?.takeIf { it.isNotBlank() && it != "null" } ?: continue
                val quality = video.str("quality").orEmpty()
                val hoster = video.str("hoster")
                addJsonObject {
                    put("name", streamName(hoster, quality, sourceName))
                    put("description", sourceName)
                    put("url", streamUrl)
                    val subs = subtitlesOf(listOf(video))
                    if (subs.isNotEmpty()) put("subtitles", subs)
                    putJsonObject("behaviorHints") {
                        put("bingeGroup", "aniyomi-$pkg-$quality")
                        val headers = (video["headers"] as? JsonObject).orEmpty()
                        if (headers.isNotEmpty()) {
                            put("notWebReady", true)
                            putJsonObject("proxyHeaders") {
                                putJsonObject("request") {
                                    headers.forEach { (name, value) -> put(headerName(name), value) }
                                }
                            }
                        }
                    }
                }
            }
        }
        return Reply(200, buildJsonObject { put("streams", streams) })
    }

    private fun subtitles(pkg: String, ext: JsonObject, id: String): Reply {
        val (sourceId, url) = decode(pkg, ext, id) ?: return notFound("unknown id")
        return Reply(200, buildJsonObject { put("subtitles", subtitlesOf(videosOf(pkg, sourceId, url).objects())) })
    }

    private fun subtitlesOf(videos: List<JsonObject>): JsonArray {
        val tracks = videos.flatMap { (it["subtitles"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>() }
            .distinctBy { it.str("url") }
        return buildJsonArray {
            tracks.forEachIndexed { i, t ->
                val url = t.str("url") ?: return@forEachIndexed
                addJsonObject {
                    put("id", "aniyomi-sub-$i")
                    put("url", url)
                    put("lang", languageCode(t.str("lang").orEmpty()))
                }
            }
        }
    }

    // ---- helpers -----------------------------------------------------------------------------------------

    /** A host call's `result`; its error as a 404 (unknown source) or 502 (anything the extension or site did). */
    private fun hostCall(method: String, args: JsonObject): JsonElement {
        val answer = Json.parseToJsonElement(call(method, args.toString())) as JsonObject
        answer["result"]?.let { return it }
        val error = answer["error"] as? JsonObject
        val code = error?.str("code")
        val message = (error?.str("message") ?: "failed").lineSequence().first().take(300)
        throw CallException(if (code == "unknownSource") 404 else 502, message)
    }

    private fun animeExtensions(): List<JsonObject> =
        hostCall("installed", JsonObject(emptyMap())).objects().filter {
            it.str("family") == ExtensionFamily.ANIME.code
        }

    private fun sourcesOf(ext: JsonObject): List<JsonObject> =
        (ext["sources"] as? JsonArray).orEmpty().filterIsInstance<JsonObject>()

    private fun notFound(message: String) = Reply(404, buildJsonObject { put("error", message) })

    private fun decode(pkg: String, ext: JsonObject, id: String): Pair<String, String>? =
        decode(pkg, id)?.takeIf { (sourceId, _) -> sourcesOf(ext).any { it.str("id") == sourceId } }

    companion object {
        const val SERIES = "series"
        private val RESOURCES = listOf("catalog", "meta", "stream", "subtitles")
        private val CATALOG_KINDS = setOf("popular", "latest", "search")
        private val RESOURCE = Regex("(catalog|meta|stream|subtitles)/([^/]+)/([^/]+?)(?:/(.*))?\\.json")
        private const val CACHE_VIDEOS_MS = 2 * 60_000L
        private val encoder = Base64.getUrlEncoder().withoutPadding()
        private val decoder = Base64.getUrlDecoder()

        fun prefix(pkg: String) = "aniyomi:$pkg:"

        /** `aniyomi:<pkg>:<sourceId>:<base64url of url>`. */
        fun encode(pkg: String, sourceId: String, url: String): String =
            prefix(pkg) + sourceId + ":" + encoder.encodeToString(url.toByteArray(Charsets.UTF_8))

        /** The source id and url of [id], or null when it isn't an id of [pkg]. */
        fun decode(pkg: String, id: String): Pair<String, String>? {
            val rest = id.takeIf { it.startsWith(prefix(pkg)) }?.removePrefix(prefix(pkg)) ?: return null
            val sourceId = rest.substringBefore(':').takeIf { it.isNotEmpty() && it.all(Char::isDigit) } ?: return null
            val url = try {
                String(decoder.decode(rest.substringAfter(':', "")), Charsets.UTF_8)
            } catch (_: IllegalArgumentException) {
                return null
            }
            return if (url.isEmpty()) null else sourceId to url
        }

        /**
         * The extension's page for a Stremio [skip], given the first page's [firstPageSize]: page 1 for no skip or
         * an unknown size, else `skip / size + 1`.
         */
        fun page(skip: Int, firstPageSize: Int): Int =
            if (skip <= 0 || firstPageSize <= 0) 1 else skip / firstPageSize + 1

        /** `<hoster> <quality>` when the quality doesn't name its hoster, else the quality, else the source. */
        fun streamName(hoster: String?, quality: String, sourceName: String?): String? =
            if (hoster != null && !quality.contains(hoster)) "$hoster $quality" else quality.ifBlank { sourceName }

        /**
         * A subtitle's language as Stremio's three-letter code when it can be told: Aniyomi tracks carry a code
         * (`en`, `eng`) or a name (`English`, `Spanish (Latin America)`); anything else stays as it is.
         */
        fun languageCode(label: String): String {
            val trimmed = label.trim()
            val lower = trimmed.lowercase(Locale.ROOT)
            if (lower.length == 3 && lower.all { it in 'a'..'z' }) return lower
            if (lower.length == 2 && lower.all { it in 'a'..'z' }) {
                return runCatching { Locale.forLanguageTag(lower).isO3Language }.getOrNull()?.takeIf { it.isNotEmpty() }
                    ?: trimmed
            }
            val name = lower.substringBefore('(').substringBefore('-').trim()
            return LANGUAGES_BY_NAME[name] ?: trimmed
        }

        private val LANGUAGES_BY_NAME: Map<String, String> by lazy {
            Locale.getISOLanguages().mapNotNull { code ->
                val locale = Locale.forLanguageTag(code)
                val iso3 = runCatching { locale.isO3Language }.getOrNull() ?: return@mapNotNull null
                locale.getDisplayLanguage(Locale.ENGLISH).lowercase(Locale.ROOT) to iso3
            }.toMap()
        }

        /** Stremio extras from the path (`search=...&skip=...`), the search text cut at known keys; then [query]. */
        fun parseExtra(extra: String, query: Map<String, String>): Map<String, String> {
            val result = LinkedHashMap<String, String>()
            result.putAll(query)
            if (extra.isNotEmpty()) {
                // The search text may hold an '&' (the path is already percent-decoded), so cut at known keys.
                SEARCH_EXTRA.find(extra)?.let { result["search"] = it.groupValues[1] }
                for (pair in extra.split('&')) {
                    val key = pair.substringBefore('=')
                    if (key == "search" || !pair.contains('=')) continue
                    result[key] = pair.substringAfter('=')
                }
            }
            return result
        }

        private val SEARCH_EXTRA = Regex("(?:^|&)search=(.*?)(?=&(?:skip|genre|limit)=|$)")

        /** `x.y.z` from a version name (Stremio wants semver): `14.3` is `14.3.0`. */
        private fun semver(versionName: String): String {
            val parts = versionName.split('.').map { p -> p.takeWhile { it.isDigit() }.ifEmpty { "0" } }
            return (parts + listOf("0", "0", "0")).take(3).joinToString(".")
        }

        /** Common header names in their usual spelling; HTTP ignores the case, some clients don't. */
        private fun headerName(name: String) = when (name.lowercase(Locale.ROOT)) {
            "referer" -> "Referer"
            "user-agent" -> "User-Agent"
            "origin" -> "Origin"
            "cookie" -> "Cookie"
            else -> name
        }

        private fun isoDate(ms: Long): String =
            SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss'Z'", Locale.ROOT)
                .apply { timeZone = TimeZone.getTimeZone("UTC") }
                .format(Date(ms))
    }
}

private fun JsonElement.objects(): List<JsonObject> = (this as? JsonArray).orEmpty().filterIsInstance<JsonObject>()

private fun JsonObject.str(key: String): String? =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.content

private fun JsonObject.bool(key: String): Boolean = (this[key] as? JsonPrimitive)?.booleanOrNull == true

private fun JsonObject.number(key: String): Double? = (this[key] as? JsonPrimitive)?.takeIf {
    it !is JsonNull
}?.doubleOrNull

private fun JsonObject.long(key: String): Long? = (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.longOrNull
