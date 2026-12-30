package app.yorin.yorin_extensions.aidoku

import android.content.Context
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.put
import mihon.feature.aidoku.AidokuNative
import okhttp3.CacheControl
import java.io.File
import java.io.IOException
import java.security.MessageDigest

private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.takeUnless { it is JsonNull }?.contentOrNull

private fun JsonObject.bool(key: String): Boolean = (this[key] as? JsonPrimitive)?.booleanOrNull ?: false

/** An error answer of the `yorin/aix` channel: [code] is one of `unsupported`, `network`, `invalid`, `unknownSource`, `failed`. */
class AixFailure(val code: String, message: String) : Exception(message)

/**
 * The Aidoku host behind the channel `yorin/aix` on Android, the same calls the iOS plugin answers (packages/yorin_aix
 * README): source lists, installs and the sources' calls, JSON in and JSON out. The engine is the native Android app's
 * `libyorin_aidoku_jni.so`; the network, the settings store and the log are [AidokuHost].
 *
 * A source list (`index.min.json`) names `.aix` packages; each installed one lives in `files/aidoku/<package id>/` as
 * `source.aix`, `manifest.json` (the list entry, the list and the package's SHA-256, re-checked at launch) and
 * `icon.png`, the layout of the native app's `AidokuManager`. Calls block: run them off the main thread.
 */
class AidokuService(private val context: Context, private val network: NetworkHelper) {

    private class Installed(val entry: JsonObject, val listUrl: String, val info: JsonObject, val dynamic: JsonElement?) {
        val id: Long get() = info["id"]!!.jsonPrimitive.content.toLong()
        val packageId: String get() = info.string("packageId").orEmpty()
    }

    private val directory = File(context.filesDir, "aidoku")
    private val host by lazy { AidokuHost(context, network) }
    private val installed = linkedMapOf<String, Installed>()
    private val broken = linkedMapOf<String, String>()
    private val kinds = mutableMapOf<Long, Map<String, String>>()
    private var loaded = false

    fun call(method: String, args: JsonObject, progress: (id: String, fraction: Double) -> Unit): JsonElement = try {
        when (method) {
            "fetchList" -> fetchList(args.string("url") ?: throw invalid("url"), args.bool("reload"))
            "install" -> install(args["entry"]?.jsonObject ?: throw invalid("entry"), args.string("list"), args.string("progressId"), progress)
            "uninstall" -> uninstall(args.string("id") ?: throw invalid("id"))
            "installed" -> installedJson()
            else -> sourceCall(method, args)
        }
    } catch (e: AixFailure) {
        throw e
    } catch (e: IOException) {
        throw AixFailure("network", e.message ?: e.toString())
    } catch (e: Exception) {
        throw AixFailure("failed", e.message ?: e.toString())
    }

    // Lists and packages

    private fun start() {
        if (!AidokuNative.available) throw AixFailure("unsupported", "Aidoku sources are not available on this device")
        AidokuNative.init(host)
    }

    private fun fetchList(url: String, reload: Boolean): JsonElement {
        start()
        val request = if (reload) GET(url, cache = CacheControl.FORCE_NETWORK) else GET(url)
        val data = network.client.newCall(request).execute().use {
            if (!it.isSuccessful) throw AixFailure("http", "HTTP ${it.code} from ${request.url.host}")
            it.body.bytes()
        }
        val list = try {
            Json.parseToJsonElement(AidokuNative.parseList(data, url)).jsonObject
        } catch (e: IOException) {
            throw AixFailure("invalid", e.message ?: e.toString())
        }
        return buildJsonObject {
            put("url", url)
            put("name", list["name"] ?: JsonNull)
            // The list's own field names beside the engine's, so the app can send an entry back to install.
            put("sources", JsonArray(list["sources"]?.jsonArray.orEmpty().map { entryOf(it.jsonObject) }))
        }
    }

    private fun entryOf(entry: JsonObject): JsonObject = JsonObject(
        entry + mapOf(
            "downloadURL" to (entry["packageUrl"] ?: JsonNull),
            "iconURL" to (entry["iconUrl"] ?: JsonNull),
            "baseURL" to (entry["baseUrl"] ?: JsonNull),
            "contentRating" to JsonPrimitive(if (entry["nsfw"]?.jsonPrimitive?.booleanOrNull == true) 2 else 0),
        ),
    )

    private fun install(entry: JsonObject, list: String?, progressId: String?, progress: (String, Double) -> Unit): JsonElement {
        start()
        val id = entry.string("id") ?: throw invalid("entry")
        val packageUrl = entry.string("downloadURL") ?: entry.string("packageUrl") ?: throw invalid("downloadURL")
        val listUrl = list ?: packageUrl
        val data = download(packageUrl) { fraction -> if (progressId != null) progress(progressId, fraction) }
        synchronized(this) {
            ensureLoaded()
            val opened = open(data, null)
            val info = opened.first
            if (info.string("packageId") != id) {
                AidokuNative.close(info["id"]!!.jsonPrimitive.content.toLong())
                throw AixFailure("invalid", "The package is ${info.string("packageId")}, not $id as the source list says")
            }
            val folder = File(directory, id).apply { mkdirs() }
            File(folder, PACKAGE).writeAtomically(data)
            val manifest = buildJsonObject {
                put("entry", entry)
                put("listUrl", listUrl)
                put("sha256", sha256(data))
                put("dynamicSettings", opened.second ?: JsonNull)
            }
            File(folder, MANIFEST).writeAtomically(manifest.toString().toByteArray())
            val icon = File(folder, ICON)
            val iconData = (entry.string("iconURL") ?: entry.string("iconUrl"))?.let { runCatching { download(it) {} }.getOrNull() }
            if (iconData != null) icon.writeAtomically(iconData) else icon.delete()
            val previous = installed[id]
            val now = Installed(entry, listUrl, info, opened.second)
            installed[id] = now
            broken.remove(id)
            if (previous != null && previous.id != now.id) AidokuNative.close(previous.id)
            return installedSource(now)
        }
    }

    private fun uninstall(id: String): JsonElement {
        synchronized(this) {
            ensureLoaded()
            File(directory, id).deleteRecursively()
            installed.remove(id)?.let { AidokuNative.close(it.id) }
            broken.remove(id)
        }
        return JsonNull
    }

    private fun installedJson(): JsonElement {
        synchronized(this) {
            ensureLoaded()
            return buildJsonObject {
                put("installed", JsonArray(installed.values.map(::installedSource)))
                put(
                    "broken",
                    JsonArray(broken.map { (id, reason) -> buildJsonObject { put("id", id); put("reason", reason) } }),
                )
            }
        }
    }

    private fun installedSource(it: Installed): JsonObject = buildJsonObject {
        put("id", it.packageId)
        put("appId", it.id)
        put("name", it.info.string("name").orEmpty())
        put("lang", it.info.string("lang") ?: "all")
        put("languages", it.info["languages"] ?: JsonArray(emptyList()))
        put("version", it.info["version"] ?: JsonPrimitive(0))
        put("iconUrl", it.entry.string("iconURL") ?: it.entry.string("iconUrl"))
        put("nsfw", it.info["nsfw"] ?: JsonPrimitive(false))
        put("baseUrl", it.info.string("baseUrl")?.takeIf { url -> url.isNotEmpty() })
        put("supportsLatest", it.info["supportsLatest"] ?: JsonPrimitive(false))
        put("list", it.listUrl)
    }

    /** Loads [data] into the engine and starts it once; its dynamic settings are probed unless [known] has them. */
    private fun open(data: ByteArray, known: JsonElement?): Pair<JsonObject, JsonElement?> {
        val info = Json.parseToJsonElement(AidokuNative.open(data, known?.takeIf { it !is JsonNull }?.toString())).jsonObject
        val id = info["id"]!!.jsonPrimitive.content.toLong()
        if (known != null) return info to known
        return try {
            val probed = Json.parseToJsonElement(AidokuNative.probe(id))
            // The probe found settings the source declares at run time: reload with them
            if (probed is JsonArray && probed.isNotEmpty()) AidokuNative.open(data, probed.toString())
            info to probed
        } catch (e: IOException) {
            AidokuNative.close(id)
            throw e
        }
    }

    private fun ensureLoaded() {
        if (loaded) return
        loaded = true
        if (!AidokuNative.available) return
        start()
        directory.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
            val id = folder.name
            // Throwable: a library that won't load must not keep the other sources from loading
            try {
                val manifest = Json.parseToJsonElement(File(folder, MANIFEST).readText()).jsonObject
                val data = File(folder, PACKAGE).readBytes()
                check(sha256(data) == manifest.string("sha256")) { "The package changed on disk since it was installed" }
                val dynamic = manifest["dynamicSettings"] ?: JsonNull
                val (info, _) = open(data, dynamic)
                installed[id] = Installed(manifest["entry"]!!.jsonObject, manifest.string("listUrl").orEmpty(), info, dynamic)
            } catch (e: Throwable) {
                broken[id] = e.message ?: e.toString()
            }
        }
    }

    // One source

    private fun source(args: JsonObject): Installed {
        val id = args["source"]?.jsonPrimitive?.contentOrNull?.toLongOrNull() ?: throw invalid("source")
        synchronized(this) {
            ensureLoaded()
            return installed.values.firstOrNull { it.id == id } ?: throw AixFailure("unknownSource", "That Aidoku source is not installed")
        }
    }

    private fun sourceCall(method: String, args: JsonObject): JsonElement {
        val source = source(args)
        val id = source.id
        val page = args["page"]?.jsonPrimitive?.contentOrNull?.toDoubleOrNull()?.toInt() ?: 1
        return when (method) {
            "popular", "latest" -> engine(id, method, mapOf("page" to JsonPrimitive(page)))
            "search" -> engine(
                id,
                "search",
                mapOf(
                    "page" to JsonPrimitive(page),
                    "query" to JsonPrimitive(args.string("query").orEmpty()),
                    "filters" to (args["filters"]?.takeIf { it is JsonArray && it.isNotEmpty() } ?: JsonNull),
                ),
            )
            "filters" -> engine(id, "filters", emptyMap())
            "details" -> {
                val update = engine(id, "update", updateArgs(args, details = true, chapters = false)).jsonObject
                update["manga"] ?: JsonObject(emptyMap())
            }
            "chapters" -> engine(id, "update", updateArgs(args, details = false, chapters = true)).jsonObject["chapters"] ?: JsonArray(emptyList())
            "pages" -> {
                val chapter = args["chapter"]?.jsonObject ?: throw invalid("chapter")
                val pages = engine(
                    id,
                    "pages",
                    mapOf(
                        "url" to JsonPrimitive(chapter.string("url").orEmpty()),
                        "name" to JsonPrimitive(chapter.string("name").orEmpty()),
                        "number" to JsonPrimitive(chapter["chapterNumber"]?.jsonPrimitive?.doubleOrNull ?: -1.0),
                    ),
                ).jsonArray
                JsonArray(
                    pages.mapIndexed { index, p ->
                        buildJsonObject {
                            put("index", index)
                            put("url", p.jsonObject["url"] ?: JsonPrimitive(""))
                            put("imageUrl", p.jsonObject["imageUrl"] ?: JsonNull)
                        }
                    },
                )
            }
            "image" -> {
                val p = args["page"]?.jsonObject ?: throw invalid("page")
                val url = p.string("url").orEmpty()
                val imageUrl = p.string("imageUrl").orEmpty()
                val bytes = AidokuNative.image(id, url, imageUrl)
                buildJsonObject { put("path", store(bytes, "$id\n$url\n$imageUrl\n${p["index"]?.jsonPrimitive?.content}").path) }
            }
            // The engine builds its image requests inside `image`: nothing separate to ask.
            "imageRequest" -> buildJsonObject {
                put("url", args["page"]?.jsonObject?.string("imageUrl"))
                put("headers", JsonObject(emptyMap()))
            }
            // The package's own listings are not exposed by the engine's JSON calls: Popular and Latest cover them.
            "listings" -> JsonArray(emptyList())
            "listing" -> throw AixFailure("unsupported", "This listing")
            "preferences" -> preferences(id)
            "setPreference" -> {
                setPreference(id, args.string("key") ?: throw invalid("key"), args["value"] ?: JsonNull)
                JsonNull
            }
            else -> throw AixFailure("unknownMethod", "Unknown Aidoku call $method")
        }
    }

    private fun engine(id: Long, method: String, args: Map<String, JsonElement>): JsonElement =
        Json.parseToJsonElement(AidokuNative.call(id, method, JsonObject(args).toString()))

    /** The app's manga as the engine reads it: `genre` is one text. */
    private fun updateArgs(args: JsonObject, details: Boolean, chapters: Boolean): Map<String, JsonElement> {
        val manga = args["manga"]?.jsonObject ?: throw invalid("manga")
        val genres = manga["genres"] as? JsonArray
        val engineManga = if (manga["genre"] == null && genres != null) {
            JsonObject(manga + ("genre" to JsonPrimitive(genres.joinToString(", ") { it.jsonPrimitive.content })))
        } else {
            manga
        }
        return mapOf("manga" to engineManga, "details" to JsonPrimitive(details), "chapters" to JsonPrimitive(chapters))
    }

    // Settings, in the shape the Flutter settings screen reads (`type`, `key`, `title`, `summary`, `default`, `entries`)

    private fun preferences(id: Long): JsonElement {
        val settings = engine(id, "settings", emptyMap()).jsonArray
        kinds[id] = settings.mapNotNull { s -> s.jsonObject.string("key")?.let { it to s.jsonObject.string("kind").orEmpty() } }.toMap()
        return JsonArray(settings.mapNotNull { preference(it.jsonObject) })
    }

    private fun preference(s: JsonObject): JsonObject? {
        val key = s.string("key") ?: return null
        val title = s.string("title").orEmpty()
        val value = s["value"] ?: JsonNull
        val options = (s["options"] as? JsonArray).orEmpty().map { it.jsonObject }
        val entries = JsonArray(
            options.map { o ->
                buildJsonObject {
                    put("title", o.string("title").orEmpty())
                    put("value", o["value"]?.jsonPrimitive?.content.orEmpty())
                }
            },
        )
        val type = when (s.string("kind")) {
            "toggle" -> "toggle"
            "select", "segment" -> "list"
            "multi-select" -> "multiselect"
            "text", "stepper", "list" -> "text"
            else -> return null
        }
        return buildJsonObject {
            put("type", type)
            put("key", key)
            put("title", title)
            put("summary", s.string("subtitle") ?: s.string("placeholder") ?: "")
            if (type == "list" || type == "multiselect") put("entries", entries)
            val shown: JsonElement = when (type) {
                "text" -> when (value) {
                    is JsonArray -> JsonPrimitive(value.joinToString(", ") { it.jsonPrimitive.content })
                    is JsonPrimitive -> if (value is JsonNull) JsonPrimitive("") else JsonPrimitive(value.content.removeSuffix(".0"))
                    else -> JsonPrimitive("")
                }
                "list" -> JsonPrimitive((value as? JsonPrimitive)?.takeUnless { it is JsonNull }?.content.orEmpty())
                else -> value
            }
            put("default", shown)
            put("value", shown)
        }
    }

    /** Stores one value through the engine, which keeps its own type for it: the setting's kind says how to read [value]. */
    private fun setPreference(id: Long, key: String, value: JsonElement) {
        if (kinds[id] == null) preferences(id)
        val converted: JsonElement = when (kinds[id]?.get(key)) {
            "toggle" -> value
            "segment" -> if (value is JsonPrimitive && value !is JsonNull) JsonPrimitive(value.content.toIntOrNull() ?: 0) else JsonNull
            "stepper" -> if (value is JsonPrimitive && value !is JsonNull) JsonPrimitive(value.content.toDoubleOrNull() ?: 0.0) else JsonNull
            "list" -> when (value) {
                is JsonArray -> value
                is JsonPrimitive -> if (value is JsonNull) JsonNull else JsonArray(
                    value.content.split(',').map { it.trim() }.filter { it.isNotEmpty() }.map(::JsonPrimitive),
                )
                else -> JsonNull
            }
            else -> value
        }
        engine(id, "setSetting", mapOf("key" to JsonPrimitive(key), "value" to converted))
    }

    // Files

    /** A page image written to `cache/yorin-aix-pages/<hash>` so the reader loads it from disk. */
    private fun store(data: ByteArray, key: String): File {
        val folder = File(context.cacheDir, "yorin-aix-pages").apply { mkdirs() }
        val file = File(folder, sha256(key.toByteArray()))
        file.writeAtomically(data)
        return file
    }

    private fun download(url: String, progress: (Double) -> Unit): ByteArray =
        network.client.newCall(GET(url, cache = CacheControl.FORCE_NETWORK)).execute().use { response ->
            if (!response.isSuccessful) throw AixFailure("http", "HTTP ${response.code} from ${response.request.url.host}")
            val body = response.body
            val total = body.contentLength()
            val out = java.io.ByteArrayOutputStream()
            val buffer = ByteArray(16 * 1024)
            body.byteStream().use { stream ->
                while (true) {
                    val n = stream.read(buffer)
                    if (n < 0) break
                    out.write(buffer, 0, n)
                    if (total > 0) progress((out.size().toDouble() / total).coerceIn(0.0, 1.0))
                }
            }
            out.toByteArray()
        }

    private fun File.writeAtomically(data: ByteArray) {
        val temporary = File(parentFile, "$name.tmp")
        temporary.writeBytes(data)
        if (!temporary.renameTo(this)) {
            temporary.delete()
            throw IllegalStateException("Couldn't write $path")
        }
    }

    private fun invalid(field: String) = AixFailure("invalid", "Missing or invalid $field")

    companion object {
        private const val PACKAGE = "source.aix"
        private const val MANIFEST = "manifest.json"
        private const val ICON = "icon.png"

        fun sha256(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    }
}
