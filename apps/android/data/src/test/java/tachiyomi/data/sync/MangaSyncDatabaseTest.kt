package tachiyomi.data.sync

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import tachiyomi.data.Database
import yorin.sync.Stamped
import yorin.sync.SyncApplyReport
import yorin.sync.SyncFile
import yorin.sync.SyncMerge
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSql
import yorin.sync.mangaPositionHint
import java.io.File
import java.util.Properties

private fun fixture(name: String): ByteArray = File(System.getProperty("yorin.sync.fixtures"), name).readBytes()

/** A device: its own in-memory library database and a hand-set clock (iOS `SyncTestDevice`). */
private class Device(val id: String, val name: String) {
    val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY, Properties().apply { put("foreign_keys", "true") })
    val sql = SyncSql(driver)
    val store = MangaSyncDatabase(driver)
    val position get() = SyncPositionDevice(id, name)

    suspend fun at(time: Long) {
        sql.execute("UPDATE sync_flags SET clock = ?", time)
    }

    suspend fun exec(statement: String, vararg args: Any?) = sql.execute(statement, *args)

    suspend fun long(query: String, vararg args: Any?): Long = sql.queryOne(query, *args) { it.long(0) }!!

    suspend fun string(query: String, vararg args: Any?): String = sql.queryOne(query, *args) { it.string(0) }!!

    suspend fun stamp(entity: String, key: String, field: String): Long? = sql.queryOne(
        "SELECT updated_at FROM sync_changes WHERE entity = ? AND key = ? AND field = ?",
        entity,
        key,
        field,
    ) { it.long(0) }

    /** A manga from source 7 with chapters `<url>/c/<n>`, in the library unless [favorite] is false. */
    suspend fun addManga(url: String, chapters: Int, favorite: Boolean): Long {
        exec(
            """
            INSERT INTO manga(source_id, remote_url, remote_title, remote_status, remote_update_strategy, remote_memo,
                user_favorite_at, user_notes, user_reader_flags, user_chapter_flags, state_chapter_fetch_interval,
                state_initialized)
            VALUES (7, ?, ?, 0, 0, X'7B7D', NULL, '', 0, 0, 0, 1)
            """.trimIndent(),
            url,
            "Manga $url",
        )
        val id = sql.lastInsertRowId()
        for (n in chapters downTo 1) {
            exec(
                """
                INSERT INTO chapter(manga_id, remote_url, remote_name, remote_chapter_number, remote_order,
                    remote_memo, user_read, user_bookmark, user_last_page_read, state_date_fetch)
                VALUES (?, ?, ?, ?, ?, X'7B7D', 0, 0, 0, 0)
                """.trimIndent(),
                id,
                "$url/c/$n",
                "Ch. $n",
                n.toDouble(),
                chapters - n,
            )
        }
        if (favorite) exec("UPDATE manga SET user_favorite_at = 1 WHERE id = ?", id)
        return id
    }

    suspend fun mangaId(url: String): Long? = sql.queryOne(
        "SELECT id FROM manga WHERE source_id = 7 AND remote_url = ?",
        url,
    ) {
        it.long(0)
    }

    suspend fun favorite(url: String): Boolean? =
        sql.queryOne("SELECT user_favorite_at IS NOT NULL FROM manga WHERE source_id = 7 AND remote_url = ?", url) {
            it.bool(0)
        }

    suspend fun chapterRead(url: String): Boolean? =
        sql.queryOne("SELECT user_read FROM chapter WHERE remote_url = ?", url) { it.bool(0) }

    suspend fun syncWith(vararg others: Device): SyncApplyReport {
        val snapshots = others.map { it.store.snapshot(it.position) }
        return store.apply(snapshots, position).report
    }
}

private suspend fun device(id: String, name: String) = Device(id, name).also { Database.Schema.awaitCreate(it.driver) }

private const val KEY = "7\n/m/1"
private const val CH1 = "7\n/m/1\n/m/1/c/1"

class MangaSyncDatabaseTest {

    @Test
    fun `write paths record when fields changed`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        val id = phone.addManga("/m/1", 3, true)
        phone.stamp("manga", KEY, "favorite") shouldBe 1000
        phone.at(2000)
        phone.exec("UPDATE chapter SET user_read = 1 WHERE remote_url = '/m/1/c/1'")
        phone.stamp("chapter", CH1, "read") shouldBe 2000
        phone.stamp("chapter", CH1, "bookmark").shouldBeNull()
        phone.at(3000)
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")
        val category = phone.sql.lastInsertRowId()
        val uuid = phone.string("SELECT sync_uuid FROM category WHERE id = ?", category)
        uuid.length shouldBe 32
        phone.stamp("category", uuid, "name") shouldBe 3000
        phone.stamp("category", uuid, "order") shouldBe 3000
        phone.stamp("category", uuid, "flags") shouldBe 3000
        phone.exec("INSERT INTO manga_category(manga_id, category_id) VALUES (?, ?)", id, category)
        phone.stamp("manga", KEY, "categories") shouldBe 3000

        phone.at(4000)
        phone.exec("UPDATE manga SET user_reader_flags = 3, user_chapter_flags = 5")
        phone.stamp("manga", KEY, "viewer") shouldBe 4000
        phone.stamp("manga", KEY, "chapterFlags") shouldBe 4000
        phone.exec("INSERT INTO excluded_scanlator(manga_id, scanlator) VALUES (?, 'Bad')", id)
        phone.stamp("manga", KEY, "scanlators") shouldBe 4000
        phone.exec("UPDATE category SET name = 'Now', `order` = 4, flags = 2 WHERE id = ?", category)
        phone.stamp("category", uuid, "name") shouldBe 4000
        phone.stamp("category", uuid, "flags") shouldBe 4000

        phone.at(5000)
        phone.exec(
            "INSERT INTO manga_track(manga_id, tracker_id, remote_id, remote_url, title, last_chapter_read, " +
                "total_chapters, status, score) VALUES (?, 2, 55, 'u', 'T', 4, 10, 1, 8)",
            id,
        )
        val track = "$KEY\n2"
        listOf("link", "status", "score", "progress", "deleted").forEach {
            phone.stamp("track", track, it) shouldBe 5000
        }
        phone.at(6000)
        phone.exec("UPDATE manga_track SET score = 9")
        phone.stamp("track", track, "score") shouldBe 6000
        phone.stamp("track", track, "status") shouldBe 5000
        phone.exec("DELETE FROM manga_track")
        phone.stamp("track", track, "deleted") shouldBe 6000

        // Removing a history entry is first read_at = NULL, and the row is deleted later
        phone.exec(
            "INSERT INTO history(manga_id, chapter_id, read_at, read_duration) " +
                "SELECT manga_id, id, 10, 20 FROM chapter WHERE remote_url = '/m/1/c/1'",
        )
        phone.stamp("chapter", CH1, "historyCleared").shouldBeNull()
        phone.at(7000)
        phone.exec("UPDATE history SET read_at = NULL")
        phone.stamp("chapter", CH1, "historyCleared") shouldBe 7000
        phone.at(8000)
        phone.exec("DELETE FROM history")
        phone.stamp("chapter", CH1, "historyCleared") shouldBe 7000

        // A removal from the library is the favorite stamp
        phone.at(9000)
        phone.exec("UPDATE manga SET user_favorite_at = NULL")
        phone.stamp("manga", KEY, "favorite") shouldBe 9000
        phone.exec("DELETE FROM category WHERE id = ?", category)
        phone.stamp("category", uuid, "deleted") shouldBe 9000
    }

    @Test
    fun `nothing is recorded while suppressed and the system category has no identity`() = runTest {
        val phone = device("P", "iPhone")
        phone.long("SELECT COUNT(*) FROM category WHERE sync_uuid IS NULL") shouldBe 1
        phone.exec("UPDATE sync_flags SET suppress = 1")
        phone.at(1000)
        phone.addManga("/m/1", 1, true)
        phone.exec("UPDATE chapter SET user_read = 1")
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")
        phone.long("SELECT COUNT(*) FROM sync_changes") shouldBe 0
        // Every category still gets an identity
        phone.long("SELECT COUNT(*) FROM category WHERE sync_uuid IS NULL AND id > 0") shouldBe 0
    }

    @Test
    fun `snapshot of a seeded database`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        phone.addManga("/m/1", 2, true)
        phone.addManga("/m/2", 1, false)
        phone.at(2000)
        phone.exec("UPDATE chapter SET user_read = 1, user_last_page_read = 4 WHERE remote_url = '/m/1/c/1'")
        phone.exec("UPDATE manga SET user_chapter_flags = 6 WHERE remote_url = '/m/1'")
        val snapshot = phone.store.snapshot(phone.position)
        // /m/2 is neither in the library nor read nor changed: not published
        snapshot.manga.map { it.key.url } shouldBe listOf("/m/1")
        val manga = snapshot.manga[0]
        manga.title shouldBe "Manga /m/1"
        manga.library shouldBe Stamped(yorin.sync.SyncLibraryState(true, 1), 1000)
        manga.chapterFlags shouldBe Stamped(6L, 2000)
        manga.chapters.map { it.url } shouldBe listOf("/m/1/c/1")
        val chapter = manga.chapters[0]
        chapter.read shouldBe Stamped(true, 2000)
        chapter.lastPageRead shouldBe Stamped(4L, 2000)
        chapter.lastPageDevice shouldBe phone.position
        chapter.info!!.name shouldBe "Ch. 1"
    }

    @Test
    fun `an iOS file lands in an empty database and is republished the same`() = runTest {
        val file = SyncFile.decode(fixture("ios-devices-format3.json"))
        val mac = device("MAC", "MacBook Pro")
        val result = mac.store.apply(listOf(file.snapshot), mac.position)
        result.report.mangaAdded shouldBe 1

        val id = mac.long("SELECT id FROM manga WHERE remote_url = '/manga/abc'")
        mac.string("SELECT remote_title FROM manga WHERE id = ?", id) shouldBe "Frieren"
        mac.long("SELECT state_initialized FROM manga WHERE id = ?", id) shouldBe 0
        mac.string("SELECT name FROM source") shouldBe "MangaDex"
        mac.string("SELECT scanlator FROM excluded_scanlator WHERE manga_id = ?", id) shouldBe "Bad Scans"
        mac.long("SELECT COUNT(*) FROM manga_category") shouldBe 1
        mac.sql.queryOne("SELECT score FROM manga_track") { it.double(0) } shouldBe 8.5
        mac.long("SELECT COUNT(*) FROM chapter") shouldBe 2
        mac.long("SELECT user_last_page_read FROM chapter WHERE remote_url = '/chapter/5'") shouldBe 22
        mac.long("SELECT read_duration FROM history") shouldBe 120_000
        mac.long("SELECT state_date_fetch FROM chapter WHERE remote_url = '/chapter/5.5'") shouldBe 1_764_400_005_000
        // The phone's times, not the Mac's clock
        mac.stamp("manga", "2499283573021220255\n/manga/abc", "favorite") shouldBe 1_764_300_000_000
        mac.long("SELECT MAX(updated_at) FROM sync_changes") shouldBe 1_764_400_008_000

        val hint = mangaPositionHint(mac.store.positionRow(id), "MAC")!!
        hint.label shouldBe "Continue from page 23 · iPhone"
        hint.deviceId shouldBe "AAA"
        hint.name shouldBe "Ch. 5"
        hint.updatedAtMs shouldBe 1_764_400_003_000
        mangaPositionHint(mac.store.positionRow(id), "AAA").shouldBeNull()

        // What the Mac publishes is what the phone wrote, but for what this schema has no place for
        val expected = SyncMerge.merge(listOf(file.snapshot)).snapshot.let { snapshot ->
            snapshot.copy(
                categories = snapshot.categories.map { it.copy(sort = Stamped.unset("")) },
                manga = snapshot.manga.map { it.copy(customInfo = Stamped.unset(null)) },
            )
        }
        mac.store.snapshot(mac.position) shouldBe expected
        mac.store.apply(listOf(file.snapshot), mac.position).report.total shouldBe 0
        mac.store.snapshot(mac.position) shouldBe expected
    }

    @Test
    fun `applying twice changes nothing`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addManga("/m/1", 3, true)
        phone.exec("UPDATE chapter SET user_read = 1 WHERE remote_url = '/m/1/c/2'")
        tablet.addManga("/m/1", 3, true)
        tablet.at(2000)
        tablet.exec("UPDATE chapter SET user_bookmark = 1 WHERE remote_url = '/m/1/c/3'")
        tablet.syncWith(phone).chaptersChanged shouldBe 1
        val snapshot = tablet.store.snapshot(null)
        tablet.syncWith(phone).total shouldBe 0
        tablet.store.snapshot(null) shouldBe snapshot
    }

    @Test
    fun `two stores converge and applying does not echo as local changes`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addManga("/m/1", 3, true)
        phone.at(2000)
        phone.exec("UPDATE chapter SET user_read = 1 WHERE remote_url = '/m/1/c/1'")
        tablet.at(9000)
        tablet.syncWith(phone).mangaAdded shouldBe 1
        tablet.long("SELECT MAX(updated_at) FROM sync_changes") shouldBe 2000
        phone.syncWith(tablet)
        val ours = phone.store.snapshot(phone.position)
        val theirs = tablet.store.snapshot(phone.position)
        theirs.manga[0].library shouldBe ours.manga[0].library
        theirs.manga[0].chapters.map { it.url to it.read } shouldBe ours.manga[0].chapters.map { it.url to it.read }
    }

    @Test
    fun `removals do not come back until re-added`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addManga("/m/1", 3, true)
        tablet.syncWith(phone)
        tablet.at(2000)
        tablet.exec("UPDATE manga SET user_favorite_at = NULL")
        phone.syncWith(tablet)
        phone.favorite("/m/1") shouldBe false
        tablet.syncWith(phone)
        tablet.favorite("/m/1") shouldBe false
        phone.at(3000)
        phone.exec("UPDATE manga SET user_favorite_at = 3000")
        tablet.syncWith(phone)
        tablet.favorite("/m/1") shouldBe true
    }

    @Test
    fun `manual unread after read wins`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.addManga("/m/1", 3, true)
        tablet.addManga("/m/1", 3, true)
        phone.at(1000)
        phone.exec("UPDATE chapter SET user_read = 1 WHERE remote_url = '/m/1/c/1'")
        tablet.syncWith(phone)
        tablet.chapterRead("/m/1/c/1") shouldBe true
        tablet.at(2000)
        tablet.exec("UPDATE chapter SET user_read = 0 WHERE remote_url = '/m/1/c/1'")
        phone.syncWith(tablet)
        tablet.syncWith(phone)
        phone.chapterRead("/m/1/c/1") shouldBe false
        tablet.chapterRead("/m/1/c/1") shouldBe false
    }

    @Test
    fun `a later local history time is not moved back`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.addManga("/m/1", 1, true)
        tablet.addManga("/m/1", 1, true)
        phone.exec(
            "INSERT INTO history(manga_id, chapter_id, read_at, read_duration) SELECT manga_id, id, 5000, 100 FROM chapter",
        )
        tablet.exec(
            "INSERT INTO history(manga_id, chapter_id, read_at, read_duration) SELECT manga_id, id, 9000, 50 FROM chapter",
        )
        tablet.syncWith(phone)
        // The later time stays, the longer total reading time arrives
        tablet.long("SELECT read_at FROM history") shouldBe 9000
        tablet.long("SELECT read_duration FROM history") shouldBe 100
        phone.syncWith(tablet)
        phone.long("SELECT read_at FROM history") shouldBe 9000
    }

    @Test
    fun `history clearing travels and sticks`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.addManga("/m/1", 1, true)
        phone.exec(
            "INSERT INTO history(manga_id, chapter_id, read_at, read_duration) SELECT manga_id, id, 1000, 10 FROM chapter",
        )
        tablet.syncWith(phone)
        tablet.long("SELECT COUNT(*) FROM history") shouldBe 1
        phone.at(2000)
        phone.exec("UPDATE history SET read_at = NULL")
        tablet.syncWith(phone)
        tablet.long("SELECT COUNT(*) FROM history") shouldBe 0
        phone.syncWith(tablet)
        phone.long("SELECT COUNT(*) FROM history WHERE read_at IS NOT NULL") shouldBe 0
    }

    @Test
    fun `same name categories merge into one and unique orders are kept`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Planned', 1, 0)")
        tablet.at(1500)
        tablet.exec("INSERT INTO category(name, `order`, flags) VALUES ('reading', 0, 0)")
        tablet.exec("INSERT INTO category(name, `order`, flags) VALUES ('Dropped', 1, 0)")
        tablet.syncWith(phone)
        phone.syncWith(tablet)
        val names = listOf(phone, tablet).map { d ->
            d.sql.query("SELECT sync_uuid, `order` FROM category WHERE id > 0 ORDER BY sync_uuid") {
                it.string(0) to
                    it.long(1)
            }
        }
        names[0].map { it.first } shouldBe names[1].map { it.first }
        names[0].size shouldBe 3
        // Three categories, three different orders, on each device
        names[0].map { it.second }.toSet().size shouldBe 3
        names[1].map { it.second }.toSet().size shouldBe 3
        phone.syncWith(tablet).total shouldBe 0
    }

    @Test
    fun `an alias category already here is folded into the canonical one`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('reading ', 1, 0)")
        phone.exec("INSERT INTO category(name, `order`, flags) VALUES ('Planned', 2, 0)")
        val a = phone.addManga("/m/a", 1, true)
        val b = phone.addManga("/m/b", 1, true)
        val first = phone.long("SELECT id FROM category WHERE name = 'Reading'")
        val second = phone.long("SELECT id FROM category WHERE name = 'reading '")
        phone.exec("INSERT INTO manga_category(manga_id, category_id) VALUES (?, ?)", a, first)
        phone.exec("INSERT INTO manga_category(manga_id, category_id) VALUES (?, ?)", b, second)
        phone.syncWith()
        phone.long("SELECT COUNT(*) FROM category WHERE id > 0") shouldBe 2
        val kept = phone.long("SELECT id FROM category WHERE name IN ('Reading', 'reading ')")
        phone.long("SELECT COUNT(*) FROM manga_category WHERE category_id = ?", kept) shouldBe 2
        phone.long("SELECT COUNT(DISTINCT `order`) FROM category WHERE id > 0") shouldBe 2
        phone.syncWith().total shouldBe 0
    }

    @Test
    fun `applying changes wakes the query listeners, applying nothing does not`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        tablet.at(1000)
        tablet.addManga("/m/1", 2, true)
        var woken = 0
        val listener = app.cash.sqldelight.Query.Listener { woken++ }
        phone.driver.addListener("manga", "chapter", "category", listener = listener)
        (phone.syncWith(tablet).total > 0) shouldBe true
        (woken > 0) shouldBe true
        woken = 0
        phone.syncWith(tablet).total shouldBe 0
        woken shouldBe 0
    }

    @Test
    fun `tracker removals and scanlator filters travel`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.at(1000)
        val id = phone.addManga("/m/1", 1, true)
        phone.exec(
            "INSERT INTO manga_track(manga_id, tracker_id, remote_id, remote_url, title, last_chapter_read, " +
                "total_chapters, status, score) VALUES (?, 2, 55, 'u', 'T', 4, 10, 1, 8)",
            id,
        )
        phone.exec("INSERT INTO excluded_scanlator(manga_id, scanlator) VALUES (?, 'Bad')", id)
        tablet.syncWith(phone)
        tablet.string("SELECT scanlator FROM excluded_scanlator") shouldBe "Bad"
        tablet.long("SELECT COUNT(*) FROM manga_track") shouldBe 1
        phone.at(2000)
        phone.exec("DELETE FROM manga_track")
        phone.exec("DELETE FROM excluded_scanlator")
        tablet.syncWith(phone)
        tablet.long("SELECT COUNT(*) FROM manga_track") shouldBe 0
        tablet.long("SELECT COUNT(*) FROM excluded_scanlator") shouldBe 0
        phone.syncWith(tablet)
        phone.long("SELECT COUNT(*) FROM manga_track") shouldBe 0
    }

    @Test
    fun `another devices position is remembered and passed on`() = runTest {
        val phone = device("P", "iPhone")
        val tablet = device("T", "iPad")
        phone.addManga("/m/1", 3, true)
        tablet.addManga("/m/1", 3, true)
        phone.at(1000)
        phone.exec("UPDATE chapter SET user_last_page_read = 22 WHERE remote_url = '/m/1/c/2'")
        val phoneId = phone.mangaId("/m/1")!!
        mangaPositionHint(phone.store.positionRow(phoneId), "P").shouldBeNull()
        val own = phone.store.snapshot(phone.position).manga[0].chapters.single { it.url == "/m/1/c/2" }
        own.lastPageDevice shouldBe phone.position

        tablet.syncWith(phone)
        val tabletId = tablet.mangaId("/m/1")!!
        val hint = mangaPositionHint(tablet.store.positionRow(tabletId), "T")!!
        hint.deviceName shouldBe "iPhone"
        hint.position shouldBe 22
        val republished = tablet.store.snapshot(tablet.position).manga[0].chapters.single { it.url == "/m/1/c/2" }
        republished.lastPageDevice shouldBe phone.position

        tablet.at(2000)
        tablet.exec("UPDATE chapter SET user_last_page_read = 25 WHERE remote_url = '/m/1/c/2'")
        mangaPositionHint(tablet.store.positionRow(tabletId), "T").shouldBeNull()
        phone.syncWith(tablet)
        mangaPositionHint(phone.store.positionRow(phoneId), "P")!!.label shouldBe "Continue from page 26 · iPad"
    }

    @Test
    fun `three devices converge`() = runTest {
        val a = device("A", "A")
        val b = device("B", "B")
        val c = device("C", "C")
        a.at(1000)
        a.addManga("/m/1", 3, true)
        a.exec("UPDATE chapter SET user_read = 1 WHERE remote_url = '/m/1/c/1'")
        b.syncWith(a)
        b.at(2000)
        b.exec("UPDATE chapter SET user_bookmark = 1 WHERE remote_url = '/m/1/c/2'")
        c.at(3000)
        c.exec("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")
        repeat(2) {
            a.syncWith(b, c)
            b.syncWith(a, c)
            c.syncWith(a, b)
        }
        val snapshots = listOf(a, b, c).map { it.store.snapshot(null) }
        snapshots[1] shouldBe snapshots[0]
        snapshots[2] shouldBe snapshots[0]
    }
}
