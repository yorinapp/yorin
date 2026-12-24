package eu.kanade.tachiyomi.data.backup.create.creators

import dev.zacsweers.metro.Inject
import eu.kanade.tachiyomi.data.backup.create.BackupOptions
import eu.kanade.tachiyomi.data.backup.models.Backup
import eu.kanade.tachiyomi.data.backup.models.BackupAnimeHistory
import eu.kanade.tachiyomi.data.backup.models.BackupAnimeSource
import eu.kanade.tachiyomi.data.backup.models.BackupAnimeTracking
import eu.kanade.tachiyomi.data.backup.models.BackupCategory
import eu.kanade.tachiyomi.data.backup.models.BackupExternalId
import eu.kanade.tachiyomi.data.backup.models.BackupNovel
import eu.kanade.tachiyomi.data.backup.models.BackupNovelAnnotation
import eu.kanade.tachiyomi.data.backup.models.BackupNovelChapter
import eu.kanade.tachiyomi.data.backup.models.BackupNovelRepo
import eu.kanade.tachiyomi.data.backup.models.MediaBackupFields
import eu.kanade.tachiyomi.data.backup.models.ShioriExtras
import eu.kanade.tachiyomi.data.backup.novels.NovelSettingsBackup
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flow
import mihon.feature.novels.NovelPreferences
import mihon.feature.novels.runtime.NovelSourceManager
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelAnnotationRepository
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelSourceRepoRepository
import shiori.domain.novel.repository.NovelTrackRepository

/**
 * Novels in a backup (`docs/media-backup-format.md`, "Novels"): the library with its chapters that have state,
 * history, tracks, external ids and annotations, the novel categories, the LNReader repos and the reader's `novels.*` settings.
 * Never written: book files and their paths, OPDS credentials, downloaded chapters.
 */
@Inject
class NovelBackupCreator(
    private val novelRepository: NovelRepository,
    private val chapterRepository: NovelChapterRepository,
    private val categoryRepository: NovelCategoryRepository,
    private val trackRepository: NovelTrackRepository,
    private val annotationRepository: NovelAnnotationRepository,
    private val repoRepository: NovelSourceRepoRepository,
    private val sourceManager: NovelSourceManager,
    private val preferences: NovelPreferences,
) {

    /** One entry at a time: only the chapters of the novel being written are in memory. */
    operator fun invoke(options: BackupOptions): Flow<BackupNovel> = flow {
        if (!options.novels) return@flow
        val orderById = categoryRepository.getAll().associate { it.id to it.order }
        for (item in novelRepository.getLibrary()) emit(backupNovel(item, options, orderById))
    }

    /** Fills the novel fields of [metadata]; with no novels and no repos they stay empty. */
    suspend fun fillMetadata(metadata: Backup, sourceIds: Set<Long>, options: BackupOptions) {
        if (!options.novels) return
        if (options.categories) {
            metadata.backupNovelCategories = categoryRepository.getAll().map {
                BackupCategory(name = it.name, order = it.order, id = it.id, flags = it.flags)
            }
        }
        val names = runCatching { sourceManager.installed().valid.associate { it.sourceId to it.name } }
            .getOrDefault(emptyMap())
        metadata.backupNovelSources = sourceIds.sorted().map { BackupAnimeSource(names[it].orEmpty(), it) }
        val repos = repoRepository.getAll().filter { it.kind == "lnreader" }.map { BackupNovelRepo(it.url, it.name) }
        val settings = if (options.appSettings) {
            NovelSettingsBackup.toSettings(
                preferences.globalReaderSettings(),
                preferences.profilesText(),
            )
        } else {
            emptyList()
        }
        if (repos.isNotEmpty() || settings.isNotEmpty()) {
            val extras = metadata.shioriExtras ?: ShioriExtras(
                formatVersion = MediaBackupFields.EXTRAS_CURRENT_FORMAT_VERSION,
                appId = AnimeBackupCreator.APP_ID,
            )
            metadata.shioriExtras = extras.copy(novelRepos = repos, settings = extras.settings + settings)
        }
    }

    private suspend fun backupNovel(
        item: LibraryNovel,
        options: BackupOptions,
        orderById: Map<Long, Long>,
    ): BackupNovel {
        val novel = item.novel
        val history = chapterRepository.getHistory(novel.id)
        val chapters = chapterRepository.getByNovelId(novel.id)
        val urlsById = chapters.associate { it.id to it.url }
        val started = history.mapTo(mutableSetOf()) { it.chapterId }
        return BackupNovel(
            source = novel.sourceId,
            url = novel.url,
            title = novel.title,
            author = novel.author?.takeIf { it.isNotEmpty() },
            artist = novel.artist?.takeIf { it.isNotEmpty() },
            description = novel.description?.takeIf { it.isNotEmpty() },
            genres = novel.genre,
            status = novel.status.toInt(),
            coverUrl = novel.coverUrl?.takeIf(::isRemote),
            kind = novel.kind.value.toInt(),
            dateAdded = novel.dateAdded,
            favorite = novel.favorite,
            viewerFlags = novel.viewerFlags.toInt(),
            externalIds = novelRepository.getExternalIds(novel.id).toSortedMap()
                .map { (provider, value) -> BackupExternalId(provider, value) },
            annotations = annotationRepository.getForBackup(novel.id).map {
                BackupNovelAnnotation(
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
            pinnedAt = if (novel.favorite) item.pinnedAt else 0,
        ).apply {
            if (options.categories) categories = item.categoryIds.mapNotNull { orderById[it] }
            if (options.tracking) {
                tracks = trackRepository.getByNovelId(novel.id).sortedBy { it.trackerId }.map { it.toBackupTrack() }
            }
            if (options.chapters) {
                this.chapters = chapters
                    .filter { options.fullChapterLists || it.hasState || it.id in started }
                    .map { it.toBackupChapter() }
            }
            if (options.history) {
                this.history = history.mapNotNull { h ->
                    // A chapter dropped since it was read takes its history with it
                    val url = urlsById[h.chapterId] ?: return@mapNotNull null
                    BackupAnimeHistory(url, h.lastRead, h.readDurationMs)
                }
            }
        }
    }

    private fun NovelChapter.toBackupChapter() = BackupNovelChapter(
        url = url,
        name = name,
        number = number.toFloat(),
        volume = volumeName(volume),
        read = read,
        bookmark = bookmark,
        locator = locator,
        progress = progress,
        dateFetch = dateFetch,
        dateUpload = dateUpload,
        lastRead = lastRead,
    )

    private fun NovelTrack.toBackupTrack() = BackupAnimeTracking(
        syncId = trackerId.toInt(),
        libraryId = libraryId ?: 0,
        trackingUrl = remoteUrl,
        title = title,
        lastEpisodeSeen = lastChapterRead.toFloat(),
        totalEpisodes = totalChapters.toInt(),
        score = score.toFloat(),
        status = status.toInt(),
        startedWatchingDate = startDate,
        finishedWatchingDate = finishDate,
        private = private,
        mediaId = remoteId,
    )

    companion object {
        /** A volume number as its name: `2`, `2.5`, empty when unknown. */
        fun volumeName(volume: Double): String = when {
            volume < 0 -> ""
            volume % 1.0 == 0.0 -> volume.toLong().toString()
            else -> volume.toString()
        }

        /** A cover that is a web address; a local file path never travels. */
        fun isRemote(url: String): Boolean {
            val u = url.trim()
            return u.isNotEmpty() && !u.startsWith('/') && !u.startsWith("file:") && !u.startsWith('~') &&
                !(u.length > 1 && u[1] == ':' && u[0].isLetter())
        }
    }
}
