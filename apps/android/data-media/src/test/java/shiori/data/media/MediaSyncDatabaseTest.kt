package shiori.data.media

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import yorin.sync.MediaSyncApplyReport
import yorin.sync.MediaSyncFile
import yorin.sync.Stamped
import yorin.sync.SyncMerge
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSql
import yorin.sync.mediaPositionHint
import java.io.File
import java.util.Properties

private fun fixture(name: String): ByteArray = File(System.getProperty("yorin.sync.fixtures"), name).readBytes()

/** A device: its own in-memory media database and a hand-set clock (iOS `MediaSyncDevice`). */
private class Device(val id: String, val name: String) {
    val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY, Properties().apply { put("foreign_keys", "true") })
    val sql = SyncSql(driver)
    val store = MediaSyncDatabase(MediaSqlDriver(driver))
    val position get() = SyncPositionDevice(id, name)

    suspend fun at(time: Long) {
        sql.execute("UPDATE media_sync_flags SET clock = ?", time)
    }

    suspend fun exec(statement: String, vararg args: Any?) = sql.execute(statement, *args)

    suspend fun long(query: String, vararg args: Any?): Long = sql.queryOne(query, *args) { it.long(0) }!!

    suspend fun string(query: String, vararg args: Any?): String = sql.queryOne(query, *args) { it.string(0) }!!

    suspend fun stamp(entity: String, key: String, field: String): Long? = sql.queryOne(
        "SELECT updated_at FROM media_sync_changes WHERE entity = ? AND key = ? AND field = ?",
        entity,
        key,
        field,
    ) { it.long(0) }

    /** A show from source 9 with episodes `<url>/e/<n>`, in the library unless [favorite] is false. */
    suspend fun addShow(url: String, episodes: Int, favorite: Boolean): Long {
        exec("INSERT INTO media(source_id, url, title) VALUES (9, ?, ?)", url, "Show $url")
        val id = sql.lastInsertRowId()
        for (n in 1..episodes) {
            exec(
                "INSERT INTO media_episode(media_id, url, name, episode_number) VALUES (?, ?, ?, ?)",
                id,
                "$url/e/$n",
                "E$n",
                n.toDouble(),
            )
        }
        if (favorite) exec("UPDATE media SET favorite = 1, date_added = 1000 WHERE id = ?", id)
        return id
    }

    suspend fun watch(url: String, positionMs: Long, durationMs: Long, watchMs: Long, at: Long) {
        exec("UPDATE media_episode SET position_ms = ?, duration_ms = ? WHERE url = ?", positionMs, durationMs, url)
        exec(
            """
            INSERT INTO media_history(episode_id, last_seen, watch_duration_ms)
            SELECT id, ?, ? FROM media_episode WHERE url = ?
            ON CONFLICT(episode_id) DO UPDATE SET last_seen = excluded.last_seen,
                watch_duration_ms = excluded.watch_duration_ms
            """.trimIndent(),
            at,
            watchMs,
            url,
        )
    }

    suspend fun mediaId(url: String): Long? = sql.queryOne(
        "SELECT id FROM media WHERE source_id = 9 AND url = ?",
        url,
    ) {
        it.long(0)
    }

    suspend fun syncWith(vararg others: Device): MediaSyncApplyReport {
        val snapshots = others.map { it.store.snapshot(it.position) }
        return store.apply(snapshots, position).report
    }
}

private suspend fun device(id: String, name: String) = Device(id, name).also {
    MediaDatabase.Schema.awaitCreate(it.driver)
}

private const val KEY = "9\n/a/1"

class MediaSyncDatabaseTest {

    @Test
    fun `write paths record when fields changed`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        val id = phone.addShow("/a/1", 2, true)
        phone.stamp("media", KEY, "favorite") shouldBe 1000
        phone.at(2000)
        phone.exec("UPDATE media_episode SET seen = 1 WHERE url = '/a/1/e/1'")
        phone.stamp("episode", "$KEY\n/a/1/e/1", "seen") shouldBe 2000
        phone.stamp("episode", "$KEY\n/a/1/e/1", "bookmark").shouldBeNull()
        phone.exec("UPDATE media_episode SET position_ms = 5000 WHERE url = '/a/1/e/2'")
        phone.stamp("episode", "$KEY\n/a/1/e/2", "position") shouldBe 2000
        phone.at(3000)
        phone.exec("UPDATE media SET episode_flags = 4, viewer_flags = 1")
        phone.stamp("media", KEY, "episodeFlags") shouldBe 3000
        phone.stamp("media", KEY, "viewerFlags") shouldBe 3000
        phone.exec("INSERT INTO media_category(name, `order`, flags) VALUES ('Airing', 0, 0)")
        val category = phone.sql.lastInsertRowId()
        val uuid = phone.string("SELECT sync_uuid FROM media_category WHERE id = ?", category)
        uuid.length shouldBe 32
        listOf("name", "order", "flags").forEach { phone.stamp("category", uuid, it) shouldBe 3000 }
        phone.exec("INSERT INTO media_categories(media_id, category_id) VALUES (?, ?)", id, category)
        phone.stamp("media", KEY, "categories") shouldBe 3000
        phone.at(4000)
        phone.exec("UPDATE media_category SET name = 'Now'")
        phone.stamp("category", uuid, "name") shouldBe 4000
        phone.exec(
            "INSERT INTO media_track(media_id, tracker_id, remote_id, title, remote_url, last_episode_seen) " +
                "VALUES (?, 2, 555, 'Show', 'u', 4)",
            id,
        )
        val track = "$KEY\n2"
        listOf("link", "status", "score", "progress", "dates", "deleted").forEach {
            phone.stamp("track", track, it) shouldBe
                4000
        }
        phone.at(5000)
        phone.exec("UPDATE media_track SET start_date = 77")
        phone.stamp("track", track, "dates") shouldBe 5000
        phone.exec("DELETE FROM media_track")
        phone.stamp("track", track, "deleted") shouldBe 5000
        phone.watch("/a/1/e/1", 0, 0, 10, 5000)
        phone.at(6000)
        phone.exec("DELETE FROM media_history")
        phone.stamp("episode", "$KEY\n/a/1/e/1", "historyCleared") shouldBe 6000
        phone.exec("UPDATE media SET favorite = 0")
        phone.stamp("media", KEY, "favorite") shouldBe 6000
        phone.exec("DELETE FROM media_category")
        phone.stamp("category", uuid, "deleted") shouldBe 6000
    }

    @Test
    fun `nothing is recorded while suppressed`() = runTest {
        val phone = device("P", "iPhone")
        phone.exec("UPDATE media_sync_flags SET suppress = 1")
        phone.at(1000)
        phone.addShow("/a/1", 1, true)
        phone.exec("UPDATE media_episode SET seen = 1")
        phone.exec("INSERT INTO media_category(name, `order`, flags) VALUES ('Airing', 0, 0)")
        phone.long("SELECT COUNT(*) FROM media_sync_changes") shouldBe 0
        phone.long("SELECT COUNT(*) FROM media_category WHERE sync_uuid IS NULL") shouldBe 0
    }

    @Test
    fun `snapshot of a seeded database`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        phone.addShow("/a/1", 2, true)
        phone.addShow("/a/2", 1, false)
        phone.at(2000)
        phone.watch("/a/1/e/1", 751_000, 1_440_000, 600_000, 2000)
        val snapshot = phone.store.snapshot(phone.position)
        snapshot.media.map { it.key.url } shouldBe listOf("/a/1")
        val entry = snapshot.media[0]
        entry.library shouldBe Stamped(yorin.sync.SyncLibraryState(true, 1000), 1000)
        entry.episodes.map { it.url } shouldBe listOf("/a/1/e/1")
        val episode = entry.episodes[0]
        episode.position shouldBe Stamped(751_000L, 2000)
        episode.positionDevice shouldBe phone.position
        episode.durationMs shouldBe 1_440_000
        episode.lastSeen shouldBe 2000
        episode.watchMs shouldBe 600_000
    }

    @Test
    fun `an iOS media file lands in an empty database and is republished the same`() = runTest {
        val file = MediaSyncFile.decode(fixture("ios-media.json"))
        val mac = device("MAC", "MacBook Pro")
        val result = mac.store.apply(listOf(file.snapshot), mac.position)
        result.report.mediaAdded shouldBe 1

        val id = mac.long("SELECT id FROM media WHERE url = '/watch/frieren'")
        mac.long("SELECT kind FROM media WHERE id = ?", id) shouldBe 1
        mac.string("SELECT external_id FROM media_external_id WHERE provider = 'imdb'") shouldBe "tt22248376"
        mac.string("SELECT name FROM media_category") shouldBe "Airing"
        mac.long("SELECT start_date FROM media_track") shouldBe 1_764_400_000_000
        // Episode 6's history was cleared after it was watched: none here
        mac.long("SELECT COUNT(*) FROM media_history") shouldBe 1
        mac.long("SELECT seen FROM media_episode WHERE url = '/watch/frieren/ep-6'") shouldBe 1

        val hint = mediaPositionHint(mac.store.positionRow(id), "MAC")!!
        hint.label shouldBe "Continue at 12:31 · iPad"
        hint.position shouldBe 751_000
        hint.episodeNumber shouldBe 5.0

        // As an iPad taking the same file in would publish it: the cleared episode keeps no `h`
        val merged = SyncMerge.mergeMedia(listOf(file.snapshot)).snapshot
        val expected = merged.copy(
            media = merged.media.map { m ->
                m.copy(episodes = m.episodes.map { if (it.url.endsWith("ep-6")) it.copy(lastSeen = 0) else it })
            },
        )
        mac.store.snapshot(mac.position) shouldBe expected
        mac.store.apply(listOf(file.snapshot), mac.position).report.total shouldBe 0
        mac.store.snapshot(mac.position) shouldBe expected
    }

    @Test
    fun `library and watch state reach another device`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        val id = phone.addShow("/a/1", 3, true)
        phone.exec("INSERT INTO media_external_id(media_id, provider, external_id) VALUES (?, 'mal', '21')", id)
        phone.at(2000)
        phone.watch("/a/1/e/1", 1_400_000, 1_440_000, 600_000, 2000)
        phone.exec("UPDATE media_episode SET seen = 1 WHERE url = '/a/1/e/1'")
        phone.at(2100)
        phone.watch("/a/1/e/2", 751_000, 1_440_000, 300_000, 2100)
        tablet.syncWith(phone).mediaAdded shouldBe 1
        val tabletId = tablet.mediaId("/a/1")!!
        tablet.long("SELECT favorite FROM media WHERE id = ?", tabletId) shouldBe 1
        tablet.string("SELECT external_id FROM media_external_id WHERE provider = 'mal'") shouldBe "21"
        tablet.long("SELECT seen FROM media_episode WHERE url = '/a/1/e/1'") shouldBe 1
        tablet.long("SELECT duration_ms FROM media_episode WHERE url = '/a/1/e/2'") shouldBe 1_440_000
        val hint = mediaPositionHint(tablet.store.positionRow(tabletId), "T")!!
        hint.position shouldBe 751_000
        hint.deviceId shouldBe "P"
        mediaPositionHint(phone.store.positionRow(id), "P").shouldBeNull()
    }

    @Test
    fun `a later lower position wins`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addShow("/a/1", 3, true)
        tablet.syncWith(phone)
        phone.at(2000)
        phone.watch("/a/1/e/1", 1_200_000, 1_440_000, 0, 2000)
        tablet.syncWith(phone)
        tablet.at(3000)
        tablet.watch("/a/1/e/1", 60_000, 1_440_000, 0, 3000)
        phone.syncWith(tablet)
        phone.long("SELECT position_ms FROM media_episode WHERE url = '/a/1/e/1'") shouldBe 60_000
        val hint = mediaPositionHint(phone.store.positionRow(phone.mediaId("/a/1")!!), "P")
        hint!!.deviceName shouldBe "iPad"
        tablet.syncWith(phone)
        tablet.long("SELECT position_ms FROM media_episode WHERE url = '/a/1/e/1'") shouldBe 60_000
    }

    @Test
    fun `seen from any device lands and an explicit unseen travels`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addShow("/a/1", 3, true)
        tablet.at(1000)
        tablet.addShow("/a/1", 3, false)
        tablet.syncWith(phone)
        phone.at(2000)
        phone.exec("UPDATE media_episode SET seen = 1 WHERE url = '/a/1/e/2'")
        tablet.at(2500)
        tablet.exec("UPDATE media_episode SET seen = 1 WHERE url = '/a/1/e/3'")
        tablet.syncWith(phone)
        phone.syncWith(tablet)
        for (d in listOf(phone, tablet)) {
            d.long("SELECT seen FROM media_episode WHERE url = '/a/1/e/2'") shouldBe 1
            d.long("SELECT seen FROM media_episode WHERE url = '/a/1/e/3'") shouldBe 1
        }
        tablet.at(4000)
        tablet.exec("UPDATE media_episode SET seen = 0 WHERE url = '/a/1/e/2'")
        phone.syncWith(tablet)
        phone.long("SELECT seen FROM media_episode WHERE url = '/a/1/e/2'") shouldBe 0
    }

    @Test
    fun `applying does not echo as local changes`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addShow("/a/1", 3, true)
        phone.at(2000)
        phone.watch("/a/1/e/1", 5000, 10_000, 0, 2000)
        tablet.at(9000)
        tablet.syncWith(phone)
        val max = tablet.long("SELECT MAX(updated_at) FROM media_sync_changes")
        (max in 1..8999) shouldBe true
        tablet.syncWith(phone).total shouldBe 0
        val ours = phone.store.snapshot(phone.position)
        val theirs = tablet.store.snapshot(tablet.position)
        theirs.media[0].episodes shouldBe ours.media[0].episodes
        theirs.media[0].library shouldBe ours.media[0].library
    }

    @Test
    fun `removals tombstones and categories travel`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        val id = phone.addShow("/a/1", 3, true)
        phone.exec("INSERT INTO media_category(name, `order`, flags) VALUES ('Airing', 0, 0)")
        val category = phone.sql.lastInsertRowId()
        phone.exec("INSERT INTO media_categories(media_id, category_id) VALUES (?, ?)", id, category)
        phone.exec(
            "INSERT INTO media_track(media_id, tracker_id, remote_id, title, remote_url, last_episode_seen) " +
                "VALUES (?, 2, 555, 'Show', 'u', 4)",
            id,
        )
        tablet.syncWith(phone)
        val tabletId = tablet.mediaId("/a/1")!!
        tablet.string("SELECT name FROM media_category") shouldBe "Airing"
        tablet.long("SELECT COUNT(*) FROM media_categories WHERE media_id = ?", tabletId) shouldBe 1
        tablet.sql.queryOne("SELECT last_episode_seen FROM media_track") { it.double(0) } shouldBe 4.0

        phone.at(3000)
        phone.exec("UPDATE media SET favorite = 0")
        phone.exec("DELETE FROM media_track")
        tablet.syncWith(phone)
        tablet.long("SELECT favorite FROM media WHERE id = ?", tabletId) shouldBe 0
        tablet.long("SELECT COUNT(*) FROM media_track") shouldBe 0
        // The tablet's older copy brings neither back
        phone.syncWith(tablet)
        phone.long("SELECT favorite FROM media") shouldBe 0
        phone.long("SELECT COUNT(*) FROM media_track") shouldBe 0
    }

    @Test
    fun `history clearing is a tombstone and a later history time is not moved back`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addShow("/a/1", 1, true)
        phone.watch("/a/1/e/1", 9000, 10_000, 9000, 1000)
        tablet.syncWith(phone)
        tablet.long("SELECT COUNT(*) FROM media_history") shouldBe 1
        phone.at(2000)
        phone.exec("DELETE FROM media_history")
        tablet.syncWith(phone)
        tablet.long("SELECT COUNT(*) FROM media_history") shouldBe 0
        phone.syncWith(tablet)
        phone.long("SELECT COUNT(*) FROM media_history") shouldBe 0
        // Watching again after the clearing brings history back, later times win
        tablet.at(3000)
        tablet.watch("/a/1/e/1", 1000, 10_000, 1000, 3000)
        phone.syncWith(tablet)
        phone.long("SELECT last_seen FROM media_history") shouldBe 3000
        phone.watch("/a/1/e/1", 1000, 10_000, 1000, 5000)
        phone.syncWith(tablet)
        phone.long("SELECT last_seen FROM media_history") shouldBe 5000
    }

    @Test
    fun `same name media categories merge into one`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.exec("INSERT INTO media_category(name, `order`, flags) VALUES ('Airing', 0, 0)")
        tablet.at(1500)
        tablet.exec("INSERT INTO media_category(name, `order`, flags) VALUES ('airing', 0, 0)")
        tablet.syncWith(phone)
        phone.syncWith(tablet)
        tablet.long("SELECT COUNT(*) FROM media_category") shouldBe 1
        phone.string("SELECT sync_uuid FROM media_category") shouldBe
            tablet.string("SELECT sync_uuid FROM media_category")
    }
}
