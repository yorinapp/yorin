package tachiyomi.data.manga

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.async.coroutines.awaitMigrate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import tachiyomi.data.Database
import yorin.sync.SyncSql

/** `manga_pin` (`contracts/fixtures/library/README.md`): only library titles, cleared when they leave it. */
class MangaPinTest {

    private suspend fun SyncSql.addManga(url: String, favoriteAt: Long?): Long {
        execute(
            """
            INSERT INTO manga(source_id, remote_url, remote_title, remote_status, remote_update_strategy, remote_memo,
                user_favorite_at, user_notes, user_reader_flags, user_chapter_flags, state_chapter_fetch_interval,
                state_initialized)
            VALUES (7, ?, ?, 0, 0, X'7B7D', ?, '', 0, 0, 0, 1)
            """.trimIndent(),
            url,
            url,
            favoriteAt,
        )
        return lastInsertRowId()
    }

    @Test
    fun `pins follow the library`() = runTest {
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        Database.Schema.awaitCreate(driver)
        val sql = SyncSql(driver)
        val a = sql.addManga("/a", 1)
        val b = sql.addManga("/b", null)
        val c = sql.addManga("/c", 1)

        // manga_pin.sq setPin and getPins
        listOf(a, b, c).forEach {
            sql.execute(
                "INSERT INTO manga_pin(manga_id, pinned_at) SELECT id, 100 FROM manga " +
                    "WHERE id = ? AND user_favorite_at IS NOT NULL " +
                    "ON CONFLICT(manga_id) DO UPDATE SET pinned_at = excluded.pinned_at",
                it,
            )
        }
        sql.query("SELECT manga_id, pinned_at FROM manga_pin ORDER BY manga_id") { it.long(0) to it.long(1) } shouldBe
            listOf(a to 100L, c to 100L)

        sql.execute("UPDATE manga SET user_favorite_at = NULL WHERE id = ?", a)
        sql.execute("DELETE FROM manga WHERE id = ?", c)
        sql.query("SELECT manga_id FROM manga_pin") { it.long(0) } shouldBe emptyList()

        // Back in the library: not pinned again
        sql.execute("UPDATE manga SET user_favorite_at = 2 WHERE id = ?", a)
        sql.query("SELECT manga_id FROM manga_pin") { it.long(0) } shouldBe emptyList()
    }

    @Test
    fun `migration 21 adds what a new database has`() = runTest {
        val fresh = SyncSql(JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY).also { Database.Schema.awaitCreate(it) })
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        Database.Schema.awaitCreate(driver)
        val sql = SyncSql(driver)
        sql.execute("DROP TRIGGER manga_pin_unfavorite")
        sql.execute("DROP TRIGGER manga_pin_delete")
        sql.execute("DROP TABLE manga_pin")

        Database.Schema.awaitMigrate(driver, 21, 22)

        val schema = "SELECT type || ' ' || name || ' ' || coalesce(sql, '') FROM sqlite_master " +
            "WHERE name LIKE 'manga_pin%' ORDER BY 1"
        sql.query(schema) { it.string(0) } shouldBe fresh.query(schema) { it.string(0) }
        Database.Schema.version shouldBe 22L
    }
}
