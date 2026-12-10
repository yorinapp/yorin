package shiori.data.novel

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import yorin.sync.MediaSyncTrack
import yorin.sync.MediaSyncTrackLink
import yorin.sync.Millis
import yorin.sync.NovelApplyResult
import yorin.sync.NovelLocator
import yorin.sync.NovelSyncApplyReport
import yorin.sync.NovelSyncChapter
import yorin.sync.NovelSyncChapterInfo
import yorin.sync.NovelSyncEntry
import yorin.sync.NovelSyncKey
import yorin.sync.NovelSyncSnapshot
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
import yorin.sync.stamp
import yorin.sync.utf8Order

private const val CHANGES = "novel_sync_changes"
private const val POSITIONS = "novel_sync_position_devices"

/**
 * The novels half of folder sync against the novel database: this device's snapshot and writing a merge result back
 * (docs/media-sync.md, "Novels"; port of apps/desktop/crates/yorin-sync/src/novel_db.rs).
 */
@Inject
@SingleIn(AppScope::class)
class NovelSyncDatabase(driver: NovelSqlDriver) {

    private val sql = SyncSql(driver.driver)

    /** This device's novel state as it would be published. [device] labels the positions set here. */
    suspend fun snapshot(device: SyncPositionDevice?): NovelSyncSnapshot =
        sql.inTransaction { LocalState.read(this, device).snapshot }

    /** `apply_novels`: merges [remotes] into the database in one transaction, with change tracking suppressed. */
    suspend fun apply(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?): NovelApplyResult {
        val result = applyInTransaction(remotes, device)
        // Raw SQL does not wake the generated queries, so the screens showing these tables are told here.
        if (result.report.total > 0) sql.notifyTables(*WRITTEN_TABLES)
        return result
    }

    private suspend fun applyInTransaction(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?) =
        sql.inTransaction {
            val local = LocalState.read(this, device)
            val merged = SyncMerge.mergeNovels(listOf(local.snapshot) + remotes)
            setSuppressed(true)
            val applier = Applier(this, local)
            applier.apply(merged.snapshot, merged.categoryAliases)
            setSuppressed(false)
            NovelApplyResult(applier.report(), LocalState.read(this, device).snapshot)
        }

    /** Changes whenever something is tracked as changed here, so a change signal can be told from a sync's own write. */
    suspend fun changeMarker(): String = sql.queryOne(
        "SELECT COALESCE(MAX(updated_at), 0), COUNT(*) FROM novel_sync_changes",
    ) { "${it.long(0)}:${it.long(1)}" }.orEmpty()

    /**
     * The novel's latest reading position across devices, from the change times; null when it never changed.
     * `position` is the progress through the chapter in thousandths.
     */
    suspend fun positionRow(novelId: Long): PositionRow? = sql.queryOne(
        """
        SELECT c._id, c.name, c.number, CAST(ROUND(c.progress * 1000) AS INTEGER), c.read, s.updated_at,
            d.device_id, d.device_name, d.updated_at
        FROM novel_chapter c
        JOIN novel n ON n._id = c.novel_id
        JOIN novel_sync_changes s ON s.entity = 'chapter' AND s.field = 'locator'
            AND s.key = n.source_id || char(10) || n.url || char(10) || c.url
        LEFT JOIN novel_sync_position_devices d ON d.key = s.key
        WHERE c.novel_id = ? AND c.locator IS NOT NULL
        ORDER BY s.updated_at DESC
        LIMIT 1
        """.trimIndent(),
        novelId,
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

    /**
     * `sync_flags` has no row until a caller needs it (it is shared with the triggers, which read `suppress`); the
     * time stays the wall clock (`clock` is for tests).
     */
    private suspend fun SyncSql.setSuppressed(on: Boolean) {
        execute(
            "INSERT INTO sync_flags(id, suppress) VALUES (1, ?) " +
                "ON CONFLICT(id) DO UPDATE SET suppress = excluded.suppress",
            on,
        )
    }
}

private val WRITTEN_TABLES = arrayOf(
    "novel",
    "novel_chapter",
    "novel_history",
    "novel_category",
    "novel_categories",
    "novel_track",
    "novel_external_id",
)

/** `novel_chapter.volume` (a number, -1 for none) as the volume name sync carries. */
internal fun volumeName(volume: Double): String = when {
    volume < 0 -> ""
    volume % 1.0 == 0.0 -> volume.toLong().toString()
    else -> volume.toString()
}

private val FIRST_NUMBER = Regex("[0-9]+(?:\\.[0-9]+)?")

/** The first number in a volume name ("2", "Volume 2", "Vol. 2.5"); -1 when there is none. */
internal fun volumeNumber(name: String): Double =
    FIRST_NUMBER.find(name)?.value?.toDoubleOrNull() ?: -1.0

/** A cover that is a web address; a local file path never syncs. */
internal fun remoteCover(url: String?): String? = url?.takeIf {
    val u = it.trim()
    u.isNotEmpty() && !u.startsWith("/") && !u.startsWith("file:") && !u.startsWith("~") &&
        !(u.length > 1 && u[1] == ':' && u[0].isLetter() && u[0].code < 128)
}

private class LocalState(
    val snapshot: NovelSyncSnapshot,
    val novelIds: Map<NovelSyncKey, Long>,
    val categoryIds: Map<String, Long>,
    val stamps: Stamps,
) {
    companion object {
        suspend fun read(sql: SyncSql, device: SyncPositionDevice?): LocalState {
            val stamps = Stamps.read(sql, CHANGES)
            val positions = readPositions(sql, POSITIONS)
            val categoryIds = HashMap<String, Long>()
            val categories = readCategories(sql, stamps, categoryIds)
            val novelIds = HashMap<NovelSyncKey, Long>()
            val novels = readNovels(sql, stamps, positions, device, novelIds)
            return LocalState(NovelSyncSnapshot(categories, novels), novelIds, categoryIds, stamps)
        }

        private suspend fun readCategories(
            sql: SyncSql,
            stamps: Stamps,
            categoryIds: MutableMap<String, Long>,
        ): List<SyncCategory> {
            val categories = ArrayList<SyncCategory>()
            sql.query("SELECT _id, name, sort, flags, sync_uuid FROM novel_category") {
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

        private suspend fun readNovels(
            sql: SyncSql,
            stamps: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
            novelIds: MutableMap<NovelSyncKey, Long>,
        ): List<NovelSyncEntry> {
            val memberships = HashMap<Long, MutableList<String>>()
            sql.query(
                "SELECT nc.novel_id, c.sync_uuid FROM novel_categories nc " +
                    "JOIN novel_category c ON c._id = nc.category_id",
            ) { memberships.getOrPut(it.long(0)) { ArrayList() }.add(it.string(1)) }
            val externalIds = HashMap<Long, MutableMap<String, String>>()
            sql.query("SELECT novel_id, provider, value FROM novel_external_id") {
                externalIds.getOrPut(it.long(0)) { java.util.TreeMap(utf8Order) }[it.string(1)] = it.string(2)
            }
            val tracks = HashMap<Long, MutableList<TrackRow>>()
            sql.query(
                "SELECT novel_id, tracker_id, remote_id, library_id, title, remote_url, total_chapters, private, " +
                    "status, score, last_chapter_read, start_date, finish_date FROM novel_track",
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
            val chapters = readChapters(sql, stamps, positions, device)
            val tombstones = stamps.trackTombstones()

            val novels = ArrayList<NovelSyncEntry>()
            sql.query(
                """
                SELECT n._id, n.source_id, n.url, n.kind, n.title, n.author, n.cover_url, n.favorite, n.date_added,
                    n.chapter_flags, n.viewer_flags
                FROM novel n
                WHERE n.favorite = 1
                    OR EXISTS (SELECT 1 FROM novel_chapter c JOIN novel_history h ON h.chapter_id = c._id
                        WHERE c.novel_id = n._id)
                    OR (n.source_id || char(10) || n.url) IN (SELECT key FROM novel_sync_changes WHERE entity = 'novel')
                """.trimIndent(),
            ) {
                val id = it.long(0)
                val key = NovelSyncKey(it.long(1), it.string(2))
                val stored = key.stored()
                novelIds[key] = id
                novels.add(
                    NovelSyncEntry(
                        key = key,
                        kind = it.long(3),
                        title = it.string(4),
                        author = it.stringOrNull(5)?.takeIf(String::isNotEmpty),
                        thumbnailUrl = remoteCover(it.stringOrNull(6)),
                        externalIds = externalIds[id].orEmpty(),
                        library = Stamped(
                            SyncLibraryState(it.bool(7), it.long(8)),
                            stamps.get("novel", stored, "favorite"),
                        ),
                        chapterFlags = Stamped(it.long(9), stamps.get("novel", stored, "chapterFlags")),
                        viewerFlags = Stamped(it.long(10), stamps.get("novel", stored, "viewerFlags")),
                        categories = Stamped(
                            memberships[id].orEmpty().sortedWith(utf8Order),
                            stamps.get("novel", stored, "categories"),
                        ),
                        tracks = tracksOf(tracks[id].orEmpty(), tombstones[stored], stored, stamps),
                        chapters = chapters[id].orEmpty(),
                    ),
                )
            }
            return novels.sortedBy { it.key }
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

        /** Chapters with any state worth syncing: read, bookmarked, started, in history, or changed. */
        private suspend fun readChapters(
            sql: SyncSql,
            s: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
        ): Map<Long, List<NovelSyncChapter>> {
            val result = HashMap<Long, MutableList<NovelSyncChapter>>()
            sql.query(
                """
                SELECT c.novel_id, c.url, c.name, c.number, c.volume, c.date_upload, c.read, c.bookmark, c.locator,
                    c.progress, n.source_id, n.url, h.last_read, h.read_duration_ms
                FROM novel_chapter c
                JOIN novel n ON n._id = c.novel_id
                LEFT JOIN novel_history h ON h.chapter_id = c._id
                WHERE c.read = 1 OR c.bookmark = 1 OR c.locator IS NOT NULL OR c.progress > 0 OR h._id IS NOT NULL
                    OR EXISTS (SELECT 1 FROM novel_sync_changes s WHERE s.entity = 'chapter'
                        AND s.key = n.source_id || char(10) || n.url || char(10) || c.url)
                """.trimIndent(),
            ) {
                val url = it.string(1)
                val key = "${it.long(10)}\n${it.string(11)}\n$url"
                val locator = Stamped(
                    NovelLocator(it.stringOrNull(8).orEmpty(), it.double(9)),
                    s.get("chapter", key, "locator"),
                )
                result.getOrPut(it.long(0)) { ArrayList() }.add(
                    NovelSyncChapter(
                        url = url,
                        info = NovelSyncChapterInfo(it.string(2), it.double(3), volumeName(it.double(4)), it.long(5)),
                        read = Stamped(it.bool(6), s.get("chapter", key, "read")),
                        bookmark = Stamped(it.bool(7), s.get("chapter", key, "bookmark")),
                        locator = locator,
                        locatorDevice = positionDevice(positions[key], locator.updatedAt, device),
                        lastRead = it.longOrNull(12) ?: 0,
                        readMs = it.longOrNull(13) ?: 0,
                        historyCleared = s.get("chapter", key, "historyCleared"),
                    ),
                )
            }
            return result.mapValues { (_, v) -> v.sortedWith { a, b -> utf8Order.compare(a.url, b.url) } }
        }
    }
}

/** Writes a merge result into the database where it differs, with the merged times as change times. */
private class Applier(private val db: SyncSql, private val local: LocalState) {
    private var novelsAdded = 0
    private var novelsChanged = 0
    private var chaptersChanged = 0
    private var categoriesChanged = 0
    private var tracksChanged = 0
    private val categoryIds = HashMap(local.categoryIds)

    fun report() = NovelSyncApplyReport(novelsAdded, novelsChanged, chaptersChanged, categoriesChanged, tracksChanged)

    suspend fun apply(merged: NovelSyncSnapshot, aliases: Map<String, String>) {
        categoriesChanged += db.applyCategoryAliases(
            "novel_category",
            CHANGES,
            aliases,
            categoryIds,
            "novel_categories",
            "novel_id",
            idColumn = "_id",
        )
        for (category in merged.categories) applyCategory(category)
        val localNovels = local.snapshot.novels.associateBy { it.key }
        for (entry in merged.novels) applyEntry(entry, localNovels[entry.key])
    }

    private suspend fun stamp(time: Millis, entity: String, key: String, field: String) =
        db.stamp(CHANGES, local.stamps, time, entity, key, field)

    private suspend fun applyCategory(category: SyncCategory) {
        val id = category.id
        if (category.deleted.value) {
            categoryIds.remove(id)?.let {
                db.execute("DELETE FROM novel_category WHERE _id = ?", it)
                categoriesChanged++
            }
            stamp(category.deleted.updatedAt, "category", id, "deleted")
            return
        }
        val rowId = categoryIds[id]
        if (rowId != null) {
            val differs = db.queryOne("SELECT name, sort, flags FROM novel_category WHERE _id = ?", rowId) {
                it.string(0) != category.name.value || it.long(1) != category.order.value ||
                    it.long(2) != category.flags.value
            } ?: true
            if (differs) {
                db.execute(
                    "UPDATE novel_category SET name = ?, sort = ?, flags = ? WHERE _id = ?",
                    category.name.value,
                    category.order.value,
                    category.flags.value,
                    rowId,
                )
                categoriesChanged++
            }
        } else {
            db.execute(
                "INSERT INTO novel_category(name, sort, flags, sync_uuid) VALUES (?, ?, ?, ?)",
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

    private suspend fun applyEntry(entry: NovelSyncEntry, current: NovelSyncEntry?) {
        val key = entry.key.stored()
        val (novelId, everything) = localId(entry) ?: return
        if (!everything) {
            applyChapters(entry.chapters, novelId, key)
            return
        }
        var changed = false
        val library = entry.library.value
        if (current == null || current.library.value != library ||
            current.chapterFlags.value != entry.chapterFlags.value ||
            current.viewerFlags.value != entry.viewerFlags.value
        ) {
            db.execute(
                "UPDATE novel SET favorite = ?, date_added = ?, chapter_flags = ?, viewer_flags = ? WHERE _id = ?",
                library.favorite,
                library.dateAdded,
                entry.chapterFlags.value,
                entry.viewerFlags.value,
                novelId,
            )
            changed = current != null
        }
        stamp(entry.library.updatedAt, "novel", key, "favorite")
        stamp(entry.chapterFlags.updatedAt, "novel", key, "chapterFlags")
        stamp(entry.viewerFlags.updatedAt, "novel", key, "viewerFlags")
        if (applyMembership(entry.categories.value, novelId) && current != null) changed = true
        stamp(entry.categories.updatedAt, "novel", key, "categories")
        // Ids this device doesn't know yet are added; the ones it has are kept
        for ((provider, value) in entry.externalIds.filterValues { it.isNotEmpty() }) {
            db.execute(
                "INSERT OR IGNORE INTO novel_external_id(novel_id, provider, value) VALUES (?, ?, ?)",
                novelId,
                provider,
                value,
            )
        }
        if (changed) novelsChanged++
        for (track in entry.tracks) {
            applyTrack(track, novelId, key, current?.tracks?.firstOrNull { it.trackerId == track.trackerId })
        }
        applyChapters(entry.chapters, novelId, key)
    }

    /**
     * The novel's row here and whether to take everything about it or only reading state. A novel missing here is
     * created (a stub, not initialized) only if another device has it in its library. A local book comes without its
     * file: its hash (the url) is kept so importing the same file again finds it.
     */
    private suspend fun localId(entry: NovelSyncEntry): Pair<Long, Boolean>? {
        local.novelIds[entry.key]?.let { return it to true }
        val existing = db.queryOne(
            "SELECT _id FROM novel WHERE source_id = ? AND url = ?",
            entry.key.source,
            entry.key.url,
        ) { it.long(0) }
        if (existing != null) return existing to entry.library.value.favorite
        if (!entry.library.value.favorite) return null
        val kind = if (entry.kind in 0..2) entry.kind else 0L
        val sha = entry.key.url.takeIf { kind == 2L && it.startsWith("sha256:") }?.removePrefix("sha256:")
        db.execute(
            """
            INSERT INTO novel(
                source_id, url, title, author, cover_url, kind, favorite, date_added, chapter_flags, viewer_flags,
                file_sha256
            ) VALUES (?, ?, ?, ?, ?, ?, 1, ?, ?, ?, ?)
            """.trimIndent(),
            entry.key.source,
            entry.key.url,
            entry.title.ifEmpty { entry.key.url },
            entry.author,
            entry.thumbnailUrl,
            kind,
            entry.library.value.dateAdded,
            entry.chapterFlags.value,
            entry.viewerFlags.value,
            sha,
        )
        novelsAdded++
        return db.lastInsertRowId() to true
    }

    private suspend fun applyMembership(ids: List<String>, novelId: Long): Boolean {
        val wanted = ids.mapNotNull { categoryIds[it] }.toSet()
        val current = db.query("SELECT category_id FROM novel_categories WHERE novel_id = ?", novelId) {
            it.long(0)
        }.toSet()
        if (wanted == current) return false
        db.execute("DELETE FROM novel_categories WHERE novel_id = ?", novelId)
        for (category in wanted.sorted()) {
            db.execute("INSERT INTO novel_categories(novel_id, category_id) VALUES (?, ?)", novelId, category)
        }
        return true
    }

    private suspend fun applyTrack(track: MediaSyncTrack, novelId: Long, key: String, entry: MediaSyncTrack?) {
        val trackKey = "$key\n${track.trackerId}"
        if (track.deleted.value) {
            if (db.execute("DELETE FROM novel_track WHERE novel_id = ? AND tracker_id = ?", novelId, track.trackerId) >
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
            // One record per tracker: the table's UNIQUE ... ON CONFLICT REPLACE replaces an existing one
            db.execute(
                """
                INSERT INTO novel_track(
                    novel_id, tracker_id, remote_id, library_id, title, last_chapter_read, total_chapters, status,
                    score, remote_url, start_date, finish_date, private
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """.trimIndent(),
                novelId,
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

    private class ChapterRow(
        val id: Long,
        val read: Boolean,
        val bookmark: Boolean,
        val locator: String?,
        val progress: Double,
        val historyId: Long?,
        val lastRead: Long,
        val readMs: Long,
    )

    /**
     * A chapter not here yet is created from its synced details (`date_fetch` 0: never new in Updates), at the end
     * of the list until the source's next refresh orders it.
     */
    private suspend fun applyChapters(chapters: List<NovelSyncChapter>, novelId: Long, key: String) {
        if (chapters.isEmpty()) return
        createMissingChapters(chapters, novelId)
        val byUrl = HashMap<String, ChapterRow>()
        db.query(
            """
            SELECT c._id, c.url, c.read, c.bookmark, c.locator, c.progress, h._id, h.last_read, h.read_duration_ms
            FROM novel_chapter c LEFT JOIN novel_history h ON h.chapter_id = c._id
            WHERE c.novel_id = ?
            """.trimIndent(),
            novelId,
        ) {
            byUrl.getOrPut(it.string(1)) {
                ChapterRow(
                    it.long(0),
                    it.bool(2),
                    it.bool(3),
                    it.stringOrNull(4),
                    it.double(5),
                    it.longOrNull(6),
                    it.longOrNull(7) ?: 0,
                    it.longOrNull(8) ?: 0,
                )
            }
        }
        for (chapter in chapters) {
            val row = byUrl[chapter.url] ?: continue
            val chapterKey = "$key\n${chapter.url}"
            val wanted = chapter.locator.value
            val wantedLocator = wanted.locator.takeIf { it.isNotEmpty() }
            val locatorChanged = row.locator != wantedLocator || row.progress != wanted.progress
            var changed = false
            if (row.read != chapter.read.value || row.bookmark != chapter.bookmark.value || locatorChanged) {
                // The locator's time is the chapter's `last_read`: it decides which locator wins in a backup
                val lastRead = if (locatorChanged) chapter.locator.updatedAt else 0L
                db.execute(
                    "UPDATE novel_chapter SET read = ?, bookmark = ?, locator = ?, progress = ?, " +
                        "last_read = MAX(last_read, ?) WHERE _id = ?",
                    chapter.read.value,
                    chapter.bookmark.value,
                    wantedLocator,
                    wanted.progress,
                    lastRead,
                    row.id,
                )
                changed = true
            }
            if (applyHistory(chapter, row)) changed = true
            if (changed) chaptersChanged++
            // Another device's newer locator: remember which device, so this one can say so
            if (chapter.locator.updatedAt > local.stamps.get("chapter", chapterKey, "locator")) {
                db.recordPosition(POSITIONS, chapter.locatorDevice, chapterKey, chapter.locator.updatedAt)
            }
            stamp(chapter.read.updatedAt, "chapter", chapterKey, "read")
            stamp(chapter.bookmark.updatedAt, "chapter", chapterKey, "bookmark")
            stamp(chapter.locator.updatedAt, "chapter", chapterKey, "locator")
            stamp(chapter.historyCleared, "chapter", chapterKey, "historyCleared")
        }
    }

    private suspend fun createMissingChapters(chapters: List<NovelSyncChapter>, novelId: Long) {
        val existing = db.query("SELECT url FROM novel_chapter WHERE novel_id = ?", novelId) { it.string(0) }.toSet()
        for (chapter in chapters.filter { it.url !in existing }) {
            val info = chapter.info ?: continue
            db.execute(
                "INSERT INTO novel_chapter(novel_id, url, name, number, volume, source_order, date_upload) " +
                    "VALUES (?, ?, ?, ?, ?, " +
                    "(SELECT COALESCE(MAX(source_order) + 1, 0) FROM novel_chapter WHERE novel_id = ?), ?)",
                novelId,
                chapter.url,
                info.name,
                info.number,
                volumeNumber(info.volume),
                novelId,
                info.dateUpload,
            )
        }
    }

    private suspend fun applyHistory(chapter: NovelSyncChapter, row: ChapterRow): Boolean {
        if (!chapter.hasHistory) {
            if (row.historyId == null) return false
            db.execute("DELETE FROM novel_history WHERE chapter_id = ?", row.id)
            return true
        }
        if (row.historyId != null && row.lastRead == chapter.lastRead && row.readMs == chapter.readMs) return false
        db.execute(
            "INSERT INTO novel_history(chapter_id, last_read, read_duration_ms) VALUES (?, ?, ?) " +
                "ON CONFLICT(chapter_id) DO UPDATE SET last_read = excluded.last_read, " +
                "read_duration_ms = excluded.read_duration_ms",
            row.id,
            chapter.lastRead,
            chapter.readMs,
        )
        return true
    }
}
