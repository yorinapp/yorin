package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.animesource.online.AnimeHttpSource
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.Page
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import eu.kanade.tachiyomi.source.model.UpdateStrategy
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * The JSON forms of the extension host protocol, the same as Yorin Server's host and the iOS runtime
 * (`LocalExtensionModels.swift`): manga, chapters, pages and sources. Source ids are strings (they exceed 2^53).
 */
object HostJson {

    fun manga(manga: SManga, fallback: SManga? = null): JsonObject = buildJsonObject {
        // A details answer may leave url and title unset (Mihon keeps its own).
        put("url", runCatching { manga.url }.getOrNull() ?: fallback?.url)
        put("title", runCatching { manga.title }.getOrNull() ?: fallback?.title)
        put("artist", manga.artist)
        put("author", manga.author)
        put("description", manga.description)
        put("genre", manga.genre)
        put("status", manga.status)
        put("thumbnailUrl", manga.thumbnail_url)
        put("updateStrategy", manga.update_strategy.name)
        put("initialized", manga.initialized)
        if (manga.memo.isNotEmpty()) put("memo", manga.memo)
    }

    fun mangaFrom(o: JsonObject): SManga = SManga.create().apply {
        url = o.string("url")
        title = o.stringOrNull("title").orEmpty()
        artist = o.stringOrNull("artist")
        author = o.stringOrNull("author")
        description = o.stringOrNull("description")
        genre = o.stringOrNull("genre")
        status = (o["status"] as? JsonPrimitive)?.content?.toIntOrNull() ?: SManga.UNKNOWN
        thumbnail_url = o.stringOrNull("thumbnailUrl")
        update_strategy = o.stringOrNull("updateStrategy")
            ?.let { s -> UpdateStrategy.entries.firstOrNull { it.name == s } }
            ?: UpdateStrategy.ALWAYS_UPDATE
        initialized = (o["initialized"] as? JsonPrimitive)?.content == "true"
        (o["memo"] as? JsonObject)?.let { memo = it }
    }

    fun chapter(chapter: SChapter): JsonObject = buildJsonObject {
        put("url", chapter.url)
        put("name", chapter.name)
        put("dateUpload", chapter.date_upload)
        put("chapterNumber", chapter.chapter_number)
        put("scanlator", chapter.scanlator)
        if (chapter.memo.isNotEmpty()) put("memo", chapter.memo)
    }

    fun chapterFrom(o: JsonObject): SChapter = SChapter.create().apply {
        url = o.string("url")
        name = o.stringOrNull("name").orEmpty()
        date_upload = (o["dateUpload"] as? JsonPrimitive)?.content?.toLongOrNull() ?: 0L
        chapter_number = (o["chapterNumber"] as? JsonPrimitive)?.content?.toFloatOrNull() ?: -1f
        scanlator = o.stringOrNull("scanlator")
        (o["memo"] as? JsonObject)?.let { memo = it }
    }

    fun page(index: Int, page: Page): JsonObject = buildJsonObject {
        put("index", index)
        put("url", page.url)
        put("imageUrl", page.imageUrl)
    }

    fun pageFrom(o: JsonObject): Page = Page(
        index = (o["index"] as? JsonPrimitive)?.content?.toIntOrNull() ?: 0,
        url = o.stringOrNull("url").orEmpty(),
        imageUrl = o.stringOrNull("imageUrl"),
    )

    /**
     * A source as `sources` and `install` list it. `headers` is this host's addition: the source's request headers,
     * which the app sends with cover images (Mihon loads covers with them).
     */
    fun source(source: Source, pkgName: String): JsonObject = buildJsonObject {
        put("id", source.id.toString())
        put("name", source.name)
        put("lang", source.lang)
        put("supportsLatest", source.supportsLatest)
        put("pkgName", pkgName)
        put("family", "manga")
        put("configurable", source is ConfigurableSource || source is app.yorin.yorin_extensions.hosted.HostedSettingsSource)
        // A Tsundoku source: its chapters are text, read with `pageText`, and the app files it under Novels.
        if (NovelSources.classify(source).route == NovelSources.Route.Novels) put("novel", true)
        // Ids an IReader source was listed under before: the app moves what it saved under one to `id`.
        val legacyIds = (source as? app.yorin.yorin_extensions.hosted.HostedNovelCatalogue)?.legacyIds.orEmpty()
        if (legacyIds.isNotEmpty()) put("legacyIds", JsonArray(legacyIds.map { JsonPrimitive(it.toString()) }))
        if (source is app.yorin.yorin_extensions.hosted.HostedImages) {
            put("baseUrl", source.baseUrl)
            put("versionId", 1)
            put("headers", buildJsonObject { for ((name, value) in source.headers) put(name, value) })
        }
        if (source is HttpSource) {
            put("baseUrl", runCatching { source.baseUrl }.getOrNull())
            put("versionId", source.versionId)
            val headers = runCatching { source.headers }.getOrNull()
            if (headers != null) {
                put("headers", buildJsonObject { for ((name, value) in headers) put(name, value) })
            }
        }
    }

    /** An Aniyomi source, listed like [source] with `family: "anime"`. */
    fun animeSource(source: AnimeSource, pkgName: String): JsonObject = buildJsonObject {
        put("id", source.id.toString())
        put("name", source.name)
        put("lang", source.lang)
        put("supportsLatest", source.supportsLatest)
        put("pkgName", pkgName)
        put("family", "anime")
        put("configurable", source is ConfigurableAnimeSource)
        if (source is AnimeHttpSource) {
            put("baseUrl", runCatching { source.baseUrl }.getOrNull())
            put("versionId", source.versionId)
            val headers = runCatching { source.headers }.getOrNull()
            if (headers != null) {
                put("headers", buildJsonObject { for ((name, value) in headers) put(name, value) })
            }
        }
    }

    fun extension(extension: LoadedExtension): JsonObject = buildJsonObject {
        put("pkgName", extension.pkgName)
        put("family", extension.family)
        put("name", extension.name)
        put("versionName", extension.versionName)
        put("versionCode", extension.versionCode)
        put("libVersion", extension.libVersion)
        put("contentWarning", extension.contentWarning)
        put("signatures", JsonArray(extension.signatures.map(::JsonPrimitive)))
        put("isShared", extension.isShared)
        if (extension.systemInstall) put("systemInstall", true)
        put("loaded", true)
        val langs = (extension.sources.map { it.lang } + extension.animeSources.map { it.lang }).toSet()
        put("lang", when (langs.size) { 0 -> ""; 1 -> langs.first(); else -> "all" })
        put(
            "sources",
            JsonArray(
                extension.sources.map { source(it, extension.pkgName) } +
                    extension.animeSources.map { animeSource(it, extension.pkgName) },
            ),
        )
    }

    /** An installed extension that did not load: `loaded: false`, its `reason` code and `message`. */
    fun notLoaded(extension: NotLoadedExtension): JsonObject = buildJsonObject {
        put("pkgName", extension.pkgName)
        put("family", extension.family)
        put("name", extension.name)
        put("versionName", extension.versionName)
        put("versionCode", extension.versionCode)
        extension.libVersion?.let { put("libVersion", it) }
        put("signatures", JsonArray(extension.signatures.map(::JsonPrimitive)))
        put("isShared", extension.isShared)
        put("loaded", false)
        put("reason", extension.reason)
        put("message", extension.message)
        extension.signatureHash?.let { put("signatureHash", it) }
        put("lang", "")
        put("sources", JsonArray(emptyList()))
    }

    fun result(value: JsonElement): String = buildJsonObject { put("result", value) }.toString()

    fun error(code: String, message: String?, details: JsonObject? = null): String = buildJsonObject {
        put(
            "error",
            buildJsonObject {
                put("code", code)
                put("message", message ?: code)
                if (details != null) put("details", details)
            },
        )
    }.toString()
}

/** A refused call: its protocol error code (`badRequest`, `unknownSource`, `unsupported`, …) and message. */
class HostException(val code: String, message: String) : Exception(message)

fun JsonObject.string(key: String): String = stringOrNull(key) ?: throw HostException("badRequest", "missing $key")

fun JsonObject.stringOrNull(key: String): String? =
    (this[key] as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.content

fun JsonObject.obj(key: String): JsonObject = this[key] as? JsonObject ?: throw HostException("badRequest", "missing $key")

fun JsonObject.strings(key: String): List<String> = (this[key] as? JsonArray)?.map {
    (it as? JsonPrimitive)?.takeIf { p -> p.isString }?.content ?: throw HostException("badRequest", "expected a string")
}.orEmpty()

fun JsonObject.int(key: String): Int? = (this[key] as? JsonPrimitive)?.content?.toIntOrNull()
