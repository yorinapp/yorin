package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import yorin.sync.FileSyncDir
import yorin.sync.MangaApplyResult
import yorin.sync.MediaApplyResult
import yorin.sync.MediaSyncApplyReport
import yorin.sync.MediaSyncSnapshot
import yorin.sync.NovelApplyResult
import yorin.sync.NovelLocator
import yorin.sync.NovelSyncApplyReport
import yorin.sync.NovelSyncChapter
import yorin.sync.NovelSyncChapterInfo
import yorin.sync.NovelSyncEntry
import yorin.sync.NovelSyncKey
import yorin.sync.NovelSyncSnapshot
import yorin.sync.Stamped
import yorin.sync.SyncApplyReport
import yorin.sync.SyncInstall
import yorin.sync.SyncLibraryState
import yorin.sync.SyncLocalStore
import yorin.sync.SyncPositionDevice
import yorin.sync.SyncSnapshot
import yorin.sync.SyncSql
import yorin.sync.novelPositionHint
import yorin.sync.runFolderSync
import java.nio.file.Files
import java.util.Properties

private const val SOURCE = 3_635_821_895_227_388_696L
private const val URL = "/novel/the-quiet-tower/"
private const val KEY = "$SOURCE\n$URL"

/** A device: its own in-memory novel database and a hand-set clock (iOS `MediaSyncDevice`). */
private class Device(val id: String, val name: String) {
    val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY, Properties().apply { put("foreign_keys", "true") })
    val sql = SyncSql(driver)
    val store = NovelSyncDatabase(NovelSqlDriver(driver))
    val position get() = SyncPositionDevice(id, name)

    suspend fun at(time: Long) {
        sql.execute(
            "INSERT INTO sync_flags(id, suppress, clock) VALUES (1, 0, ?) " +
                "ON CONFLICT(id) DO UPDATE SET clock = excluded.clock",
            time,
        )
    }

    suspend fun exec(statement: String, vararg args: Any?) = sql.execute(statement, *args)

    suspend fun long(query: String, vararg args: Any?): Long = sql.queryOne(query, *args) { it.long(0) }!!

    suspend fun string(query: String, vararg args: Any?): String = sql.queryOne(query, *args) { it.string(0) }!!

    suspend fun stringOrNull(query: String, vararg args: Any?): String? =
        sql.query(query, *args) { it.stringOrNull(0) }.firstOrNull()

    suspend fun stamp(entity: String, key: String, field: String): Long? = sql.queryOne(
        "SELECT updated_at FROM novel_sync_changes WHERE entity = ? AND key = ? AND field = ?",
        entity,
        key,
        field,
    ) { it.long(0) }

    /** A light novel from the fake source with chapters `<url>c/<n>`, in the library unless [favorite] is false. */
    suspend fun addNovel(url: String, chapters: Int, favorite: Boolean): Long {
        exec("INSERT INTO novel(source_id, url, title, kind) VALUES (?, ?, ?, 1)", SOURCE, url, "Novel $url")
        val id = sql.lastInsertRowId()
        for (n in 1..chapters) {
            exec(
                "INSERT INTO novel_chapter(novel_id, url, name, number, source_order) VALUES (?, ?, ?, ?, ?)",
                id,
                "${url}c/$n",
                "Chapter $n",
                n.toDouble(),
                n - 1,
            )
        }
        if (favorite) exec("UPDATE novel SET favorite = 1, date_added = 1000 WHERE _id = ?", id)
        return id
    }

    suspend fun readTo(chapterUrl: String, locator: String, progress: Double, at: Long) {
        exec(
            "UPDATE novel_chapter SET locator = ?, progress = ?, last_read = ? WHERE url = ?",
            locator,
            progress,
            at,
            chapterUrl,
        )
        exec(
            """
            INSERT INTO novel_history(chapter_id, last_read, read_duration_ms)
            SELECT _id, ?, 60000 FROM novel_chapter WHERE url = ?
            ON CONFLICT(chapter_id) DO UPDATE SET last_read = excluded.last_read
            """.trimIndent(),
            at,
            chapterUrl,
        )
    }

    suspend fun syncWith(vararg others: Device): NovelSyncApplyReport {
        val snapshots = others.map { it.store.snapshot(it.position) }
        return store.apply(snapshots, position).report
    }
}

private suspend fun device(id: String, name: String) = Device(id, name).also {
    NovelDatabaseSchema.awaitCreate(it.driver)
}

/** The novels half of the app's store, with empty manga and media (those have their own tests). */
private class NovelsOnlyStore(private val novels: NovelSyncDatabase) : SyncLocalStore {
    override suspend fun mangaSnapshot(device: SyncPositionDevice?) = SyncSnapshot()

    override suspend fun applyManga(remotes: List<SyncSnapshot>, device: SyncPositionDevice?) =
        MangaApplyResult(SyncApplyReport(), SyncSnapshot())

    override suspend fun mediaSnapshot(device: SyncPositionDevice?) = MediaSyncSnapshot()

    override suspend fun applyMedia(remotes: List<MediaSyncSnapshot>, device: SyncPositionDevice?) =
        MediaApplyResult(MediaSyncApplyReport(), MediaSyncSnapshot())

    override suspend fun novelSnapshot(device: SyncPositionDevice?) = novels.snapshot(device)

    override suspend fun applyNovels(remotes: List<NovelSyncSnapshot>, device: SyncPositionDevice?): NovelApplyResult =
        novels.apply(remotes, device)
}

class NovelSyncDatabaseTest {

    @Test
    fun `write paths record when fields changed`() = runTest {
        val phone = device("P", "iPhone")
        phone.at(1000)
        val id = phone.addNovel(URL, 2, true)
        phone.stamp("novel", KEY, "favorite") shouldBe 1000
        phone.at(2000)
        phone.exec("UPDATE novel_chapter SET read = 1 WHERE url = '${URL}c/1'")
        phone.stamp("chapter", "$KEY\n${URL}c/1", "read") shouldBe 2000
        phone.readTo("${URL}c/2", "{\"o\":3}", 0.5, 2000)
        phone.stamp("chapter", "$KEY\n${URL}c/2", "locator") shouldBe 2000
        phone.at(3000)
        phone.exec("UPDATE novel SET chapter_flags = 4, viewer_flags = 1")
        phone.stamp("novel", KEY, "chapterFlags") shouldBe 3000
        phone.stamp("novel", KEY, "viewerFlags") shouldBe 3000
        phone.exec("INSERT INTO novel_category(name, sort) VALUES ('Reading', 0)")
        val category = phone.sql.lastInsertRowId()
        val uuid = phone.string("SELECT sync_uuid FROM novel_category WHERE _id = ?", category)
        listOf("name", "order", "flags").forEach { phone.stamp("category", uuid, it) shouldBe 3000 }
        phone.exec("INSERT INTO novel_categories(novel_id, category_id) VALUES (?, ?)", id, category)
        phone.stamp("novel", KEY, "categories") shouldBe 3000
        phone.at(4000)
        phone.exec(
            "INSERT INTO novel_track(novel_id, tracker_id, remote_id, title, remote_url, last_chapter_read) " +
                "VALUES (?, 7702, 555, 'Quiet', 'u', 4)",
            id,
        )
        val track = "$KEY\n7702"
        listOf("link", "status", "score", "progress", "dates", "deleted").forEach {
            phone.stamp("track", track, it) shouldBe 4000
        }
        phone.at(5000)
        phone.exec("DELETE FROM novel_track")
        phone.stamp("track", track, "deleted") shouldBe 5000
        phone.exec("DELETE FROM novel_category")
        phone.stamp("category", uuid, "deleted") shouldBe 5000
    }

    @Test
    fun `library and reading state reach another device`() = runTest {
        val phone = device("P", "iPhone")
        val mac = device("M", "Mac")
        phone.at(1000)
        val id = phone.addNovel(URL, 3, true)
        phone.exec("INSERT INTO novel_external_id(novel_id, provider, value) VALUES (?, 'anilist', '100001')", id)
        phone.exec("INSERT INTO novel_category(name, sort) VALUES ('Reading', 0)")
        phone.exec("INSERT INTO novel_categories(novel_id, category_id) SELECT ?, _id FROM novel_category", id)
        phone.at(2000)
        phone.exec("UPDATE novel_chapter SET read = 1 WHERE url = '${URL}c/1'")
        phone.readTo("${URL}c/2", "{\"o\":42}", 0.4213, 2000)

        val report = mac.syncWith(phone)
        report.novelsAdded shouldBe 1
        val macId = mac.long("SELECT _id FROM novel WHERE url = ?", URL)
        mac.long("SELECT favorite FROM novel WHERE _id = ?", macId) shouldBe 1
        mac.long("SELECT kind FROM novel WHERE _id = ?", macId) shouldBe 1
        mac.string("SELECT value FROM novel_external_id WHERE provider = 'anilist'") shouldBe "100001"
        mac.string("SELECT name FROM novel_category") shouldBe "Reading"
        mac.long("SELECT COUNT(*) FROM novel_categories") shouldBe 1
        mac.long("SELECT read FROM novel_chapter WHERE url = '${URL}c/1'") shouldBe 1
        mac.string("SELECT locator FROM novel_chapter WHERE url = '${URL}c/2'") shouldBe "{\"o\":42}"
        mac.long("SELECT COUNT(*) FROM novel_history") shouldBe 1
        val hint = novelPositionHint(mac.store.positionRow(macId), "M")!!
        hint.label shouldBe "Continue on iPhone · Ch. 2"
        hint.position shouldBe 421L
        hint.deviceId shouldBe "P"
        // On the phone itself the position is its own
        novelPositionHint(phone.store.positionRow(id), "P").shouldBeNull()
        // Applying again changes nothing
        mac.syncWith(phone).total shouldBe 0
    }

    @Test
    fun `a later lower locator wins on the other device`() = runTest {
        val phone = device("P", "iPhone")
        val mac = device("M", "Mac")
        phone.at(1000)
        val id = phone.addNovel(URL, 2, true)
        mac.syncWith(phone)
        phone.at(2000)
        phone.readTo("${URL}c/1", "far", 0.9, 2000)
        mac.syncWith(phone)
        mac.at(3000)
        mac.readTo("${URL}c/1", "start", 0.0, 3000)
        phone.syncWith(mac)
        phone.string("SELECT locator FROM novel_chapter WHERE url = '${URL}c/1'") shouldBe "start"
        // Progress 0 with a locator is still a position set on the other device
        novelPositionHint(phone.store.positionRow(id), "P")!!.deviceName shouldBe "Mac"
    }

    @Test
    fun `removing from the library travels and a local book keeps its hash`() = runTest {
        val phone = device("P", "iPhone")
        val mac = device("M", "Mac")
        phone.at(1000)
        val sha = "00112233445566778899aabbccddeeff00112233445566778899aabbccddeeff"
        phone.exec(
            "INSERT INTO novel(source_id, url, title, kind, favorite, date_added, file_path, file_sha256) " +
                "VALUES (7561669353597394509, ?, 'A Book', 2, 1, 1000, '/storage/book.epub', ?)",
            "sha256:$sha",
            sha,
        )
        mac.syncWith(phone)
        mac.stringOrNull("SELECT file_path FROM novel").shouldBeNull()
        mac.string("SELECT file_sha256 FROM novel") shouldBe sha
        phone.at(2000)
        phone.exec("UPDATE novel SET favorite = 0")
        mac.syncWith(phone).novelsChanged shouldBe 1
        mac.long("SELECT favorite FROM novel") shouldBe 0
    }

    @Test
    fun `chapter details create missing chapters`() = runTest {
        val remote = NovelSyncSnapshot(
            novels = listOf(
                NovelSyncEntry(
                    NovelSyncKey(SOURCE, URL),
                    title = "Remote",
                    library = Stamped(SyncLibraryState(true, 5), 100),
                    chapters = listOf(
                        NovelSyncChapter(
                            "/c/9",
                            info = NovelSyncChapterInfo("Chapter 9", 9.0, "Volume 2", 7),
                            locator = Stamped(NovelLocator("loc", 0.5), 100),
                            locatorDevice = SyncPositionDevice("P", "iPhone"),
                        ),
                    ),
                ),
            ),
        )
        val mac = device("M", "Mac")
        val first = mac.store.apply(listOf(remote), mac.position)
        first.report.novelsAdded shouldBe 1
        first.report.chaptersChanged shouldBe 1
        mac.sql.queryOne("SELECT volume FROM novel_chapter") { it.double(0) } shouldBe 2.0
        mac.string("SELECT name FROM novel_chapter") shouldBe "Chapter 9"
        first.snapshot.novels[0].chapters[0].locator.value.locator shouldBe "loc"
        // Applying again changes nothing
        mac.store.apply(listOf(remote), mac.position).report.total shouldBe 0
    }

    @Test
    fun `installs exchange novels through their own files`() = runTest {
        val root = Files.createTempDirectory("yorin-novel-sync").toFile()
        try {
            val dir = FileSyncDir(root)
            val phone = device("AAA", "iPhone")
            val mac = device("BBB", "Mac")
            phone.addNovel(URL, 2, true)
            phone.at(5000)
            phone.readTo("${URL}c/1", "{\"o\":1}", 0.3, 5000)
            val install = { id: String, name: String -> SyncInstall(id, name, "Yorin", "Pixel", "0.0.1") }
            runFolderSync(dir, NovelsOnlyStore(phone.store), install("AAA", "iPhone"), 10_000, novels = true)
                .wroteNovels shouldBe true
            val second = runFolderSync(dir, NovelsOnlyStore(mac.store), install("BBB", "Mac"), 10_000, novels = true)
            second.novels.novelsAdded shouldBe 1
            second.wroteNovels shouldBe true
            second.changedLocal shouldBe true
            mac.string("SELECT locator FROM novel_chapter WHERE url = '${URL}c/1'") shouldBe "{\"o\":1}"
            root.resolve("Shiori Sync/novels").list()!!.sorted() shouldBe listOf("AAA.json.gz", "BBB.json.gz")
            // Nothing changed: no rewrite until the heartbeat
            runFolderSync(dir, NovelsOnlyStore(mac.store), install("BBB", "Mac"), 70_000, novels = true)
                .wroteNovels shouldBe false
        } finally {
            root.deleteRecursively()
        }
    }
}
