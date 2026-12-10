package yorin.sync

import java.util.TreeMap
import java.util.TreeSet

/*
 * The merge of several devices' snapshots (iOS SyncMerge.swift, MediaSyncMerge.swift; port of
 * apps/desktop/crates/yorin-sync/src/merge.rs): per field the latest change wins, ties broken the same way
 * everywhere, so the result does not depend on the order the snapshots come in and merging a result again
 * changes nothing.
 */

/** A manga merge (`SyncMergeResult`). */
data class SyncMergeResult(
    val snapshot: SyncSnapshot,
    /** Categories made separately on two devices under the same name are one: each maps to the smallest id. */
    val categoryAliases: Map<String, String>,
)

/** A media merge (`MediaSyncMergeResult`). */
data class MediaSyncMergeResult(
    val snapshot: MediaSyncSnapshot,
    val categoryAliases: Map<String, String>,
)

/** A novels merge (`NovelSyncMergeResult`). */
data class NovelSyncMergeResult(
    val snapshot: NovelSyncSnapshot,
    val categoryAliases: Map<String, String>,
)

object SyncMerge {
    fun merge(snapshots: List<SyncSnapshot>): SyncMergeResult {
        val (categories, aliases) = mergeCategories(snapshots.flatMap { it.categories })
        val manga = TreeMap<SyncMangaKey, SyncManga>()
        for (entry in snapshots.flatMap { it.manga }) {
            val existing = manga[entry.key]
            manga[entry.key] = if (existing != null) mergeManga(existing, entry) else normalized(entry)
        }
        val merged = manga.values.map { it.copy(categories = realias(it.categories, aliases)) }
        return SyncMergeResult(SyncSnapshot(categories, merged), aliases)
    }

    fun mergeMedia(snapshots: List<MediaSyncSnapshot>): MediaSyncMergeResult {
        val (categories, aliases) = mergeCategories(snapshots.flatMap { it.categories })
        val media = TreeMap<MediaSyncKey, MediaSyncEntry>()
        for (entry in snapshots.flatMap { it.media }) {
            val existing = media[entry.key]
            media[entry.key] = if (existing != null) mergeMediaEntry(existing, entry) else normalizedMedia(entry)
        }
        val merged = media.values.map { it.copy(categories = realias(it.categories, aliases)) }
        return MediaSyncMergeResult(MediaSyncSnapshot(categories, merged), aliases)
    }

    /**
     * `merge_novels` (docs/media-sync.md, "Novels"): the media rules, with the locator last-writer-wins (and the
     * device that set it), read beating unread on a tie, categories by `sync_uuid`, trackers per field.
     */
    fun mergeNovels(snapshots: List<NovelSyncSnapshot>): NovelSyncMergeResult {
        val (categories, aliases) = mergeCategories(snapshots.flatMap { it.categories })
        val novels = TreeMap<NovelSyncKey, NovelSyncEntry>()
        for (entry in snapshots.flatMap { it.novels }) {
            val existing = novels[entry.key]
            novels[entry.key] = if (existing != null) mergeNovelEntry(existing, entry) else normalizedNovel(entry)
        }
        val merged = novels.values.map { it.copy(categories = realias(it.categories, aliases)) }
        return NovelSyncMergeResult(NovelSyncSnapshot(categories, merged), aliases)
    }

    private fun realias(stamped: Stamped<List<String>>, aliases: Map<String, String>): Stamped<List<String>> {
        val set = TreeSet(utf8Order)
        stamped.value.mapTo(set) { aliases[it] ?: it }
        return stamped.copy(value = set.toList())
    }

    /** Swift's `trimmingCharacters(in: .whitespaces)`: Unicode `Zs` and tab, not line breaks. */
    private fun trimWhitespaces(s: String): String =
        s.trim { it == '\t' || Character.getType(it) == Character.SPACE_SEPARATOR.toInt() }

    /**
     * `SyncMerge.mergeCategories`: by id per field, then live categories with the same trimmed, lowercased name
     * become the one with the smallest id.
     */
    internal fun mergeCategories(all: List<SyncCategory>): Pair<List<SyncCategory>, Map<String, String>> {
        val byId = TreeMap<String, SyncCategory>(utf8Order)
        for (category in all) {
            val existing = byId[category.id]
            byId[category.id] = if (existing == null) {
                category
            } else {
                SyncCategory(
                    id = category.id,
                    name = existing.name.merged(category.name),
                    order = existing.order.merged(category.order),
                    flags = existing.flags.merged(category.flags),
                    sort = existing.sort.merged(category.sort),
                    deleted = existing.deleted.merged(category.deleted),
                )
            }
        }
        val byName = HashMap<String, MutableList<String>>()
        for (category in byId.values.filter { !it.deleted.value }) {
            byName.getOrPut(trimWhitespaces(category.name.value).lowercase()) { mutableListOf() }.add(category.id)
        }
        val aliases = TreeMap<String, String>(utf8Order)
        for (ids in byName.values.filter { it.size > 1 }) {
            ids.sortWith(utf8Order)
            for (id in ids.drop(1)) {
                aliases[id] = ids[0]
                byId.remove(id)
            }
        }
        return byId.values.toList() to aliases
    }

    // Manga

    private fun mergeManga(lhs: SyncManga, rhs: SyncManga): SyncManga {
        // Details for showing a manga not yet on this device: from whichever side last changed its library state
        // (the larger title on a tie, so the choice is the same everywhere).
        val rhsDetails = rhs.library.updatedAt > lhs.library.updatedAt ||
            (rhs.library.updatedAt == lhs.library.updatedAt && utf8Order.compare(rhs.title, lhs.title) > 0)
        return (if (rhsDetails) rhs else lhs).copy(
            library = lhs.library.merged(rhs.library),
            viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags),
            chapterFlags = lhs.chapterFlags.merged(rhs.chapterFlags),
            excludedScanlators = lhs.excludedScanlators.merged(rhs.excludedScanlators),
            categories = lhs.categories.merged(rhs.categories),
            customInfo = lhs.customInfo.merged(rhs.customInfo),
            tracks = mergeTracks(lhs.tracks + rhs.tracks),
            chapters = mergeChapters(lhs.chapters + rhs.chapters),
        )
    }

    /** A single snapshot's entry in the shape a merge produces (sorted, deduplicated). */
    private fun normalized(entry: SyncManga): SyncManga =
        entry.copy(tracks = mergeTracks(entry.tracks), chapters = mergeChapters(entry.chapters))

    private fun mergeTracks(all: List<SyncTrack>): List<SyncTrack> {
        val bySync = TreeMap<Long, SyncTrack>()
        for (track in all) {
            val existing = bySync[track.syncId]
            bySync[track.syncId] = if (existing == null) {
                track
            } else {
                SyncTrack(
                    syncId = track.syncId,
                    link = existing.link.merged(track.link),
                    status = existing.status.merged(track.status),
                    score = existing.score.merged(track.score),
                    progress = existing.progress.merged(track.progress),
                    deleted = existing.deleted.merged(track.deleted),
                )
            }
        }
        return bySync.values.toList()
    }

    fun mergeChapters(all: List<SyncChapter>): List<SyncChapter> {
        val byUrl = TreeMap<String, SyncChapter>(utf8Order)
        for (chapter in all) {
            val existing = byUrl[chapter.url]
            if (existing == null) {
                byUrl[chapter.url] = chapter
                continue
            }
            var info = existing.info ?: chapter.info
            // The latest fetch any device recorded as an update.
            val fetched = listOfNotNull(existing.info?.dateFetch, chapter.info?.dateFetch).maxOrNull()
            if (info != null) info = info.copy(dateFetch = fetched)
            val lastPage = existing.lastPageRead.merged(chapter.lastPageRead)
            byUrl[chapter.url] = existing.copy(
                info = info,
                read = existing.read.merged(chapter.read),
                bookmark = existing.bookmark.merged(chapter.bookmark),
                lastPageDevice = positionDevice(
                    existing.lastPageRead,
                    existing.lastPageDevice,
                    chapter.lastPageRead,
                    chapter.lastPageDevice,
                    lastPage,
                ),
                lastPageRead = lastPage,
                lastRead = maxOf(existing.lastRead, chapter.lastRead),
                // Total time read per device only grows; the largest is the best estimate.
                timeRead = maxOf(existing.timeRead, chapter.timeRead),
                historyCleared = maxOf(existing.historyCleared, chapter.historyCleared),
            )
        }
        return byUrl.values.toList()
    }

    /**
     * The device behind the merged position: the one whose position won. On a tie (the same position relayed by
     * another device) a known device beats an unknown one and the smaller id breaks a clash.
     */
    private fun <T> positionDevice(
        left: Stamped<T>,
        leftDevice: SyncPositionDevice?,
        right: Stamped<T>,
        rightDevice: SyncPositionDevice?,
        merged: Stamped<T>,
    ): SyncPositionDevice? {
        if (left.updatedAt != right.updatedAt) {
            return if (left.updatedAt > right.updatedAt) leftDevice else rightDevice
        }
        if (left.value != right.value) {
            return if (merged.value == left.value) leftDevice else rightDevice
        }
        return when {
            leftDevice != null && rightDevice != null ->
                if (utf8Order.compare(leftDevice.id, rightDevice.id) <= 0) leftDevice else rightDevice
            leftDevice != null -> leftDevice
            else -> rightDevice
        }
    }

    // Media

    private fun mergeMediaEntry(lhs: MediaSyncEntry, rhs: MediaSyncEntry): MediaSyncEntry {
        val rhsDetails = rhs.library.updatedAt > lhs.library.updatedAt ||
            (rhs.library.updatedAt == lhs.library.updatedAt && utf8Order.compare(rhs.title, lhs.title) > 0)
        val result = if (rhsDetails) rhs else lhs
        val other = if (rhsDetails) lhs else rhs
        // External ids: a union, the details side's value kept on a clash.
        val ids = TreeMap<String, String>(utf8Order)
        ids.putAll(other.externalIds)
        ids.putAll(result.externalIds)
        return result.copy(
            externalIds = ids,
            library = lhs.library.merged(rhs.library),
            episodeFlags = lhs.episodeFlags.merged(rhs.episodeFlags),
            viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags),
            categories = lhs.categories.merged(rhs.categories),
            tracks = mergeMediaTracks(lhs.tracks + rhs.tracks),
            episodes = mergeEpisodes(lhs.episodes + rhs.episodes),
        )
    }

    private fun normalizedMedia(entry: MediaSyncEntry): MediaSyncEntry =
        entry.copy(tracks = mergeMediaTracks(entry.tracks), episodes = mergeEpisodes(entry.episodes))

    private fun mergeMediaTracks(all: List<MediaSyncTrack>): List<MediaSyncTrack> {
        val byTracker = TreeMap<Long, MediaSyncTrack>()
        for (track in all) {
            val existing = byTracker[track.trackerId]
            byTracker[track.trackerId] = if (existing == null) {
                track
            } else {
                MediaSyncTrack(
                    trackerId = track.trackerId,
                    link = existing.link.merged(track.link),
                    status = existing.status.merged(track.status),
                    score = existing.score.merged(track.score),
                    progress = existing.progress.merged(track.progress),
                    dates = existing.dates.merged(track.dates),
                    deleted = existing.deleted.merged(track.deleted),
                )
            }
        }
        return byTracker.values.toList()
    }

    fun mergeEpisodes(all: List<MediaSyncEpisode>): List<MediaSyncEpisode> {
        val byUrl = TreeMap<String, MediaSyncEpisode>(utf8Order)
        for (episode in all) {
            val existing = byUrl[episode.url]
            if (existing == null) {
                byUrl[episode.url] = episode
                continue
            }
            val position = existing.position.merged(episode.position)
            byUrl[episode.url] = existing.copy(
                info = existing.info ?: episode.info,
                seen = existing.seen.merged(episode.seen),
                bookmark = existing.bookmark.merged(episode.bookmark),
                positionDevice = positionDevice(
                    existing.position,
                    existing.positionDevice,
                    episode.position,
                    episode.positionDevice,
                    position,
                ),
                position = position,
                durationMs = maxOf(existing.durationMs, episode.durationMs),
                lastSeen = maxOf(existing.lastSeen, episode.lastSeen),
                watchMs = maxOf(existing.watchMs, episode.watchMs),
                historyCleared = maxOf(existing.historyCleared, episode.historyCleared),
            )
        }
        return byUrl.values.toList()
    }
    // Novels

    private fun mergeNovelEntry(lhs: NovelSyncEntry, rhs: NovelSyncEntry): NovelSyncEntry {
        val rhsDetails = rhs.library.updatedAt > lhs.library.updatedAt ||
            (rhs.library.updatedAt == lhs.library.updatedAt && utf8Order.compare(rhs.title, lhs.title) > 0)
        val result = if (rhsDetails) rhs else lhs
        val other = if (rhsDetails) lhs else rhs
        // External ids: a union, the details side's value kept on a clash.
        val ids = TreeMap<String, String>(utf8Order)
        ids.putAll(other.externalIds)
        ids.putAll(result.externalIds)
        return result.copy(
            externalIds = ids,
            author = result.author ?: other.author,
            thumbnailUrl = result.thumbnailUrl ?: other.thumbnailUrl,
            library = lhs.library.merged(rhs.library),
            chapterFlags = lhs.chapterFlags.merged(rhs.chapterFlags),
            viewerFlags = lhs.viewerFlags.merged(rhs.viewerFlags),
            categories = lhs.categories.merged(rhs.categories),
            tracks = mergeMediaTracks(lhs.tracks + rhs.tracks),
            chapters = mergeNovelChapters(lhs.chapters + rhs.chapters),
        )
    }

    private fun normalizedNovel(entry: NovelSyncEntry): NovelSyncEntry =
        entry.copy(tracks = mergeMediaTracks(entry.tracks), chapters = mergeNovelChapters(entry.chapters))

    /**
     * Chapters by url: read and bookmark per field (read wins a tie), the locator with its device, the latest
     * history, the longest read time.
     */
    fun mergeNovelChapters(all: List<NovelSyncChapter>): List<NovelSyncChapter> {
        val byUrl = TreeMap<String, NovelSyncChapter>(utf8Order)
        for (chapter in all) {
            val existing = byUrl[chapter.url]
            if (existing == null) {
                byUrl[chapter.url] = chapter
                continue
            }
            val locator = existing.locator.merged(chapter.locator)
            byUrl[chapter.url] = existing.copy(
                info = existing.info ?: chapter.info,
                read = existing.read.merged(chapter.read),
                bookmark = existing.bookmark.merged(chapter.bookmark),
                locatorDevice = positionDevice(
                    existing.locator,
                    existing.locatorDevice,
                    chapter.locator,
                    chapter.locatorDevice,
                    locator,
                ),
                locator = locator,
                lastRead = maxOf(existing.lastRead, chapter.lastRead),
                readMs = maxOf(existing.readMs, chapter.readMs),
                historyCleared = maxOf(existing.historyCleared, chapter.historyCleared),
            )
        }
        return byUrl.values.toList()
    }
}
