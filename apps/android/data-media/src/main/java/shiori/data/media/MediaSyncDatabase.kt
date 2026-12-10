package shiori.data.media

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import yorin.sync.MediaApplyResult
import yorin.sync.MediaSyncApplyReport
import yorin.sync.MediaSyncEntry
import yorin.sync.MediaSyncEpisode
import yorin.sync.MediaSyncEpisodeInfo
import yorin.sync.MediaSyncKey
import yorin.sync.MediaSyncSnapshot
import yorin.sync.MediaSyncTrack
import yorin.sync.MediaSyncTrackLink
import yorin.sync.Millis
import yorin.sync.PositionEntry
import yorin.sync.PositionRow
import yorin.sync.Stamped
import yorin.sync.Stamps
import yorin.sync.SyncCategory
import yorin.sync.SyncLibraryState
import yorin.sync.SyncMerge
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSql
import yorin.sync.applyCategoryAliases
import yorin.sync.categoryTombstones
import yorin.sync.positionDevice
import yorin.sync.readPositions
import yorin.sync.recordPosition
import yorin.sync.setSuppressed
import yorin.sync.stamp
import yorin.sync.utf8Order

private const val CHANGES = "media_sync_changes"
private const val POSITIONS = "media_sync_position_devices"
private const val FLAGS = "media_sync_flags"

/**
 * The media half of folder sync against the media database: this device's snapshot and writing a merge result back
 * (iOS `MediaSyncLocalState` and `MediaSyncApply`; port of apps/desktop/crates/yorin-sync/src/media_db.rs).
 */
@Inject
@SingleIn(AppScope::class)
class MediaSyncDatabase(driver: MediaSqlDriver) {

    private val sql = SyncSql(driver.driver)

    /** This device's media state as it would be published. [device] labels the positions set here. */
    suspend fun snapshot(device: SyncPositionDevice?): MediaSyncSnapshot =
        sql.inTransaction { LocalState.read(this, device).snapshot }

    /** `apply_media`: merges [remotes] into the database in one transaction, with change tracking suppressed. */
    suspend fun apply(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?): MediaApplyResult {
        val result = applyInTransaction(remotes, device)
        // Raw SQL does not wake the generated queries, so the screens showing these tables are told here.
        if (result.report.total > 0) sql.notifyTables(*WRITTEN_TABLES)
        return result
    }

    private suspend fun applyInTransaction(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?) =
        sql.inTransaction {
            val local = LocalState.read(this, device)
            val merged = SyncMerge.mergeMedia(listOf(local.snapshot) + remotes)
            setSuppressed(FLAGS, true)
            val applier = Applier(this, local)
            applier.apply(merged.snapshot, merged.categoryAliases)
            setSuppressed(FLAGS, false)
            MediaApplyResult(applier.report(), LocalState.read(this, device).snapshot)
        }

    /** Changes whenever something is tracked as changed here, so a change signal can be told from a sync's own write. */
    suspend fun changeMarker(): String = sql.queryOne(
        "SELECT COALESCE(MAX(updated_at), 0), COUNT(*) FROM media_sync_changes",
    ) { "${it.long(0)}:${it.long(1)}" }.orEmpty()

    /** The entry's latest watch position across devices, from the change times; null when it never changed. */
    suspend fun positionRow(mediaId: Long): PositionRow? = sql.queryOne(
        """
        SELECT e.id, e.name, e.episode_number, e.position_ms, e.seen, s.updated_at,
            d.device_id, d.device_name, d.updated_at
        FROM media_episode e
        JOIN media m ON m.id = e.media_id
        JOIN media_sync_changes s ON s.entity = 'episode' AND s.field = 'position'
            AND s.key = m.source_id || char(10) || m.url || char(10) || e.url
        LEFT JOIN media_sync_position_devices d ON d.key = s.key
        WHERE e.media_id = ?
        ORDER BY s.updated_at DESC
        LIMIT 1
        """.trimIndent(),
        mediaId,
    ) {
        PositionRow(
            id = it.long(0),
            name = it.string(1),
            number = it.double(2),
            position = it.long(3),
            finished = it.bool(4),
            stampMs = it.long(5),
            deviceId = it.stringOrNull(6),
            deviceName = it.stringOrNull(7),
            deviceAt = it.longOrNull(8),
        )
    }
}

private class LocalState(
    val snapshot: MediaSyncSnapshot,
    val mediaIds: Map<MediaSyncKey, Long>,
    val categoryIds: Map<String, Long>,
    val stamps: Stamps,
) {
    companion object {
        suspend fun read(sql: SyncSql, device: SyncPositionDevice?): LocalState {
            val stamps = Stamps.read(sql, CHANGES)
            val positions = readPositions(sql, POSITIONS)
            val categoryIds = HashMap<String, Long>()
            val categories = readCategories(sql, stamps, categoryIds)
            val mediaIds = HashMap<MediaSyncKey, Long>()
            val media = readMedia(sql, stamps, positions, device, mediaIds)
            return LocalState(MediaSyncSnapshot(categories, media), mediaIds, categoryIds, stamps)
        }

        private suspend fun readCategories(
            sql: SyncSql,
            stamps: Stamps,
            categoryIds: MutableMap<String, Long>,
        ): List<SyncCategory> {
            val categories = ArrayList<SyncCategory>()
            sql.query("SELECT id, name, `order`, flags, sync_uuid FROM media_category WHERE sync_uuid IS NOT NULL") {
                val id = it.string(4)
                categories.add(
                    SyncCategory(
                        id = id,
                        name = Stamped(it.string(1), stamps.get("category", id, "name")),
                        order = Stamped(it.long(2), stamps.get("category", id, "order")),
                        flags = Stamped(it.long(3), stamps.get("category", id, "flags")),
                        deleted = Stamped(false, stamps.get("category", id, "deleted")),
                    ),
                )
                categoryIds[id] = it.long(0)
            }
            categories.addAll(categoryTombstones(stamps, categoryIds.keys))
            return categories.sortedWith { a, b -> utf8Order.compare(a.id, b.id) }
        }

        private class TrackRow(
            val trackerId: Long,
            val link: MediaSyncTrackLink,
            val status: Long,
            val score: Double,
            val progress: Double,
            val dates: List<Long>,
        )

        private suspend fun readMedia(
            sql: SyncSql,
            stamps: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
            mediaIds: MutableMap<MediaSyncKey, Long>,
        ): List<MediaSyncEntry> {
            val memberships = HashMap<Long, MutableList<String>>()
            sql.query(
                "SELECT mc.media_id, c.sync_uuid FROM media_categories mc " +
                    "JOIN media_category c ON c.id = mc.category_id WHERE c.sync_uuid IS NOT NULL",
            ) { memberships.getOrPut(it.long(0)) { ArrayList() }.add(it.string(1)) }
            val externalIds = HashMap<Long, MutableMap<String, String>>()
            sql.query("SELECT media_id, provider, external_id FROM media_external_id") {
                externalIds.getOrPut(it.long(0)) { java.util.TreeMap(utf8Order) }[it.string(1)] = it.string(2)
            }
            val tracks = HashMap<Long, MutableList<TrackRow>>()
            sql.query(
                "SELECT media_id, tracker_id, remote_id, library_id, title, remote_url, total_episodes, private, " +
                    "status, score, last_episode_seen, start_date, finish_date FROM media_track",
            ) {
                tracks.getOrPut(it.long(0)) { ArrayList() }.add(
                    TrackRow(
                        it.long(1),
                        MediaSyncTrackLink(
                            it.long(2),
                            it.longOrNull(3),
                            it.string(4),
                            it.string(5),
                            it.long(6),
                            it.bool(7),
                        ),
                        it.long(8),
                        it.double(9),
                        it.double(10),
                        listOf(it.long(11), it.long(12)),
                    ),
                )
            }
            val episodes = readEpisodes(sql, stamps, positions, device)
            val tombstones = stamps.trackTombstones()

            val media = ArrayList<MediaSyncEntry>()
            sql.query(
                """
                SELECT m.id, m.source_id, m.url, m.kind, m.title, m.thumbnail_url, m.background_url, m.year,
                    m.favorite, m.date_added, m.episode_flags, m.viewer_flags
                FROM media m
                WHERE m.favorite = 1
                    OR EXISTS (SELECT 1 FROM media_episode e JOIN media_history h ON h.episode_id = e.id
                        WHERE e.media_id = m.id)
                    OR (m.source_id || char(10) || m.url) IN (SELECT key FROM media_sync_changes WHERE entity = 'media')
                """.trimIndent(),
            ) {
                val id = it.long(0)
                val key = MediaSyncKey(it.long(1), it.string(2))
                val stored = key.stored()
                mediaIds[key] = id
                media.add(
                    MediaSyncEntry(
                        key = key,
                        kind = it.long(3),
                        title = it.string(4),
                        thumbnailUrl = it.stringOrNull(5),
                        backgroundUrl = it.stringOrNull(6),
                        year = it.longOrNull(7),
                        externalIds = externalIds[id].orEmpty(),
                        library = Stamped(
                            SyncLibraryState(it.bool(8), it.long(9)),
                            stamps.get("media", stored, "favorite"),
                        ),
                        episodeFlags = Stamped(it.long(10), stamps.get("media", stored, "episodeFlags")),
                        viewerFlags = Stamped(it.long(11), stamps.get("media", stored, "viewerFlags")),
                        categories = Stamped(
                            memberships[id].orEmpty().sortedWith(utf8Order),
                            stamps.get("media", stored, "categories"),
                        ),
                        tracks = tracksOf(tracks[id].orEmpty(), tombstones[stored], stored, stamps),
                        episodes = episodes[id].orEmpty(),
                    ),
                )
            }
            return media.sortedBy { it.key }
        }

        private fun tracksOf(
            rows: List<TrackRow>,
            removed: Map<Long, Millis>?,
            key: String,
            s: Stamps,
        ): List<MediaSyncTrack> {
            val tracks = rows.map { r ->
                val stored = "$key\n${r.trackerId}"
                MediaSyncTrack(
                    trackerId = r.trackerId,
                    link = Stamped(r.link, s.get("track", stored, "link")),
                    status = Stamped(r.status, s.get("track", stored, "status")),
                    score = Stamped(r.score, s.get("track", stored, "score")),
                    progress = Stamped(r.progress, s.get("track", stored, "progress")),
                    dates = Stamped(r.dates, s.get("track", stored, "dates")),
                    deleted = Stamped(false, s.get("track", stored, "deleted")),
                )
            }.toMutableList()
            for ((trackerId, deleted) in removed.orEmpty()) {
                if (tracks.any { it.trackerId == trackerId }) continue
                tracks.add(
                    MediaSyncTrack(
                        trackerId,
                        Stamped.unset(MediaSyncTrackLink(0, null, "", "", 0, false)),
                        Stamped.unset(0L),
                        Stamped.unset(0.0),
                        Stamped.unset(0.0),
                        Stamped.unset(listOf(0L, 0L)),
                        Stamped(true, deleted),
                    ),
                )
            }
            return tracks.sortedBy { it.trackerId }
        }

        /** Episodes with state worth syncing: seen, bookmarked, started, in history, or changed. */
        private suspend fun readEpisodes(
            sql: SyncSql,
            s: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
        ): Map<Long, List<MediaSyncEpisode>> {
            val result = HashMap<Long, MutableList<MediaSyncEpisode>>()
            sql.query(
                """
                SELECT e.media_id, e.url, e.name, e.episode_number, e.season_number, e.source_order, e.date_upload,
                    e.seen, e.bookmark, e.position_ms, e.duration_ms, m.source_id, m.url, h.last_seen,
                    h.watch_duration_ms
                FROM media_episode e
                JOIN media m ON m.id = e.media_id
                LEFT JOIN media_history h ON h.episode_id = e.id
                WHERE e.seen = 1 OR e.bookmark = 1 OR e.position_ms > 0 OR h.id IS NOT NULL
                    OR EXISTS (SELECT 1 FROM media_sync_changes s WHERE s.entity = 'episode'
                        AND s.key = m.source_id || char(10) || m.url || char(10) || e.url)
                """.trimIndent(),
            ) {
                val url = it.string(1)
                val key = "${it.long(11)}\n${it.string(12)}\n$url"
                val position = Stamped(it.long(9), s.get("episode", key, "position"))
                result.getOrPut(it.long(0)) { ArrayList() }.add(
                    MediaSyncEpisode(
                        url = url,
                        info = MediaSyncEpisodeInfo(it.string(2), it.double(3), it.double(4), it.long(5), it.long(6)),
                        seen = Stamped(it.bool(7), s.get("episode", key, "seen")),
                        bookmark = Stamped(it.bool(8), s.get("episode", key, "bookmark")),
                        position = position,
                        positionDevice = positionDevice(positions[key], position.updatedAt, device),
                        durationMs = it.long(10),
                        lastSeen = it.longOrNull(13) ?: 0,
                        watchMs = it.longOrNull(14) ?: 0,
                        historyCleared = s.get("episode", key, "historyCleared"),
                    ),
                )
            }
            return result.mapValues { (_, v) -> v.sortedWith { a, b -> utf8Order.compare(a.url, b.url) } }
        }
    }
}

private val WRITTEN_TABLES = arrayOf(
    "media",
    "media_episode",
    "media_history",
    "media_category",
    "media_categories",
    "media_track",
    "media_external_id",
)

/** Writes a merge result into the database where it differs, with the merged times as change times. */
private class Applier(private val db: SyncSql, private val local: LocalState) {
    private var mediaAdded = 0
    private var mediaChanged = 0
    private var episodesChanged = 0
    private var categoriesChanged = 0
    private var tracksChanged = 0
    private val categoryIds = HashMap(local.categoryIds)

    fun report() = MediaSyncApplyReport(mediaAdded, mediaChanged, episodesChanged, categoriesChanged, tracksChanged)

    suspend fun apply(merged: MediaSyncSnapshot, aliases: Map<String, String>) {
        categoriesChanged += db.applyCategoryAliases(
            "media_category",
            CHANGES,
            aliases,
            categoryIds,
            "media_categories",
            "media_id",
        )
        for (category in merged.categories) applyCategory(category)
        val localMedia = local.snapshot.media.associateBy { it.key }
        for (entry in merged.media) applyEntry(entry, localMedia[entry.key])
    }

    private suspend fun stamp(time: Millis, entity: String, key: String, field: String) =
        db.stamp(CHANGES, local.stamps, time, entity, key, field)

    private suspend fun applyCategory(category: SyncCategory) {
        val id = category.id
        if (category.deleted.value) {
            categoryIds.remove(id)?.let {
                db.execute("DELETE FROM media_category WHERE id = ?", it)
                categoriesChanged++
            }
            stamp(category.deleted.updatedAt, "category", id, "deleted")
            return
        }
        val rowId = categoryIds[id]
        if (rowId != null) {
            val differs = db.queryOne("SELECT name, `order`, flags FROM media_category WHERE id = ?", rowId) {
                it.string(0) != category.name.value || it.long(1) != category.order.value ||
                    it.long(2) != category.flags.value
            } ?: true
            if (differs) {
                db.execute(
                    "UPDATE media_category SET name = ?, `order` = ?, flags = ? WHERE id = ?",
                    category.name.value,
                    category.order.value,
                    category.flags.value,
                    rowId,
                )
                categoriesChanged++
            }
        } else {
            db.execute(
                "INSERT INTO media_category(name, `order`, flags, sync_uuid) VALUES (?, ?, ?, ?)",
                category.name.value,
                category.order.value,
                category.flags.value,
                id,
            )
            categoryIds[id] = db.lastInsertRowId()
            categoriesChanged++
        }
        stamp(category.name.updatedAt, "category", id, "name")
        stamp(category.order.updatedAt, "category", id, "order")
        stamp(category.flags.updatedAt, "category", id, "flags")
        stamp(category.deleted.updatedAt, "category", id, "deleted")
    }

    private suspend fun applyEntry(entry: MediaSyncEntry, current: MediaSyncEntry?) {
        val key = entry.key.stored()
        val (mediaId, everything) = localId(entry) ?: return
        if (!everything) {
            applyEpisodes(entry.episodes, mediaId, key)
            return
        }
        var changed = false
        val library = entry.library.value
        if (current == null || current.library.value != library ||
            current.episodeFlags.value != entry.episodeFlags.value ||
            current.viewerFlags.value != entry.viewerFlags.value
        ) {
            db.execute(
                "UPDATE media SET favorite = ?, date_added = ?, episode_flags = ?, viewer_flags = ? WHERE id = ?",
                library.favorite,
                library.dateAdded,
                entry.episodeFlags.value,
                entry.viewerFlags.value,
                mediaId,
            )
            changed = current != null
        }
        stamp(entry.library.updatedAt, "media", key, "favorite")
        stamp(entry.episodeFlags.updatedAt, "media", key, "episodeFlags")
        stamp(entry.viewerFlags.updatedAt, "media", key, "viewerFlags")
        if (applyMembership(entry.categories.value, mediaId) && current != null) changed = true
        stamp(entry.categories.updatedAt, "media", key, "categories")
        // Ids this device doesn't know yet are added; the ones it has are kept
        for ((provider, value) in entry.externalIds.filterValues { it.isNotEmpty() }) {
            db.execute(
                "INSERT OR IGNORE INTO media_external_id(media_id, provider, external_id) VALUES (?, ?, ?)",
                mediaId,
                provider,
                value,
            )
        }
        if (changed) mediaChanged++
        for (track in entry.tracks) {
            applyTrack(track, mediaId, key, current?.tracks?.firstOrNull { it.trackerId == track.trackerId })
        }
        applyEpisodes(entry.episodes, mediaId, key)
    }

    /** The entry's row here and whether to take everything about it or only watch state. */
    private suspend fun localId(entry: MediaSyncEntry): Pair<Long, Boolean>? {
        local.mediaIds[entry.key]?.let { return it to true }
        val existing = db.queryOne(
            "SELECT id FROM media WHERE source_id = ? AND url = ?",
            entry.key.source,
            entry.key.url,
        ) { it.long(0) }
        if (existing != null) return existing to entry.library.value.favorite
        if (!entry.library.value.favorite) return null
        db.execute(
            """
            INSERT INTO media(
                kind, source_id, url, title, thumbnail_url, background_url, year, favorite, date_added,
                episode_flags, viewer_flags
            ) VALUES (?, ?, ?, ?, ?, ?, ?, 1, ?, ?, ?)
            """.trimIndent(),
            if (entry.kind in 0..3) entry.kind else 0L,
            entry.key.source,
            entry.key.url,
            entry.title.ifEmpty { entry.key.url },
            entry.thumbnailUrl,
            entry.backgroundUrl,
            entry.year,
            entry.library.value.dateAdded,
            entry.episodeFlags.value,
            entry.viewerFlags.value,
        )
        mediaAdded++
        return db.lastInsertRowId() to true
    }

    private suspend fun applyMembership(ids: List<String>, mediaId: Long): Boolean {
        val wanted = ids.mapNotNull { categoryIds[it] }.toSet()
        val current = db.query("SELECT category_id FROM media_categories WHERE media_id = ?", mediaId) {
            it.long(0)
        }.toSet()
        if (wanted == current) return false
        db.execute("DELETE FROM media_categories WHERE media_id = ?", mediaId)
        for (category in wanted.sorted()) {
            db.execute("INSERT INTO media_categories(media_id, category_id) VALUES (?, ?)", mediaId, category)
        }
        return true
    }

    private suspend fun applyTrack(track: MediaSyncTrack, mediaId: Long, key: String, entry: MediaSyncTrack?) {
        val trackKey = "$key\n${track.trackerId}"
        if (track.deleted.value) {
            if (db.execute("DELETE FROM media_track WHERE media_id = ? AND tracker_id = ?", mediaId, track.trackerId) >
                0
            ) {
                tracksChanged++
            }
        } else if (entry == null || entry.deleted.value || entry.link.value != track.link.value ||
            entry.status.value != track.status.value || entry.score.value != track.score.value ||
            entry.progress.value != track.progress.value || entry.dates.value != track.dates.value
        ) {
            val link = track.link.value
            val dates = track.dates.value
            db.execute(
                """
                INSERT INTO media_track(
                    media_id, tracker_id, remote_id, library_id, title, last_episode_seen, total_episodes, status,
                    score, remote_url, start_date, finish_date, private
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                ON CONFLICT(media_id, tracker_id) DO UPDATE SET
                    remote_id = excluded.remote_id, library_id = excluded.library_id, title = excluded.title,
                    last_episode_seen = excluded.last_episode_seen, total_episodes = excluded.total_episodes,
                    status = excluded.status, score = excluded.score, remote_url = excluded.remote_url,
                    start_date = excluded.start_date, finish_date = excluded.finish_date, private = excluded.private
                """.trimIndent(),
                mediaId,
                track.trackerId,
                link.remoteId,
                link.libraryId,
                link.title,
                track.progress.value,
                link.totalEpisodes,
                track.status.value,
                track.score.value,
                link.url,
                dates.getOrElse(0) { 0L },
                dates.getOrElse(1) { 0L },
                link.isPrivate,
            )
            tracksChanged++
        }
        stamp(track.link.updatedAt, "track", trackKey, "link")
        stamp(track.status.updatedAt, "track", trackKey, "status")
        stamp(track.score.updatedAt, "track", trackKey, "score")
        stamp(track.progress.updatedAt, "track", trackKey, "progress")
        stamp(track.dates.updatedAt, "track", trackKey, "dates")
        stamp(track.deleted.updatedAt, "track", trackKey, "deleted")
    }

    private class EpisodeRow(
        val id: Long,
        val seen: Boolean,
        val bookmark: Boolean,
        val position: Long,
        val duration: Long,
        val lastSeen: Long?,
        val watchMs: Long,
    )

    /** An episode not here yet is created from its synced details (`date_fetch` 0: never new in Updates). */
    private suspend fun applyEpisodes(episodes: List<MediaSyncEpisode>, mediaId: Long, key: String) {
        if (episodes.isEmpty()) return
        val existing = db.query("SELECT url FROM media_episode WHERE media_id = ?", mediaId) { it.string(0) }.toSet()
        for (episode in episodes.filter { it.url !in existing }) {
            val info = episode.info ?: continue
            db.execute(
                "INSERT INTO media_episode(media_id, url, name, episode_number, season_number, source_order, " +
                    "date_upload) VALUES (?, ?, ?, ?, ?, ?, ?)",
                mediaId,
                episode.url,
                info.name,
                info.number,
                info.season,
                info.sourceOrder,
                info.dateUpload,
            )
        }
        val byUrl = HashMap<String, EpisodeRow>()
        db.query(
            """
            SELECT e.id, e.url, e.seen, e.bookmark, e.position_ms, e.duration_ms, h.last_seen, h.watch_duration_ms
            FROM media_episode e LEFT JOIN media_history h ON h.episode_id = e.id WHERE e.media_id = ?
            """.trimIndent(),
            mediaId,
        ) {
            byUrl.putIfAbsent(
                it.string(1),
                EpisodeRow(
                    it.long(0),
                    it.bool(2),
                    it.bool(3),
                    it.long(4),
                    it.long(5),
                    it.longOrNull(6),
                    it.longOrNull(7) ?: 0,
                ),
            )
        }
        for (episode in episodes) {
            val row = byUrl[episode.url] ?: continue
            var changed = false
            val duration = maxOf(row.duration, episode.durationMs)
            val stateDiffers = row.seen != episode.seen.value || row.bookmark != episode.bookmark.value ||
                row.position != episode.position.value
            if (stateDiffers || row.duration != duration) {
                db.execute(
                    "UPDATE media_episode SET seen = ?, bookmark = ?, position_ms = ?, duration_ms = ? WHERE id = ?",
                    episode.seen.value,
                    episode.bookmark.value,
                    episode.position.value,
                    duration,
                    row.id,
                )
                changed = stateDiffers
            }
            if (applyHistory(episode, row)) changed = true
            if (changed) episodesChanged++
            val episodeKey = "$key\n${episode.url}"
            if (episode.position.updatedAt > local.stamps.get("episode", episodeKey, "position")) {
                db.recordPosition(POSITIONS, episode.positionDevice, episodeKey, episode.position.updatedAt)
            }
            stamp(episode.seen.updatedAt, "episode", episodeKey, "seen")
            stamp(episode.bookmark.updatedAt, "episode", episodeKey, "bookmark")
            stamp(episode.position.updatedAt, "episode", episodeKey, "position")
            stamp(episode.historyCleared, "episode", episodeKey, "historyCleared")
        }
    }

    private suspend fun applyHistory(episode: MediaSyncEpisode, row: EpisodeRow): Boolean {
        if (!episode.hasHistory) {
            if (row.lastSeen == null) return false
            db.execute("DELETE FROM media_history WHERE episode_id = ?", row.id)
            return true
        }
        if (row.lastSeen == episode.lastSeen && row.watchMs == episode.watchMs) return false
        db.execute(
            """
            INSERT INTO media_history(episode_id, last_seen, watch_duration_ms) VALUES (?, ?, ?)
            ON CONFLICT(episode_id) DO UPDATE SET last_seen = excluded.last_seen,
                watch_duration_ms = excluded.watch_duration_ms
            """.trimIndent(),
            row.id,
            episode.lastSeen,
            episode.watchMs,
        )
        return true
    }
}
