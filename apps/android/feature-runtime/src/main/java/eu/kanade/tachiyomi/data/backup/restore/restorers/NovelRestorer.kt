package eu.kanade.tachiyomi.data.backup.restore.restorers

import dev.zacsweers.metro.Inject
import eu.kanade.tachiyomi.data.backup.models.BackupCategory
import eu.kanade.tachiyomi.data.backup.models.BackupNovel
import eu.kanade.tachiyomi.data.backup.models.ShioriExtras
import eu.kanade.tachiyomi.data.backup.novels.NovelSettingsBackup
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import mihon.feature.novels.NovelPreferences
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelAnnotation
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.model.RestoredNovel
import shiori.domain.novel.model.RestoredNovelHistory
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelRestoreRepository
import shiori.domain.novel.repository.NovelSourceRepoRepository

/** Restores the novels of a backup by the rules in `docs/media-backup-format.md` ("Restore rules (novels)"). */
@Inject
class NovelRestorer(
    private val restoreRepository: NovelRestoreRepository,
    private val categoryRepository: NovelCategoryRepository,
    private val repoRepository: NovelSourceRepoRepository,
    private val preferences: NovelPreferences,
) {

    /**
     * Restores the categories, then [entries] in chunks, then the repos of [extras]. A chunk that fails is retried
     * entry by entry, and each entry that still fails goes to [onError].
     */
    suspend fun restore(
        entries: List<BackupNovel>,
        backupCategories: List<BackupCategory>,
        extras: ShioriExtras?,
        onError: (BackupNovel, Exception) -> Unit,
        onProgress: (BackupNovel) -> Unit,
    ) {
        val categoryIdsByOrder = restoreCategories(backupCategories)
        entries.chunked(CHUNK_SIZE).forEach { chunk ->
            try {
                currentCoroutineContext().ensureActive()
                restoreRepository.restore(chunk.map { it.toRestored(categoryIdsByOrder) })
            } catch (e: Exception) {
                currentCoroutineContext().ensureActive()
                chunk.forEach { entry ->
                    try {
                        restoreRepository.restore(listOf(entry.toRestored(categoryIdsByOrder)))
                    } catch (e: Exception) {
                        currentCoroutineContext().ensureActive()
                        onError(entry, e)
                    }
                }
            }
            chunk.forEach(onProgress)
        }
        extras?.let {
            restoreRepos(it)
            restoreSettings(it)
        }
    }

    /** @return the local id of each backup category, by its order in the backup. */
    private suspend fun restoreCategories(backupCategories: List<BackupCategory>): Map<Long, Long> {
        // Matched by name, case-insensitively, among novel categories only
        val idsByName = categoryRepository.getAll().associate { it.name.lowercase() to it.id }.toMutableMap()
        return backupCategories.sortedBy { it.order }.associate { category ->
            val id = idsByName.getOrPut(category.name.lowercase()) {
                categoryRepository.create(category.name, category.flags)
            }
            category.order to id
        }
    }

    /** A union: a repo already added stays as it is. */
    private suspend fun restoreRepos(extras: ShioriExtras) {
        val known = repoRepository.getAll().mapTo(mutableSetOf()) { it.url }
        extras.novelRepos.filter { it.url.isNotEmpty() && it.url !in known }.forEach {
            repoRepository.save(it.url, it.name)
        }
    }

    /** The `novels.*` keys it has replace the global reader settings; keys it lacks keep theirs. */
    private fun restoreSettings(extras: ShioriExtras) {
        NovelSettingsBackup.fromSettings(extras.settings, preferences.globalReaderSettings())
            ?.let { preferences.saveReaderSettings(it, novelId = 0, perTitle = false) }
        NovelSettingsBackup.profilesFrom(extras.settings)?.let(preferences::restoreProfiles)
    }

    private fun BackupNovel.toRestored(categoryIdsByOrder: Map<Long, Long>) = RestoredNovel(
        novel = Novel.create(sourceId = source, url = url, title = title, kind = NovelKind.from(kind.toLong())).copy(
            author = author,
            artist = artist,
            description = description,
            genre = genres,
            status = status.toLong(),
            coverUrl = coverUrl,
            favorite = favorite,
            dateAdded = dateAdded,
            initialized = description != null,
            viewerFlags = viewerFlags.toLong(),
        ),
        pinnedAt = if (favorite) pinnedAt else 0,
        externalIds = externalIds.associate { it.provider to it.value },
        chapters = chapters.map {
            NovelChapter.create(
                url = it.url,
                name = it.name,
                number = it.number.toDouble(),
                volume = volumeNumber(it.volume),
            )
                .copy(
                    dateUpload = it.dateUpload,
                    dateFetch = it.dateFetch,
                    read = it.read,
                    bookmark = it.bookmark,
                    locator = it.locator,
                    progress = it.progress,
                    lastRead = it.lastRead,
                )
        },
        categoryIds = categories.mapNotNull { categoryIdsByOrder[it] },
        history = history.map { RestoredNovelHistory(it.url, it.lastRead, it.readDuration) },
        tracks = tracks.map {
            NovelTrack(
                id = -1,
                novelId = -1,
                trackerId = it.syncId.toLong(),
                remoteId = it.mediaId,
                libraryId = it.libraryId.takeIf { id -> id != 0L },
                title = it.title,
                lastChapterRead = it.lastEpisodeSeen.toDouble(),
                totalChapters = it.totalEpisodes.toLong(),
                status = it.status.toLong(),
                score = it.score.toDouble(),
                remoteUrl = it.trackingUrl,
                startDate = it.startedWatchingDate,
                finishDate = it.finishedWatchingDate,
                private = it.private,
            )
        },
        annotations = annotations.map {
            NovelAnnotation(
                id = -1,
                novelId = -1,
                chapterUrl = it.chapterUrl,
                locator = it.locator,
                kind = it.kind,
                color = it.color,
                text = it.text,
                note = it.note,
                createdAt = it.createdAt,
                updatedAt = it.updatedAt,
            )
        },
    )

    companion object {
        private const val CHUNK_SIZE = 50

        /** The first number in a volume name (`2`, `Volume 2`, `Vol. 2.5`), -1 when there is none. */
        fun volumeNumber(name: String): Double =
            VOLUME.find(name)?.value?.toDoubleOrNull() ?: -1.0

        private val VOLUME = Regex("""\d+(\.\d+)?""")
    }
}
