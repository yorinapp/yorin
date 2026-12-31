package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.animesource.online.AnimeHttpSource
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.network.awaitSuccess
import eu.kanade.tachiyomi.source.CatalogueSource
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.MangasPage
import eu.kanade.tachiyomi.source.online.HttpSource
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import java.util.concurrent.ConcurrentHashMap
import kotlinx.serialization.SerializationException
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import mihon.data.extension.host.FilterJson
import java.io.IOException
import app.yorin.yorin_extensions.hosted.HostedImages

/** An installed extension whose sources are loaded. */
class LoadedExtension(
    val pkgName: String,
    val name: String,
    val versionName: String,
    val versionCode: Long,
    val libVersion: Double,
    val contentWarning: String,
    val signatures: List<String>,
    val sources: List<Source>,
    /** `manga` (Mihon) or `anime` (Aniyomi); an anime extension's sources are [animeSources] and [sources] is empty. */
    val family: String = "manga",
    val animeSources: List<AnimeSource> = emptyList(),
    /** Installed system-wide as its own app (Mihon's "shared"), not copied into this app's private folder. */
    val isShared: Boolean = false,
    /** The APK its classes came from. */
    val apkPath: String? = null,
    /** An update was handed to Android's installer: this is still the version in use. */
    val systemInstall: Boolean = false,
) {
    fun withSystemInstall() = LoadedExtension(
        pkgName, name, versionName, versionCode, libVersion, contentWarning, signatures, sources, family, animeSources,
        isShared, apkPath, systemInstall = true,
    )
}

/** Where extensions come from and go: on Android, [ApkExtensionRegistry]; tests use a fake. */
interface ExtensionRegistry {
    fun installed(): List<LoadedExtension>

    /** `install` `{apkUrl | path, signingKeys?, trustedExtensions?, allowedContentWarnings?, pkgName?}`. */
    fun install(args: JsonObject): LoadedExtension

    /**
     * Removes [pkgName]: a private copy is deleted (`true`); a shared one opens Android's uninstall and answers
     * `"system"`, the package broadcast then removes it.
     */
    fun uninstall(pkgName: String): JsonElement

    /** `repo` `{url}`: `{store, extensions}`. */
    fun repo(url: String): JsonElement

    /** Installed extensions that did not load (untrusted, unsupported lib, failed), shown with their reason. */
    fun notLoaded(): List<NotLoadedExtension> = emptyList()

    /** `configure` `{repositories: [{url, signingKey?}]}`: the app's repositories, whose keys make extensions trusted. */
    fun configure(args: JsonObject): JsonElement = throw HostException("unsupported", "not available here")

    /** `trust` `{pkgName, versionCode, signatureHash}` or `{revokeAll: true}`. */
    fun trust(args: JsonObject): JsonElement = throw HostException("unsupported", "not available here")

    /** `appInfo` `{pkgName}`: Android's App info page of a shared extension. */
    fun appInfo(pkgName: String): JsonElement = throw HostException("unsupported", "not available here")

    /** The icon file of an installed extension (its package's icon), or null. */
    fun iconPath(pkgName: String): String? = null
}

/** A configurable source's settings screen as JSON (`preferences`); Android's needs androidx.preference. */
fun interface SourceSettings {
    fun preferences(source: ConfigurableSource, set: JsonObject?): JsonElement

    /** The same for an Aniyomi source's settings screen. */
    fun animePreferences(source: ConfigurableAnimeSource, set: JsonObject?): JsonElement =
        throw HostException("unsupported", "anime settings are not available here")
}

/**
 * Runs Mihon extensions behind one call, `call(method, json) -> json`, the protocol of Yorin Server's host and the
 * iOS runtime (docs/flutter-rewrite.md section 5). Every answer is `{"result": ...}` or
 * `{"error": {"code", "message"}}`. Methods:
 * - `repo` `{url}`, `install` (see [ExtensionRegistry.install]), `installed` `{}`, `uninstall` `{pkgName}`,
 *   `sources` `{}`. A source is `{id, name, lang, …, novel?, legacyIds?}`, ids as strings; `legacyIds` are the ids a
 *   hosted IReader source had before. In `sources` the first source with an id wins (the others are left out and
 *   logged), and a `source` argument naming a legacy id that no source owns reaches the source that had it.
 * - `popular`, `latest` `{source, page}`; `search` `{source, page, query, filters?}`: `{mangas, hasNextPage}`.
 * - `filters` `{source}`: [FilterJson]; `search` takes them back.
 * - `details` `{source, manga}`, `chapters` `{source, manga}`, `pages` `{source, chapter}`.
 * - `image` `{source, page}` and `cover` `{source, url}`: unlike the other hosts the bytes stay out of the channel;
 *   the image is downloaded through the source's client to [images] and the answer is `{imageUrl, contentType, path}`.
 * - `preferences` `{source, set?}`: `{preferences, rejected}`.
 * - Aniyomi (anime) extensions install and list like the others (`family: "anime"`); their sources answer the
 *   `anime.*` methods of [AnimeHost].
 */
class ExtensionHost(
    private val registry: ExtensionRegistry,
    private val images: ImageFiles,
    private val settings: SourceSettings? = null,
    private val sourceFiles: SourcePreferenceFiles? = null,
    private val http: HostHttp? = null,
    /** The `hosted.*` calls (Kotatsu, Shosetsu and IReader, [app.yorin.yorin_extensions.hosted.HostedSources]), when this host has them. */
    private val hosted: ((String, JsonObject) -> JsonElement)? = null,
    /** A warning for the app's log. */
    private val warn: (String) -> Unit = {},
) {
    private val anime = AnimeHost(registry, settings)

    private val json = Json {
        ignoreUnknownKeys = true
        explicitNulls = false
    }

    /** Runs [method] with the JSON object [args]; never throws. */
    fun call(method: String, args: String): String = try {
        val obj = if (args.isBlank()) {
            JsonObject(emptyMap())
        } else {
            json.parseToJsonElement(args) as? JsonObject ?: throw HostException("badRequest", "arguments must be a JSON object")
        }
        HostJson.result(dispatch(method, obj))
    } catch (e: HostException) {
        HostJson.error(e.code, e.message)
    } catch (e: HttpException) {
        HostJson.error("http", "HTTP ${e.code}", HostFailures.latest(e.code)?.toJson())
    } catch (e: IOException) {
        HostJson.error("network", e.message ?: e.javaClass.simpleName)
    } catch (e: SerializationException) {
        HostJson.error("badRequest", e.message)
    } catch (e: Throwable) {
        HostJson.error("failed", "${e.javaClass.simpleName}: ${e.message}")
    }

    private fun dispatch(method: String, args: JsonObject): JsonElement = when (method) {
        "repo" -> registry.repo(args.string("url"))
        "install" -> HostJson.extension(registry.install(args))
        "installed" -> JsonArray(
            (registry.installed().map(HostJson::extension) + registry.notLoaded().map(HostJson::notLoaded)).map(::withIcon),
        )
        "restoreSourcePreferences" -> (sourceFiles ?: throw HostException("unsupported", "not available here")).restore(args)
        "sourceSettings" -> (sourceFiles ?: throw HostException("unsupported", "not available here")).settings(args)
        "http" -> (http ?: throw HostException("unsupported", "not available here")).send(args)
        "cookies" -> (http ?: throw HostException("unsupported", "not available here")).cookies(args)
        "clearCookies" -> {
            // The addresses of the extension's own sources, as native does for its manga sources; an anime extension's too.
            val pkgName = args.string("pkgName")
            val extension = registry.installed().firstOrNull { it.pkgName == pkgName }
                ?: throw HostException("notInstalled", "$pkgName is not installed")
            val urls = extension.sources.filterIsInstance<HttpSource>().mapNotNull { runCatching { it.baseUrl }.getOrNull() } +
                extension.animeSources.filterIsInstance<AnimeHttpSource>().mapNotNull { runCatching { it.baseUrl }.getOrNull() }
            JsonPrimitive((http ?: throw HostException("unsupported", "not available here")).clearCookies(urls))
        }
        "uninstall" -> registry.uninstall(args.string("pkgName"))
        "hosted.repo", "hosted.install" -> (hosted ?: throw HostException("unsupported", "not available here"))(method, args)
        "configure" -> registry.configure(args)
        "trust" -> registry.trust(args)
        "appInfo" -> registry.appInfo(args.string("pkgName"))
        "sources" -> sources()
        "pageText" -> {
            val source = source(args)
            val page = HostJson.pageFrom(args.obj("page"))
            if (NovelSources.classify(source).route != NovelSources.Route.Novels) {
                throw HostException("unsupported", NovelSources.NO_READER)
            }
            buildJsonObject { put("text", NovelSources.pageText(source, page)) }
        }
        "popular" -> mangasPage(args) { source, page -> source.getPopularManga(page) }
        "latest" -> mangasPage(args) { source, page ->
            if (!source.supportsLatest) throw HostException("unsupported", "${source.name} has no latest updates")
            source.getLatestUpdates(page)
        }
        "search" -> mangasPage(args) { source, page ->
            val filters = source.getFilterList()
            (args["filters"] as? JsonArray)?.let { FilterJson.apply(filters, it) }
            source.getSearchManga(page, args.stringOrNull("query").orEmpty(), filters)
        }
        "filters" -> FilterJson.encode(catalogue(args).getFilterList())
        "details" -> {
            val source = source(args)
            val manga = HostJson.mangaFrom(args.obj("manga"))
            val update = runBlocking {
                mangaLock(source).withLock {
                    source.getMangaUpdate(manga, emptyList(), fetchDetails = true, fetchChapters = false)
                }
            }
            HostJson.manga(update.manga, manga)
        }
        "chapters" -> {
            val source = source(args)
            val manga = HostJson.mangaFrom(args.obj("manga"))
            val update = runBlocking {
                mangaLock(source).withLock {
                    source.getMangaUpdate(manga, emptyList(), fetchDetails = false, fetchChapters = true)
                }
            }
            JsonArray(
                update.chapters.map { chapter ->
                    if (source is HttpSource) source.prepareNewChapter(chapter, manga)
                    HostJson.chapter(chapter)
                },
            )
        }
        "update" -> {
            // Native's one call: `getMangaUpdate(manga, storedChapters, fetchDetails, fetchChapters)`.
            val source = source(args)
            val manga = HostJson.mangaFrom(args.obj("manga"))
            val existing = (args["chapters"] as? JsonArray).orEmpty().map { HostJson.chapterFrom(it as JsonObject) }
            val fetchDetails = (args["fetchDetails"] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
            val fetchChapters = (args["fetchChapters"] as? JsonPrimitive)?.content?.toBooleanStrictOrNull() ?: true
            val update = runBlocking {
                mangaLock(source).withLock {
                    source.getMangaUpdate(manga, existing, fetchDetails, fetchChapters)
                }
            }
            buildJsonObject {
                put("manga", HostJson.manga(update.manga, manga))
                put(
                    "chapters",
                    JsonArray(
                        update.chapters.map { chapter ->
                            if (source is HttpSource) source.prepareNewChapter(chapter, manga)
                            HostJson.chapter(chapter)
                        },
                    ),
                )
            }
        }
        "pages" -> {
            val source = source(args)
            val pages = runBlocking { source.getPageList(HostJson.chapterFrom(args.obj("chapter"))) }
            JsonArray(pages.mapIndexed { i, page -> HostJson.page(i, page) })
        }
        "image" -> image(args)
        "cover" -> cover(args)
        "preferences" -> {
            (source(args) as? app.yorin.yorin_extensions.hosted.HostedSettingsSource)?.let { return it.preferences(args["set"] as? JsonObject) }
            val source = source(args) as? ConfigurableSource
                ?: throw HostException("unsupported", "the source has no settings")
            val settings = settings ?: throw HostException("unsupported", "settings are not available here")
            settings.preferences(source, args["set"] as? JsonObject)
        }
        else -> if (method.startsWith("anime.")) anime.dispatch(method.removePrefix("anime."), args)
        else throw HostException("unknownMethod", "unknown method $method")
    }

    private fun sources(): JsonArray {
        val taken = HashMap<Long, String>()
        return JsonArray(
            registry.installed().flatMap { e ->
                // A Tsundoku source without a text reader is not loaded (NovelSources); the others are listed, novels flagged.
                e.sources.filter { NovelSources.classify(it).route != NovelSources.Route.NotLoaded }
                    .filter { source ->
                        val owner = taken.putIfAbsent(source.id, e.pkgName)
                        if (owner != null) warn("Source id ${source.id} is taken by $owner; left out: ${source.name} (${e.pkgName})")
                        owner == null
                    }
                    .map { HostJson.source(it, e.pkgName) } + e.animeSources.map { HostJson.animeSource(it, e.pkgName) }
            },
        )
    }

    /** An installed extension's JSON with `iconPath`, the file of its package's icon, when it has one. */
    private fun withIcon(extension: JsonObject): JsonObject {
        val pkg = (extension["pkgName"] as? JsonPrimitive)?.content ?: return extension
        val path = registry.iconPath(pkg) ?: return extension
        return JsonObject(extension + ("iconPath" to JsonPrimitive(path)))
    }

    /**
     * Native asks for details and chapters in one `getMangaUpdate` call; the app asks for them separately and at once,
     * and Keiyoushi's extensions throw when that call overlaps for the same manga. They key the guard by their own
     * normalised URL, which the app's two calls don't always share, so the lock is per source.
     */
    private val mangaLocks = ConcurrentHashMap<Long, Mutex>()

    private fun mangaLock(source: Source): Mutex = mangaLocks.getOrPut(source.id) { Mutex() }

    private fun source(args: JsonObject): Source {
        val id = (args["source"] as? JsonPrimitive)?.content ?: throw HostException("badRequest", "missing source")
        val all = registry.installed().flatMap { it.sources }
        return all.firstOrNull { it.id.toString() == id }
            // A saved novel not yet moved to the source's new id still opens.
            ?: all.firstOrNull { source ->
                (source as? app.yorin.yorin_extensions.hosted.HostedNovelCatalogue)?.legacyIds.orEmpty().any { it.toString() == id }
            }
            ?: throw HostException("unknownSource", "no source $id")
    }

    private fun catalogue(args: JsonObject): CatalogueSource =
        source(args) as? CatalogueSource ?: throw HostException("unsupported", "not a catalogue source")

    private fun httpSource(args: JsonObject): HttpSource =
        source(args) as? HttpSource ?: throw HostException("unsupported", "not an HTTP source")

    private fun mangasPage(args: JsonObject, load: suspend (CatalogueSource, Int) -> MangasPage): JsonElement {
        val source = catalogue(args)
        val result = runBlocking { load(source, args.int("page") ?: 1) }
        return buildJsonObject {
            put("mangas", JsonArray(result.mangas.map { HostJson.manga(it) }))
            put("hasNextPage", result.hasNextPage)
        }
    }

    private fun image(args: JsonObject): JsonElement {
        (source(args) as? HostedImages)?.let { return hostedImage(it, source(args), args) }
        val source = httpSource(args)
        val page = HostJson.pageFrom(args.obj("page"))
        return runBlocking {
            val imageUrl = page.imageUrl ?: source.getImageUrl(page).also { page.imageUrl = it }
            images.cached(source.id, imageUrl)?.let { return@runBlocking it.json() }
            source.getImage(page).use { response -> images.save(source.id, imageUrl, response).json() }
        }
    }

    /** A cover as Mihon loads it: `GET url` with the source's headers through its client. */
    private fun cover(args: JsonObject): JsonElement {
        (source(args) as? HostedImages)?.let { return hostedCover(it, source(args), args) }
        val source = httpSource(args)
        val url = args.string("url")
        return runBlocking {
            images.cached(source.id, url)?.let { return@runBlocking it.json() }
            source.client.newCall(GET(url, source.headers)).awaitSuccess().use { response ->
                images.save(source.id, url, response).json()
            }
        }
    }

    /** A hosted source's page: its own image address when it has none yet, then the app's client with its headers. */
    private fun hostedImage(hosted: HostedImages, source: Source, args: JsonObject): JsonElement {
        val page = HostJson.pageFrom(args.obj("page"))
        return runBlocking {
            val imageUrl = page.imageUrl ?: hosted.imageUrl(page).also { page.imageUrl = it }
            images.cached(source.id, imageUrl)?.let { return@runBlocking it.json() }
            hosted.client.newCall(GET(imageUrl, hosted.headers)).awaitSuccess().use { response ->
                images.save(source.id, imageUrl, response).json()
            }
        }
    }

    private fun hostedCover(hosted: HostedImages, source: Source, args: JsonObject): JsonElement {
        val url = args.string("url")
        return runBlocking {
            images.cached(source.id, url)?.let { return@runBlocking it.json() }
            hosted.client.newCall(GET(url, hosted.headers)).awaitSuccess().use { response ->
                images.save(source.id, url, response).json()
            }
        }
    }
}
