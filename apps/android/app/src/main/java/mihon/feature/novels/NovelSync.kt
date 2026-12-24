package mihon.feature.novels

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CancellationException
import mihon.feature.novels.runtime.NovelItem
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.novels.runtime.PluginChapter
import mihon.feature.updateerrors.UpdateError
import mihon.feature.updateerrors.UpdateErrorKind
import mihon.feature.updateerrors.UpdateErrorReason
import mihon.feature.updateerrors.UpdateErrorStore
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelDetails
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import java.time.Instant
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneOffset

/** Opens a plugin's listing entry and keeps a plugin novel and its chapters in step with `parseNovel`. */
@Inject
@SingleIn(AppScope::class)
class NovelSync(
    private val manager: NovelSourceManager,
    private val novels: NovelRepository,
    private val chapters: NovelChapterRepository,
    private val errors: UpdateErrorStore,
) {

    /** The stored novel for a listing entry, inserted if new. */
    suspend fun open(sourceId: Long, item: NovelItem): Novel =
        novels.networkToLocal(Novel.create(sourceId, item.path, item.name).copy(coverUrl = item.cover))

    /**
     * parseNovel (and parsePage for paged plugins), merged into the stored novel and its chapters.
     * @return how many chapters were new.
     */
    suspend fun refresh(novel: Novel): Int {
        if (!NovelIds.hasPlugin(novel)) return 0
        val plugin = manager.plugin(novel.sourceId)
        val parsed = plugin.parseNovel(novel.url)
        val items = ArrayList(parsed.chapters.orEmpty())
        val pages = parsed.totalPages ?: 0
        if (plugin.description.hasPages && pages > 1) {
            for (page in 2..pages) items += plugin.parsePage(novel.url, page.toString()).chapters
        }
        novels.updateWithDetails(
            novel.id,
            NovelDetails(
                title = parsed.name.ifBlank { null },
                author = parsed.author,
                artist = parsed.artist,
                description = parsed.summary,
                genres = parsed.genres?.split(',')?.map { it.trim() }?.filter { it.isNotEmpty() },
                status = NovelStatus.code(parsed.status),
                coverUrl = parsed.cover,
            ),
        )
        return chapters.sync(toChapters(items), novel.id)
    }

    /** Checks every plugin novel for new chapters; one that fails is skipped. @return the new chapters. */
    suspend fun refreshLibrary(): Int = refreshLibraryByNovel().sumOf { it.second }

    /** Checks [list] (books are skipped) for new chapters; failures join the "Update errors". @return the new chapters. */
    suspend fun refreshAll(list: List<Novel>): Int =
        refreshLibraryByNovel(only = list.map { it.id }.toSet()).sumOf { it.second }

    /**
     * [refreshLibrary] per novel: those that got new chapters with how many. Books are skipped. The ones that fail
     * are recorded for the "Update errors" screen: all of them replace the last run's, or only [only] on a retry.
     */
    suspend fun refreshLibraryByNovel(only: Set<Long>? = null): List<Pair<Novel, Int>> {
        val fresh = mutableListOf<Pair<Novel, Int>>()
        val failed = mutableListOf<UpdateError>()
        if (only == null) errors.begin(UpdateErrorKind.NOVEL)
        novels.getLibrary().filter { NovelIds.hasPlugin(it.novel) && (only == null || it.novel.id in only) }
            .forEach { item ->
                try {
                    val added = refresh(item.novel)
                    if (added > 0) fresh += item.novel to added
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failed += failure(item.novel, e)
                }
            }
        errors.finish(UpdateErrorKind.NOVEL, failed, System.currentTimeMillis(), only)
        return fresh
    }

    private suspend fun failure(novel: Novel, e: Exception): UpdateError {
        val reason = UpdateErrorReason.of(e)
        return UpdateError(
            kind = UpdateErrorKind.NOVEL,
            id = novel.id,
            title = novel.title,
            sourceId = novel.sourceId,
            sourceName = runCatching { manager.plugin(novel.sourceId).description.name }.getOrDefault(""),
            reason = reason,
            message = e.message.takeIf { reason == UpdateErrorReason.OTHER },
            coverUrl = novel.coverUrl,
        )
    }

    companion object {
        /** Plugin chapters as rows, one per path, numbered from the plugin or the name. */
        fun toChapters(items: List<PluginChapter>): List<NovelChapter> =
            items.distinctBy { it.path }.map { item ->
                NovelChapter.create(
                    url = item.path,
                    name = item.name,
                    number = item.chapterNumber ?: NovelChapterNaming.chapterNumber(item.name) ?: -1.0,
                    volume = NovelChapterNaming.volume(item.name) ?: -1.0,
                ).copy(dateUpload = parseTime(item.releaseTime))
            }

        /** A plugin's release time (ISO date or date-time) in milliseconds; 0 when absent or not understood. */
        fun parseTime(text: String?): Long {
            val value = text?.trim().orEmpty()
            if (value.isEmpty()) return 0
            return runCatching { Instant.parse(value).toEpochMilli() }
                .recoverCatching { OffsetDateTime.parse(value).toInstant().toEpochMilli() }
                .recoverCatching {
                    LocalDate.parse(value.take(10)).atStartOfDay().toInstant(ZoneOffset.UTC).toEpochMilli()
                }
                .getOrDefault(0)
        }
    }
}
