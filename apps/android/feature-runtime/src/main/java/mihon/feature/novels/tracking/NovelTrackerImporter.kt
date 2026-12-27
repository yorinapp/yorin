package mihon.feature.novels.tracking

import dev.zacsweers.metro.Inject
import eu.kanade.tachiyomi.data.track.anime.AnimeListEntry
import eu.kanade.tachiyomi.data.track.novel.NovelTrackers
import mihon.feature.trackerimport.ImportItem
import mihon.feature.trackerimport.ImportOutcome
import mihon.feature.trackerimport.ImportStatus
import mihon.feature.trackerimport.TrackerImportRules
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import shiori.domain.novel.repository.NovelCategoryRepository
import shiori.domain.novel.repository.NovelRepository
import shiori.domain.novel.repository.NovelTrackRepository

/**
 * Import from trackers, for novel lists. An entry already in the library is only linked; any other is added as a
 * `novel/tracker` entry (url `anilist:<id>`, `mal:<id>` or `hardcover:<id>`; kind light, a book for Hardcover) in
 * the category named after its status, with its tracker links. The user matches it to a plugin later ("Find in
 * sources"). Nothing is removed.
 */
@Inject
class NovelTrackerImporter(
    private val novels: NovelRepository,
    private val tracks: NovelTrackRepository,
    private val categories: NovelCategoryRepository,
) {

    /** What one run looks up once. */
    class Run {
        internal var library: List<LibraryNovel>? = null
        internal var tracksByNovel: Map<Long, List<NovelTrack>>? = null
        internal var externalIds: Map<Long, Map<String, String>>? = null
        internal val categoryIds = mutableMapOf<String, Long>()
    }

    suspend fun import(item: ImportItem, run: Run, now: Long = System.currentTimeMillis()): ImportOutcome {
        val library = run.library ?: novels.getLibrary().also { run.library = it }
        val tracksByNovel = run.tracksByNovel
            ?: library.associate { it.id to tracks.getByNovelId(it.id) }.also { run.tracksByNovel = it }
        val ids = run.externalIds ?: library.associate { it.id to novels.getExternalIds(it.id) }
            .also { run.externalIds = it }

        val linked = library.firstOrNull { entry ->
            val boundTrack = tracksByNovel[entry.id].orEmpty()
                .any { track -> item.entries[track.trackerId]?.remoteId == track.remoteId }
            val fromTracker = entry.novel.sourceId == NovelIds.TRACKER_SOURCE_ID &&
                entry.novel.url in trackerUrls(item)
            boundTrack || matchesIds(item, ids[entry.id].orEmpty()) || fromTracker
        } ?: TrackerImportRules.bestMatch(item.titles, library.map { listOf(it.novel.title) })?.let { library[it] }
        if (linked != null) {
            bind(item, linked.id, tracksByNovel[linked.id].orEmpty().map { it.trackerId }.toSet())
            return ImportOutcome.LINKED
        }

        val url = trackerUrls(item).first()
        // A previous import that was not matched since: the same entry
        novels.getBySourceAndUrl(NovelIds.TRACKER_SOURCE_ID, url)?.let {
            bind(item, it.id, tracks.getByNovelId(it.id).map { track -> track.trackerId }.toSet())
            return ImportOutcome.LINKED
        }
        val main = item.entries[ImportItem.ANILIST] ?: item.entries.values.first()
        // A Hardcover shelf holds books; AniList and MyAnimeList lists hold light and web novels.
        val kind = if (url.startsWith("hardcover:")) NovelKind.BOOK else NovelKind.LIGHT
        val saved = novels.save(
            Novel.create(NovelIds.TRACKER_SOURCE_ID, url, item.title, kind).copy(
                coverUrl = main.cover,
                favorite = true,
                dateAdded = now,
            ),
        )
        novels.setFavorite(saved.id, true, listOf(categoryId(item.status, run)), now)
        novels.setExternalIds(saved.id, externalIds(item))
        bind(item, saved.id, emptySet())
        return ImportOutcome.ADDED
    }

    private suspend fun bind(item: ImportItem, novelId: Long, alreadyBound: Set<Long>) {
        item.entries.filterKeys { it !in alreadyBound }.forEach { (trackerId, entry) ->
            tracks.upsert(track(novelId, trackerId, entry))
        }
        val known = novels.getExternalIds(novelId)
        novels.setExternalIds(novelId, externalIds(item).filterKeys { it !in known })
    }

    private suspend fun categoryId(status: ImportStatus, run: Run): Long {
        val name = TrackerImportRules.mangaCategory(status)
        run.categoryIds[name]?.let { return it }
        val id = categories.getAll().firstOrNull { it.name.equals(name, ignoreCase = true) }?.id
            ?: categories.create(name)
        return id.also { run.categoryIds[name] = it }
    }

    private fun matchesIds(item: ImportItem, ids: Map<String, String>): Boolean =
        externalIds(item).any { (provider, id) -> ids[provider] == id }

    /** `anilist:<id>` first, then `mal:<id>`, then `hardcover:<id>`. */
    private fun trackerUrls(item: ImportItem): List<String> = listOfNotNull(
        item.entries[ImportItem.ANILIST]?.let { NovelIds.trackerUrl("anilist", it.remoteId) },
        (item.entries[ImportItem.MAL]?.remoteId ?: item.malId)?.let { NovelIds.trackerUrl("mal", it) },
        item.entries[NovelTrackers.HARDCOVER]?.let { NovelIds.trackerUrl("hardcover", it.remoteId) },
    )

    private fun externalIds(item: ImportItem): Map<String, String> = buildMap {
        item.entries[ImportItem.ANILIST]?.let { put("anilist", it.remoteId.toString()) }
        (item.entries[ImportItem.MAL]?.remoteId ?: item.malId)?.let { put("mal", it.toString()) }
        item.entries[NovelTrackers.HARDCOVER]?.let { put("hardcover", it.remoteId.toString()) }
    }

    private fun track(novelId: Long, trackerId: Long, entry: AnimeListEntry) = NovelTrack(
        id = -1,
        novelId = novelId,
        trackerId = trackerId,
        remoteId = entry.remoteId,
        libraryId = entry.libraryId,
        title = entry.title,
        lastChapterRead = entry.progress.toDouble(),
        totalChapters = entry.totalEpisodes.toLong(),
        status = entry.status.value,
        score = entry.score,
        remoteUrl = entry.remoteUrl,
        startDate = entry.startDate,
        finishDate = entry.finishDate,
        private = entry.private,
    )
}
