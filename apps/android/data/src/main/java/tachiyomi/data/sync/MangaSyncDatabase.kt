package tachiyomi.data.sync

import app.cash.sqldelight.db.SqlDriver
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import yorin.sync.MangaApplyResult
import yorin.sync.Millis
import yorin.sync.PositionEntry
import yorin.sync.PositionRow
import yorin.sync.Stamped
import yorin.sync.Stamps
import yorin.sync.SyncApplyReport
import yorin.sync.SyncCategory
import yorin.sync.SyncChapter
import yorin.sync.SyncChapterInfo
import yorin.sync.SyncLibraryState
import yorin.sync.SyncManga
import yorin.sync.SyncMangaKey
import yorin.sync.SyncMerge
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSnapshot
import yorin.sync.SyncSql
import yorin.sync.SyncTrack
import yorin.sync.SyncTrackLink
import yorin.sync.applyCategoryAliases
import yorin.sync.categoryTombstones
import yorin.sync.positionDevice
import yorin.sync.readPositions
import yorin.sync.recordPosition
import yorin.sync.setSuppressed
import yorin.sync.stamp
import yorin.sync.utf8Order

private const val CHANGES = "sync_changes"
private const val POSITIONS = "sync_position_devices"
private const val FLAGS = "sync_flags"
private val WRITTEN_TABLES = arrayOf(
    "manga",
    "chapter",
    "history",
    "category",
    "manga_category",
    "manga_track",
    "excluded_scanlator",
    "source",
)
private const val SCANLATORS_FIELD = "scanlators"

/** Parked categories sit here while others take their `order` (unique per category). */
private const val PARKED_ORDER = -1_000_000L

/**
 * The manga half of folder sync against the library database: this device's snapshot and writing a merge result back
 * (iOS `SyncLocalState` and `SyncApply`; port of apps/desktop/crates/yorin-sync/src/manga_db.rs). Not on Android: the
 * user's edits to a manga's details (`custom`), which this schema has no table for, and a category's own sort.
 */
@Inject
@SingleIn(AppScope::class)
class MangaSyncDatabase(driver: SqlDriver) {

    private val sql = SyncSql(driver)

    /** This device's manga state as it would be published. [device] labels the positions set here. */
    suspend fun snapshot(
        device: SyncPositionDevice?,
    ): SyncSnapshot = sql.inTransaction { LocalState.read(this, device).snapshot }

    /** `apply_manga`: merges [remotes] into the database in one transaction, with change tracking suppressed. */
    suspend fun apply(remotes: List<SyncSnapshot>, device: SyncPositionDevice?): MangaApplyResult {
        val result = applyInTransaction(remotes, device)
        // Raw SQL does not wake the generated queries, so the screens showing these tables are told here.
        if (result.report.total > 0) sql.notifyTables(*WRITTEN_TABLES)
        return result
    }

    private suspend fun applyInTransaction(
        remotes: List<SyncSnapshot>,
        device: SyncPositionDevice?,
    ): MangaApplyResult = sql.inTransaction {
        val local = LocalState.read(this, device)
        val merged = SyncMerge.merge(listOf(local.snapshot) + remotes)
        setSuppressed(FLAGS, true)
        val applier = Applier(this, local)
        applier.apply(merged.snapshot, merged.categoryAliases)
        setSuppressed(FLAGS, false)
        MangaApplyResult(applier.report(), LocalState.read(this, device).snapshot)
    }

    /** Changes whenever something is tracked as changed here, so a change signal can be told from a sync's own write. */
    suspend fun changeMarker(): String =
        sql.queryOne("SELECT COALESCE(MAX(updated_at), 0), COUNT(*) FROM $CHANGES") { "${it.long(0)}:${it.long(1)}" }
            .orEmpty()

    /** The manga's latest reading position across devices, from the change times; null when it never changed. */
    suspend fun positionRow(mangaId: Long): PositionRow? = sql.queryOne(
        """
        SELECT c.id, c.remote_name, c.user_last_page_read, c.user_read, s.updated_at,
            d.device_id, d.device_name, d.updated_at
        FROM chapter c
        JOIN manga m ON m.id = c.manga_id
        JOIN sync_changes s ON s.entity = 'chapter' AND s.field = 'lastPage'
            AND s.key = m.source_id || char(10) || m.remote_url || char(10) || c.remote_url
        LEFT JOIN sync_position_devices d ON d.key = s.key
        WHERE c.manga_id = ?
        ORDER BY s.updated_at DESC
        LIMIT 1
        """.trimIndent(),
        mangaId,
    ) {
        PositionRow(
            id = it.long(0),
            name = it.string(1),
            number = null,
            position = it.long(2),
            finished = it.bool(3),
            stampMs = it.long(4),
            deviceId = it.stringOrNull(5),
            deviceName = it.stringOrNull(6),
            deviceAt = it.longOrNull(7),
        )
    }
}

private class LocalState(
    val snapshot: SyncSnapshot,
    val mangaIds: Map<SyncMangaKey, Long>,
    val categoryIds: Map<String, Long>,
    val stamps: Stamps,
    val positions: Map<String, PositionEntry>,
) {
    companion object {
        suspend fun read(sql: SyncSql, device: SyncPositionDevice?): LocalState {
            val stamps = Stamps.read(sql, CHANGES)
            val positions = readPositions(sql, POSITIONS)
            val categoryIds = HashMap<String, Long>()
            val categories = readCategories(sql, stamps, categoryIds)
            val mangaIds = HashMap<SyncMangaKey, Long>()
            val manga = readManga(sql, stamps, positions, device, mangaIds)
            return LocalState(SyncSnapshot(categories, manga), mangaIds, categoryIds, stamps, positions)
        }

        private suspend fun readCategories(
            sql: SyncSql,
            stamps: Stamps,
            categoryIds: MutableMap<String, Long>,
        ): List<SyncCategory> {
            val categories = ArrayList<SyncCategory>()
            sql.query("SELECT id, name, `order`, flags, sync_uuid FROM category WHERE sync_uuid IS NOT NULL") {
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

        private suspend fun readManga(
            sql: SyncSql,
            stamps: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
            mangaIds: MutableMap<SyncMangaKey, Long>,
        ): List<SyncManga> {
            val memberships = HashMap<Long, MutableList<String>>()
            sql.query(
                "SELECT mc.manga_id, c.sync_uuid FROM manga_category mc JOIN category c ON c.id = mc.category_id " +
                    "WHERE c.sync_uuid IS NOT NULL",
            ) { memberships.getOrPut(it.long(0)) { ArrayList() }.add(it.string(1)) }
            val hidden = HashMap<Long, MutableList<String>>()
            sql.query("SELECT manga_id, scanlator FROM excluded_scanlator ORDER BY scanlator") {
                hidden.getOrPut(it.long(0)) { ArrayList() }.add(it.string(1))
            }
            val tracks = readTracks(sql)
            val chapters = readChapters(sql, stamps, positions, device)
            val tombstones = stamps.trackTombstones()

            val manga = ArrayList<SyncManga>()
            sql.query(
                """
                SELECT m.id, m.source_id, m.remote_url, m.remote_title, m.remote_author, m.remote_artist,
                    m.remote_genre, m.remote_status, m.remote_cover, m.user_favorite_at, m.user_reader_flags,
                    m.user_chapter_flags, s.name
                FROM manga m LEFT JOIN source s ON s.id = m.source_id
                WHERE m.user_favorite_at IS NOT NULL
                    OR EXISTS (SELECT 1 FROM chapter c JOIN history h ON h.chapter_id = c.id
                        WHERE c.manga_id = m.id AND h.read_at IS NOT NULL)
                    OR (m.source_id || char(10) || m.remote_url) IN (SELECT key FROM sync_changes WHERE entity = 'manga')
                """.trimIndent(),
            ) {
                val id = it.long(0)
                val key = SyncMangaKey(it.long(1), it.string(2))
                val stored = key.stored()
                val favoriteAt = it.longOrNull(9)
                mangaIds[key] = id
                manga.add(
                    SyncManga(
                        key = key,
                        title = it.string(3),
                        author = it.stringOrNull(4),
                        artist = it.stringOrNull(5),
                        genre = it.stringOrNull(6),
                        status = it.long(7),
                        thumbnailUrl = it.stringOrNull(8),
                        sourceName = it.stringOrNull(12),
                        library = Stamped(
                            SyncLibraryState(favoriteAt != null, favoriteAt ?: 0),
                            stamps.get("manga", stored, "favorite"),
                        ),
                        viewerFlags = Stamped(it.long(10), stamps.get("manga", stored, "viewer")),
                        chapterFlags = Stamped(it.long(11), stamps.get("manga", stored, "chapterFlags")),
                        excludedScanlators = Stamped(
                            hidden[id].orEmpty(),
                            stamps.get("manga", stored, SCANLATORS_FIELD),
                        ),
                        categories = Stamped(
                            memberships[id].orEmpty().sortedWith(utf8Order),
                            stamps.get("manga", stored, "categories"),
                        ),
                        tracks = tracksOf(tracks[id].orEmpty(), tombstones[stored], stored, stamps),
                        chapters = chapters[id].orEmpty(),
                    ),
                )
            }
            return manga.sortedBy { it.key }
        }

        private class TrackRow(
            val trackerId: Long,
            val link: SyncTrackLink,
            val status: Long,
            val score: Double,
            val progress: Double,
        )

        private suspend fun readTracks(sql: SyncSql): Map<Long, List<TrackRow>> {
            val result = HashMap<Long, MutableList<TrackRow>>()
            sql.query(
                "SELECT manga_id, tracker_id, remote_id, library_id, title, remote_url, total_chapters, private, " +
                    "status, score, last_chapter_read FROM manga_track",
            ) {
                result.getOrPut(it.long(0)) { ArrayList() }.add(
                    TrackRow(
                        it.long(1),
                        SyncTrackLink(it.long(2), it.longOrNull(3), it.string(4), it.string(5), it.long(6), it.bool(7)),
                        it.long(8),
                        it.double(9),
                        it.double(10),
                    ),
                )
            }
            return result
        }

        private fun tracksOf(
            rows: List<TrackRow>,
            removed: Map<Long, Millis>?,
            key: String,
            s: Stamps,
        ): List<SyncTrack> {
            val tracks = rows.map { r ->
                val stored = "$key\n${r.trackerId}"
                SyncTrack(
                    syncId = r.trackerId,
                    link = Stamped(r.link, s.get("track", stored, "link")),
                    status = Stamped(r.status, s.get("track", stored, "status")),
                    score = Stamped(r.score, s.get("track", stored, "score")),
                    progress = Stamped(r.progress, s.get("track", stored, "progress")),
                    deleted = Stamped(false, s.get("track", stored, "deleted")),
                )
            }.toMutableList()
            for ((syncId, deleted) in removed.orEmpty()) {
                if (tracks.any { it.syncId == syncId }) continue
                tracks.add(
                    SyncTrack(
                        syncId,
                        Stamped.unset(SyncTrackLink(0, null, "", "", 0, false)),
                        Stamped.unset(0L),
                        Stamped.unset(0.0),
                        Stamped.unset(0.0),
                        Stamped(true, deleted),
                    ),
                )
            }
            return tracks.sortedBy { it.syncId }
        }

        /** Chapters with state worth syncing: read, bookmarked, started, in history, or changed. */
        private suspend fun readChapters(
            sql: SyncSql,
            s: Stamps,
            positions: Map<String, PositionEntry>,
            device: SyncPositionDevice?,
        ): Map<Long, List<SyncChapter>> {
            val result = HashMap<Long, MutableList<SyncChapter>>()
            sql.query(
                """
                SELECT c.manga_id, c.remote_url, c.remote_name, c.remote_chapter_number, c.remote_scanlator,
                    c.remote_date_upload, c.remote_order, c.state_date_fetch, m.user_favorite_at, c.user_read,
                    c.user_bookmark, c.user_last_page_read, m.source_id, m.remote_url, h.read_at, h.read_duration
                FROM chapter c
                JOIN manga m ON m.id = c.manga_id
                LEFT JOIN history h ON h.chapter_id = c.id
                WHERE c.user_read = 1 OR c.user_bookmark = 1 OR c.user_last_page_read > 0 OR h.read_at IS NOT NULL
                    OR EXISTS (SELECT 1 FROM sync_changes s WHERE s.entity = 'chapter'
                        AND s.key = m.source_id || char(10) || m.remote_url || char(10) || c.remote_url)
                """.trimIndent(),
            ) {
                val url = it.string(1)
                val key = "${it.long(12)}\n${it.string(13)}\n$url"
                val fetched = it.long(7)
                val added = it.longOrNull(8) ?: 0
                val lastPage = Stamped(it.long(11), s.get("chapter", key, "lastPage"))
                val readAt = it.longOrNull(14)
                result.getOrPut(it.long(0)) { ArrayList() }.add(
                    SyncChapter(
                        url = url,
                        info = SyncChapterInfo(
                            name = it.string(2),
                            number = it.double(3),
                            scanlator = it.stringOrNull(4),
                            dateUpload = it.longOrNull(5) ?: 0,
                            sourceOrder = it.long(6),
                            // Only a chapter that arrived as an update carries its fetch time
                            dateFetch = fetched.takeIf { f -> f > added },
                        ),
                        read = Stamped(it.bool(9), s.get("chapter", key, "read")),
                        bookmark = Stamped(it.bool(10), s.get("chapter", key, "bookmark")),
                        lastPageRead = lastPage,
                        lastPageDevice = positionDevice(positions[key], lastPage.updatedAt, device),
                        lastRead = readAt ?: 0,
                        timeRead = if (readAt != null) it.longOrNull(15) ?: 0 else 0,
                        historyCleared = s.get("chapter", key, "historyCleared"),
                    ),
                )
            }
            return result.mapValues { (_, v) -> v.sortedWith { a, b -> utf8Order.compare(a.url, b.url) } }
        }
    }
}

/** Writes a merge result into the database where it differs, with the merged times as change times (`SyncApplier`). */
private class Applier(private val db: SyncSql, private val local: LocalState) {
    private var mangaAdded = 0
    private var mangaChanged = 0
    private var chaptersChanged = 0
    private var categoriesChanged = 0
    private var tracksChanged = 0
    private val categoryIds = HashMap(local.categoryIds)

    fun report() = SyncApplyReport(mangaAdded, mangaChanged, chaptersChanged, categoriesChanged, tracksChanged)

    suspend fun apply(merged: SyncSnapshot, aliases: Map<String, String>) {
        categoriesChanged += db.applyCategoryAliases(
            "category",
            CHANGES,
            aliases,
            categoryIds,
            "manga_category",
            "manga_id",
        )
        applyCategories(merged.categories)
        val localManga = local.snapshot.manga.associateBy { it.key }
        for (manga in merged.manga) applyManga(manga, localManga[manga.key])
    }

    private suspend fun stamp(time: Millis, entity: String, key: String, field: String) =
        db.stamp(CHANGES, local.stamps, time, entity, key, field)

    // Categories

    private class Row(val name: String, val order: Long, val flags: Long)

    /**
     * `category.order` is unique here, so categories that would share one (two devices numbered them separately) are
     * spread by id, and the ones moving are parked on a free number while the others take theirs.
     */
    private suspend fun applyCategories(categories: List<SyncCategory>) {
        for (category in categories.filter { it.deleted.value }) {
            categoryIds.remove(category.id)?.let {
                db.execute("DELETE FROM category WHERE id = ?", it)
                categoriesChanged++
            }
            stamp(category.deleted.updatedAt, "category", category.id, "deleted")
        }
        val live = categories.filter { !it.deleted.value }
            .sortedWith(
                compareBy<SyncCategory> {
                    it.order.value
                }.thenComparing { a, b -> utf8Order.compare(a.id, b.id) },
            )
        val used = hashSetOf(-1L)
        val wanted = LinkedHashMap<SyncCategory, Long>()
        for (category in live) {
            var order = category.order.value
            while (order in used) order++
            used.add(order)
            wanted[category] = order
        }
        val current = HashMap<Long, Row>()
        db.query("SELECT id, name, `order`, flags FROM category WHERE sync_uuid IS NOT NULL") {
            current[it.long(0)] = Row(it.string(1), it.long(2), it.long(3))
        }
        // A synced row the merge does not mention keeps its order, which a wanted one may take: park it.
        val wantedIds = wanted.keys.mapNotNull { categoryIds[it.id] }.toSet()
        for ((id, row) in current) {
            if (id !in wantedIds && row.order >= 0) {
                db.execute("UPDATE category SET `order` = ? WHERE id = ?", PARKED_ORDER - id, id)
            }
        }
        for ((category, order) in wanted) {
            val id = categoryIds[category.id] ?: continue
            if (current[id]?.order !=
                order
            ) {
                db.execute("UPDATE category SET `order` = ? WHERE id = ?", PARKED_ORDER - id, id)
            }
        }
        for ((category, order) in wanted) {
            val id = categoryIds[category.id]
            if (id != null) {
                val row = current[id]
                if (row == null || row.name != category.name.value || row.order != order ||
                    row.flags != category.flags.value
                ) {
                    db.execute(
                        "UPDATE category SET name = ?, `order` = ?, flags = ? WHERE id = ?",
                        category.name.value,
                        order,
                        category.flags.value,
                        id,
                    )
                    categoriesChanged++
                }
            } else {
                db.execute(
                    "INSERT INTO category(name, `order`, flags, sync_uuid) VALUES (?, ?, ?, ?)",
                    category.name.value,
                    order,
                    category.flags.value,
                    category.id,
                )
                categoryIds[category.id] = db.lastInsertRowId()
                categoriesChanged++
            }
            stamp(category.name.updatedAt, "category", category.id, "name")
            stamp(category.order.updatedAt, "category", category.id, "order")
            stamp(category.flags.updatedAt, "category", category.id, "flags")
            stamp(category.deleted.updatedAt, "category", category.id, "deleted")
        }
    }

    // Manga

    private suspend fun applyManga(manga: SyncManga, entry: SyncManga?) {
        val key = manga.key.stored()
        val (mangaId, everything) = localId(manga) ?: return
        if (!everything) {
            applyChapters(manga.chapters, mangaId, key)
            return
        }
        var changed = false
        val library = manga.library.value.normalized()
        if (entry == null || entry.library.value.normalized() != library ||
            entry.viewerFlags.value != manga.viewerFlags.value ||
            entry.chapterFlags.value != manga.chapterFlags.value
        ) {
            db.execute(
                "UPDATE manga SET user_favorite_at = ?, user_reader_flags = ?, user_chapter_flags = ? WHERE id = ?",
                if (library.favorite) library.dateAdded else null,
                manga.viewerFlags.value,
                manga.chapterFlags.value,
                mangaId,
            )
            changed = entry != null
        }
        stamp(manga.library.updatedAt, "manga", key, "favorite")
        stamp(manga.viewerFlags.updatedAt, "manga", key, "viewer")
        stamp(manga.chapterFlags.updatedAt, "manga", key, "chapterFlags")

        if (entry?.excludedScanlators?.value != manga.excludedScanlators.value) {
            db.execute("DELETE FROM excluded_scanlator WHERE manga_id = ?", mangaId)
            for (name in manga.excludedScanlators.value.filter { it.isNotEmpty() }.distinct()) {
                db.execute("INSERT INTO excluded_scanlator(manga_id, scanlator) VALUES (?, ?)", mangaId, name)
            }
            if (entry != null) changed = true
        }
        stamp(manga.excludedScanlators.updatedAt, "manga", key, SCANLATORS_FIELD)

        if (applyMembership(manga.categories.value, mangaId) && entry != null) changed = true
        stamp(manga.categories.updatedAt, "manga", key, "categories")
        if (changed) mangaChanged++

        for (track in manga.tracks) {
            applyTrack(track, mangaId, key, entry?.tracks?.firstOrNull { it.syncId == track.syncId })
        }
        applyChapters(manga.chapters, mangaId, key)
    }

    private fun SyncLibraryState.normalized() = if (favorite) this else SyncLibraryState(false, 0)

    /** The manga's row here and whether to take everything about it or only reading state. */
    private suspend fun localId(manga: SyncManga): Pair<Long, Boolean>? {
        local.mangaIds[manga.key]?.let { return it to true }
        val existing = db.queryOne(
            "SELECT id FROM manga WHERE source_id = ? AND remote_url = ?",
            manga.key.source,
            manga.key.url,
        ) { it.long(0) }
        if (existing != null) return existing to manga.library.value.favorite
        if (!manga.library.value.favorite) return null
        val id = insertStub(manga)
        mangaAdded++
        return id to true
    }

    /** A manga from another device's library: enough to show it, not initialized so the source fills in the rest. */
    private suspend fun insertStub(manga: SyncManga): Long {
        db.execute(
            """
            INSERT INTO manga(
                source_id, remote_url, remote_title, remote_author, remote_artist, remote_description, remote_genre,
                remote_status, remote_cover, remote_update_strategy, remote_memo, user_favorite_at, user_notes,
                user_reader_flags, user_chapter_flags, state_chapter_last_update, state_chapter_next_update,
                state_chapter_fetch_interval, state_cover_last_modified, state_initialized
            ) VALUES (?, ?, ?, ?, ?, NULL, ?, ?, ?, 0, CAST('{}' AS BLOB), ?, '', ?, ?, NULL, NULL, 0, NULL, 0)
            """.trimIndent(),
            manga.key.source,
            manga.key.url,
            manga.title.ifEmpty { manga.key.url },
            manga.author,
            manga.artist,
            manga.genre,
            if (manga.status in 0..6) manga.status else 0L,
            manga.thumbnailUrl,
            manga.library.value.dateAdded,
            manga.viewerFlags.value,
            manga.chapterFlags.value,
        )
        val id = db.lastInsertRowId()
        manga.sourceName?.takeIf { it.isNotEmpty() }?.let {
            db.execute("INSERT OR IGNORE INTO source(id, name, language) VALUES (?, ?, '')", manga.key.source, it)
        }
        return id
    }

    /** Returns whether the manga's categories changed. */
    private suspend fun applyMembership(ids: List<String>, mangaId: Long): Boolean {
        val wanted = ids.mapNotNull { categoryIds[it] }.toSet()
        val current = db.query("SELECT category_id FROM manga_category WHERE manga_id = ?", mangaId) {
            it.long(0)
        }.toSet()
        if (wanted == current) return false
        db.execute("DELETE FROM manga_category WHERE manga_id = ?", mangaId)
        for (category in wanted.sorted()) {
            db.execute("INSERT INTO manga_category(manga_id, category_id) VALUES (?, ?)", mangaId, category)
        }
        return true
    }

    // Tracking

    private suspend fun applyTrack(track: SyncTrack, mangaId: Long, key: String, entry: SyncTrack?) {
        val trackKey = "$key\n${track.syncId}"
        if (track.deleted.value) {
            if (db.execute("DELETE FROM manga_track WHERE manga_id = ? AND tracker_id = ?", mangaId, track.syncId) >
                0
            ) {
                tracksChanged++
            }
        } else if (entry == null || entry.deleted.value || entry.link.value != track.link.value ||
            entry.status.value != track.status.value || entry.score.value != track.score.value ||
            entry.progress.value != track.progress.value
        ) {
            val link = track.link.value
            // The tracker dates are not synced for manga, so an existing row keeps its own
            db.execute(
                """
                INSERT INTO manga_track(
                    manga_id, tracker_id, remote_id, remote_url, library_id, title, last_chapter_read, total_chapters,
                    status, score, start_date, finish_date, private
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, NULL, NULL, ?)
                ON CONFLICT(manga_id, tracker_id) DO UPDATE SET
                    remote_id = excluded.remote_id, remote_url = excluded.remote_url,
                    library_id = excluded.library_id, title = excluded.title,
                    last_chapter_read = excluded.last_chapter_read, total_chapters = excluded.total_chapters,
                    status = excluded.status, score = excluded.score, private = excluded.private
                """.trimIndent(),
                mangaId,
                track.syncId,
                link.mediaId,
                link.url,
                link.libraryId,
                link.title,
                track.progress.value,
                link.totalChapters,
                track.status.value,
                track.score.value,
                link.isPrivate,
            )
            tracksChanged++
        }
        stamp(track.link.updatedAt, "track", trackKey, "link")
        stamp(track.status.updatedAt, "track", trackKey, "status")
        stamp(track.score.updatedAt, "track", trackKey, "score")
        stamp(track.progress.updatedAt, "track", trackKey, "progress")
        stamp(track.deleted.updatedAt, "track", trackKey, "deleted")
    }

    // Chapters

    private class ChapterRow(
        val id: Long,
        val read: Boolean,
        val bookmark: Boolean,
        val lastPage: Long,
        val dateFetch: Long,
        val readAt: Long?,
        val readDuration: Long,
    )

    /** A chapter not here yet is created from its synced details, so its read state and history arrive now. */
    private suspend fun applyChapters(chapters: List<SyncChapter>, mangaId: Long, key: String) {
        if (chapters.isEmpty()) return
        val dateAdded =
            db.queryOne("SELECT user_favorite_at FROM manga WHERE id = ?", mangaId) { it.longOrNull(0) ?: 0L } ?: 0L
        createMissingChapters(chapters, mangaId, dateAdded)
        val byUrl = HashMap<String, ChapterRow>()
        db.query(
            """
            SELECT c.id, c.remote_url, c.user_read, c.user_bookmark, c.user_last_page_read, c.state_date_fetch,
                h.read_at, h.read_duration
            FROM chapter c LEFT JOIN history h ON h.chapter_id = c.id WHERE c.manga_id = ?
            """.trimIndent(),
            mangaId,
        ) {
            byUrl.putIfAbsent(
                it.string(1),
                ChapterRow(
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
        for (chapter in chapters) {
            val row = byUrl[chapter.url] ?: continue
            var changed = false
            if (row.read != chapter.read.value || row.bookmark != chapter.bookmark.value ||
                row.lastPage != chapter.lastPageRead.value
            ) {
                db.execute(
                    "UPDATE chapter SET user_read = ?, user_bookmark = ?, user_last_page_read = ? WHERE id = ?",
                    chapter.read.value,
                    chapter.bookmark.value,
                    chapter.lastPageRead.value,
                    row.id,
                )
                changed = true
            }
            if (applyHistory(chapter, row, mangaId)) changed = true
            // A chapter that only "came with the manga" takes another device's update fetch time; a real one is kept
            chapter.info?.dateFetch?.let { remote ->
                if (remote > dateAdded && row.dateFetch <= dateAdded) {
                    db.execute("UPDATE chapter SET state_date_fetch = ? WHERE id = ?", remote, row.id)
                }
            }
            if (changed) chaptersChanged++
            val chapterKey = "$key\n${chapter.url}"
            if (chapter.lastPageRead.updatedAt > local.stamps.get("chapter", chapterKey, "lastPage")) {
                db.recordPosition(POSITIONS, chapter.lastPageDevice, chapterKey, chapter.lastPageRead.updatedAt)
            }
            stamp(chapter.read.updatedAt, "chapter", chapterKey, "read")
            stamp(chapter.bookmark.updatedAt, "chapter", chapterKey, "bookmark")
            stamp(chapter.lastPageRead.updatedAt, "chapter", chapterKey, "lastPage")
            stamp(chapter.historyCleared, "chapter", chapterKey, "historyCleared")
        }
    }

    private suspend fun createMissingChapters(chapters: List<SyncChapter>, mangaId: Long, dateAdded: Millis) {
        val existing = db.query("SELECT remote_url FROM chapter WHERE manga_id = ?", mangaId) { it.string(0) }.toSet()
        for (chapter in chapters.filter { it.url !in existing }) {
            val info = chapter.info ?: continue
            db.execute(
                """
                INSERT INTO chapter(
                    manga_id, remote_url, remote_name, remote_scanlator, remote_chapter_number, remote_date_upload,
                    remote_order, remote_memo, user_read, user_bookmark, user_last_page_read, state_date_fetch
                ) VALUES (?, ?, ?, ?, ?, NULLIF(?, 0), ?, CAST('{}' AS BLOB), 0, 0, 0, ?)
                """.trimIndent(),
                mangaId,
                chapter.url,
                info.name,
                info.scanlator,
                // iOS goes through a Float
                info.number.toFloat().toDouble(),
                info.dateUpload,
                info.sourceOrder,
                info.dateFetch ?: dateAdded,
            )
        }
    }

    /** Returns whether the chapter's history changed. The merged time is the later of the devices', never earlier. */
    private suspend fun applyHistory(chapter: SyncChapter, row: ChapterRow, mangaId: Long): Boolean {
        if (!chapter.hasHistory) {
            if (row.readAt == null) return false
            db.execute("DELETE FROM history WHERE chapter_id = ?", row.id)
            return true
        }
        if (row.readAt == chapter.lastRead && row.readDuration == chapter.timeRead) return false
        db.execute(
            """
            INSERT INTO history(manga_id, chapter_id, read_at, read_duration) VALUES (?, ?, ?, ?)
            ON CONFLICT(chapter_id) DO UPDATE SET read_at = excluded.read_at, read_duration = excluded.read_duration
            """.trimIndent(),
            mangaId,
            row.id,
            chapter.lastRead,
            chapter.timeRead,
        )
        return true
    }
}
