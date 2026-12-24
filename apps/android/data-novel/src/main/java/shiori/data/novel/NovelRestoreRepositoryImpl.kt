package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitAsList
import app.cash.sqldelight.async.coroutines.awaitAsOne
import app.cash.sqldelight.async.coroutines.awaitAsOneOrNull
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import shiori.domain.library.LibraryPins
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.RestoredNovel
import shiori.domain.novel.repository.NovelAnnotationRepository
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelRestoreRepository
import shiori.domain.novel.repository.NovelTrackRepository

/**
 * The merge rules of `docs/media-backup-format.md`: entries match on source and url; favorite is ORed and date
 * added, kind and viewer flags come from the backup; chapters match on url, read and bookmark are ORed, and the
 * locator and progress come together from the side with the later `last_read` (a tie keeps the local ones); history
 * keeps the latest time and the longest read time; tracks upsert per tracker; annotations merge by (chapter url,
 * locator, kind) with the later `updated_at` winning ([NovelAnnotationRepository.restore]). The desktop app does the
 * same.
 */
@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class NovelRestoreRepositoryImpl(
    private val database: NovelDatabase,
    private val novelRepository: NovelRepository,
    private val trackRepository: NovelTrackRepository,
    private val annotationRepository: NovelAnnotationRepository,
) : NovelRestoreRepository {

    override suspend fun restore(entries: List<RestoredNovel>, now: Long): List<Long> {
        return database.transactionWithResult {
            entries.map { entry ->
                // A cancelled restore stops between entries and rolls the whole batch back
                currentCoroutineContext().ensureActive()
                restore(entry, now)
            }
        }
    }

    private suspend fun restore(entry: RestoredNovel, now: Long): Long {
        val backup = entry.novel
        val stored = novelRepository.getBySourceAndUrl(backup.sourceId, backup.url)
        val sha = backup.url.takeIf { backup.kind == NovelKind.BOOK && it.startsWith("sha256:") }
            ?.removePrefix("sha256:")
        val novelId = if (stored == null) {
            novelRepository.save(backup.copy(id = -1, fileSha256 = sha)).id
        } else {
            // A never-refreshed entry takes the backup's details; a refreshed one keeps its own
            val details = if (stored.initialized) {
                stored
            } else {
                stored.copy(
                    title = backup.title.ifEmpty { stored.title },
                    author = backup.author,
                    artist = backup.artist,
                    description = backup.description,
                    genre = backup.genre,
                    status = backup.status,
                    coverUrl = backup.coverUrl ?: stored.coverUrl,
                    initialized = backup.description != null,
                )
            }
            novelRepository.save(
                details.copy(
                    favorite = stored.favorite || backup.favorite,
                    dateAdded = if (backup.dateAdded > 0) backup.dateAdded else stored.dateAdded,
                    kind = backup.kind,
                    viewerFlags = backup.viewerFlags,
                    fileSha256 = stored.fileSha256 ?: sha,
                ),
            )
            stored.id
        }

        // The later of the device's pin and the backup's (`setPin` skips a novel out of the library).
        val localPin = if (stored == null) null else database.novel_pinQueries.getPin(novelId).awaitAsOneOrNull() ?: 0
        val pin = LibraryPins.restored(localPin, entry.pinnedAt)
        if (pin > 0 && pin != localPin) database.novel_pinQueries.setPin(pin, novelId)

        // The last value per provider wins, replacing what is stored
        if (entry.externalIds.isNotEmpty()) novelRepository.setExternalIds(novelId, entry.externalIds)

        val chapterIds = restoreChapters(novelId, entry.chapters, now)

        entry.categoryIds.forEach { database.novel_categoriesQueries.insert(novelId, it) }

        entry.history.forEach { h ->
            val chapterId = chapterIds[h.chapterUrl] ?: return@forEach
            database.novel_historyQueries.restoreUpsert(chapterId, h.lastRead, h.readDurationMs)
        }

        entry.tracks.forEach { trackRepository.upsert(it.copy(novelId = novelId)) }
        annotationRepository.restore(novelId, entry.annotations)
        return novelId
    }

    private suspend fun restoreChapters(novelId: Long, chapters: List<NovelChapter>, now: Long): Map<String, Long> {
        val queries = database.novel_chapterQueries
        val byUrl = HashMap<String, NovelChapter>()
        queries.getByNovelId(novelId).awaitAsList().forEach { byUrl.putIfAbsent(it.url, it.toDomain()) }
        val ids = HashMap<String, Long>()
        byUrl.forEach { (url, c) -> ids[url] = c.id }
        chapters.forEachIndexed { index, backup ->
            val local = byUrl[backup.url]
            if (local != null) {
                val read = local.read || backup.read
                val bookmark = local.bookmark || backup.bookmark
                val backupHasPosition = backup.locator != null || backup.progress > 0
                val localHasPosition = local.locator != null || local.progress > 0
                val takeBackup = backupHasPosition && (backup.lastRead > local.lastRead || !localHasPosition)
                val locator = if (takeBackup) backup.locator else local.locator
                val progress = if (takeBackup) backup.progress else local.progress
                val lastRead = if (takeBackup) maxOf(local.lastRead, backup.lastRead) else local.lastRead
                queries.restoreState(read, bookmark, locator, progress, lastRead, local.id)
                byUrl[backup.url] = local.copy(
                    read = read,
                    bookmark = bookmark,
                    locator = locator,
                    progress = progress,
                    lastRead = lastRead,
                )
            } else {
                val id = queries.restoreInsert(
                    novelId = novelId,
                    url = backup.url,
                    name = backup.name,
                    number = backup.number,
                    volume = backup.volume,
                    sourceOrder = index.toLong(),
                    dateUpload = backup.dateUpload,
                    dateFetch = if (backup.dateFetch > 0) backup.dateFetch else now,
                    read = backup.read,
                    bookmark = backup.bookmark,
                    locator = backup.locator,
                    progress = backup.progress,
                    lastRead = backup.lastRead,
                ).awaitAsOne()
                ids[backup.url] = id
                byUrl[backup.url] = backup.copy(id = id, novelId = novelId)
            }
        }
        return ids
    }
}
