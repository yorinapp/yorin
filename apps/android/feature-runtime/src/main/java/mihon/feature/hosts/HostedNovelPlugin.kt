package mihon.feature.hosts

import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.HostedSourceException
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import logcat.LogPriority
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelBookFile
import mihon.feature.novels.runtime.NovelFilterOption
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelPlugin
import mihon.feature.novels.runtime.NovelPluginDescription
import mihon.feature.novels.runtime.NovelResolveProgress
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.feature.novels.runtime.PluginChapter
import mihon.feature.novels.runtime.SourceNovel
import mihon.feature.novels.runtime.SourcePage
import tachiyomi.core.common.util.system.logcat

/**
 * A [HostedNovelSource] (a Shosetsu script or an IReader source) read by Novels mode like a plugin. The hosted
 * models are the Novels runtime's own shapes, so each call is a copy; a source's failure is shown in its own words.
 */
class HostedNovelPlugin(private val hosted: HostedNovelSource) : NovelPlugin {

    override val sourceId: Long get() = hosted.info.id

    val lang: String get() = hosted.info.lang

    /** [HostedNovelSource.legacyIds]. */
    val legacyIds: List<Long> get() = hosted.legacyIds

    override val description = NovelPluginDescription(
        id = hosted.info.id.toString(),
        name = hosted.info.name,
        version = "",
        site = hosted.info.baseUrl.orEmpty(),
    )

    override suspend fun popularNovels(
        page: Int,
        showLatest: Boolean,
        filters: Map<String, JsonElement>,
    ): List<NovelItem> = guarded { hosted.popular(page).map { NovelItem(it.name, it.path, it.cover) } }

    override suspend fun searchNovels(term: String, page: Int): List<NovelItem> =
        guarded { hosted.search(term, page).map { NovelItem(it.name, it.path, it.cover) } }

    override suspend fun parseNovel(path: String): SourceNovel = guarded {
        val novel = hosted.details(path)
        SourceNovel(
            path = novel.path,
            name = novel.name,
            cover = novel.cover,
            genres = novel.genres,
            summary = novel.summary,
            author = novel.author,
            artist = novel.artist,
            status = novel.status,
            chapters = novel.chapters.map {
                PluginChapter(it.name, it.path, it.releaseTime, it.chapterNumber)
            },
        )
    }

    override suspend fun parsePage(path: String, page: String): SourcePage =
        throw NovelRuntimeException.Plugin("This source has no chapter pages")

    override suspend fun parseChapter(path: String): String = guarded { hosted.chapterText(path) }

    override suspend fun bookFiles(path: String): List<NovelBookFile> =
        throw NovelRuntimeException.Plugin("This source has no book files")

    override suspend fun resolveBookFile(
        candidate: NovelBookFile,
        novelPath: String,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): NovelBookFile = throw NovelRuntimeException.Plugin("This source has no book files")

    override suspend fun filterSuggestions(filterKey: String, query: String): List<NovelFilterOption> = emptyList()

    override suspend fun resolveUrl(path: String, isNovel: Boolean): String {
        val site = hosted.info.baseUrl.orEmpty()
        return if (path.startsWith("http", ignoreCase = true) || site.isEmpty()) {
            path
        } else {
            site.trimEnd('/') + "/" + path.trimStart('/')
        }
    }

    override fun challengePassed(host: String, userAgent: String?) = Unit

    override fun requestedHosts(): Set<String> = emptySet()

    override suspend fun invokeRaw(
        method: String,
        arguments: JsonArray,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): String = throw NovelRuntimeException.Plugin("$method is not available for this source")

    override fun close() = Unit

    private suspend fun <T> guarded(block: suspend () -> T): T = try {
        block()
    } catch (e: HostedSourceException) {
        throw NovelRuntimeException.Plugin(e.message.orEmpty())
    }
}

/**
 * The novel sources of the formats the app hosts itself (Shosetsu, IReader): each manager hands in what it has loaded
 * and Novels mode lists them next to the LNReader plugins, like [mihon.feature.novels.tsundoku.TsundokuNovelSources].
 */
@Inject
@SingleIn(AppScope::class)
class HostedNovelSources {

    class Entry(
        val format: String,
        /** The manager's key for the extension (a Shosetsu script id, an IReader package). */
        val key: String,
        val plugin: HostedNovelPlugin,
        val version: String,
        val repository: String,
    )

    private val byFormat = MutableStateFlow<Map<String, List<Entry>>>(emptyMap())

    val all: StateFlow<Map<String, List<Entry>>> = byFormat.asStateFlow()

    /** Replaces the sources of [format]. */
    fun update(format: String, entries: List<Entry>) {
        byFormat.update { it + (format to entries) }
        byFormat.value.values.flatten().groupBy { it.plugin.sourceId }.values.filter { it.size > 1 }.forEach { same ->
            logcat(LogPriority.WARN) {
                "Source id ${same[0].plugin.sourceId} is taken by ${same[0].key}; left out: " +
                    same.drop(1).joinToString { it.key }
            }
        }
    }

    /** The first source of an id wins; a later one with the same id is left out. */
    private fun entries(): List<Entry> = byFormat.value.values.flatten().distinctBy { it.plugin.sourceId }

    /** Falls back to a legacy id, so a saved novel not yet moved ([moveLegacyNovelIds]) still opens. */
    fun plugin(sourceId: Long): HostedNovelPlugin? = entries().firstOrNull { it.plugin.sourceId == sourceId }?.plugin
        ?: entries().firstOrNull { sourceId in it.plugin.legacyIds }?.plugin

    fun entry(sourceId: Long): Entry? = entries().firstOrNull { it.plugin.sourceId == sourceId }

    /** What Novels mode shows for each, as an installed plugin record. */
    fun records(): List<InstalledNovelPlugin> = entries().map { entry ->
        InstalledNovelPlugin(
            pluginId = "${entry.format}.${entry.plugin.sourceId}",
            name = entry.plugin.description.name,
            site = entry.plugin.description.site,
            lang = entry.plugin.lang,
            version = entry.version,
            repository = entry.repository,
            sha256 = "",
            installedAt = 0,
            ownSourceId = entry.plugin.sourceId,
        )
    }
}
