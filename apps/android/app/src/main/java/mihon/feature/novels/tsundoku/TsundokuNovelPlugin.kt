package mihon.feature.novels.tsundoku

import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.FilterList
import eu.kanade.tachiyomi.source.model.SChapter
import eu.kanade.tachiyomi.source.model.SManga
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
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

/**
 * A Tsundoku source read as a novel source: the catalogue and chapter list are the Mihon source's, each chapter's
 * text is `fetchPageText` of its pages. The novel keeps the source's own id.
 */
class TsundokuNovelPlugin(
    private val source: Source,
    private val reader: PageTextReader,
    private val site: String = "",
) : NovelPlugin {

    override val sourceId: Long get() = source.id

    override val description = NovelPluginDescription(
        id = source.id.toString(),
        name = source.name,
        version = "",
        site = site,
    )

    override suspend fun popularNovels(
        page: Int,
        showLatest: Boolean,
        filters: Map<String, JsonElement>,
    ): List<NovelItem> {
        val result = if (showLatest && source.supportsLatest) {
            source.getLatestUpdates(page)
        } else {
            source.getPopularManga(page)
        }
        return result.mangas.map(::item)
    }

    override suspend fun searchNovels(term: String, page: Int): List<NovelItem> =
        source.getSearchManga(page, term, FilterList()).mangas.map(::item)

    override suspend fun parseNovel(path: String): SourceNovel {
        val manga = SManga.create().apply { url = path }
        val update = source.getMangaUpdate(manga, emptyList(), fetchDetails = true, fetchChapters = true)
        val details = update.manga
        return SourceNovel(
            path = path,
            name = details.title.ifBlank { path },
            cover = details.thumbnail_url,
            genres = details.genre,
            summary = details.description,
            author = details.author,
            artist = details.artist,
            status = when (details.status) {
                SManga.ONGOING -> "Ongoing"
                SManga.COMPLETED, SManga.PUBLISHING_FINISHED -> "Completed"
                SManga.ON_HIATUS -> "On Hiatus"
                SManga.CANCELLED -> "Cancelled"
                else -> null
            },
            // The source lists newest first; the reader's list runs oldest first
            chapters = update.chapters.reversed().map(::chapter),
        )
    }

    override suspend fun parsePage(path: String, page: String): SourcePage = SourcePage()

    /** The chapter's pages' text, HTML as it is and plain text as paragraphs. */
    override suspend fun parseChapter(path: String): String {
        val chapter = SChapter.create().apply { url = path }
        val pages = source.getPageList(chapter)
        return pages.map { page -> TsundokuRouting.toHtml(reader.read(page)) }.joinToString("\n")
    }

    override suspend fun bookFiles(path: String): List<NovelBookFile> =
        throw NovelRuntimeException.Plugin("This source has no book files")

    override suspend fun resolveBookFile(
        candidate: NovelBookFile,
        novelPath: String,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): NovelBookFile = throw NovelRuntimeException.Plugin("This source has no book files")

    override suspend fun filterSuggestions(filterKey: String, query: String): List<NovelFilterOption> = emptyList()

    override suspend fun resolveUrl(path: String, isNovel: Boolean): String =
        if (path.startsWith("http", ignoreCase = true) || site.isEmpty()) {
            path
        } else {
            site.trimEnd('/') + "/" + path.trimStart('/')
        }

    override fun challengePassed(host: String, userAgent: String?) = Unit

    override fun requestedHosts(): Set<String> = emptySet()

    override suspend fun invokeRaw(
        method: String,
        arguments: JsonArray,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): String = throw NovelRuntimeException.Plugin("$method is not available for a Tsundoku source")

    override fun close() = Unit

    private fun item(manga: SManga) = NovelItem(name = manga.title, path = manga.url, cover = manga.thumbnail_url)

    private fun chapter(chapter: SChapter) = PluginChapter(
        name = chapter.name,
        path = chapter.url,
        releaseTime = chapter.date_upload.takeIf { it > 0 }?.let { java.time.Instant.ofEpochMilli(it).toString() },
        chapterNumber = chapter.chapter_number.takeIf { it >= 0 }?.toDouble(),
    )
}
