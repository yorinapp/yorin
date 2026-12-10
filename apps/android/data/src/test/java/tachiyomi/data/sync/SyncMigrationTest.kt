package tachiyomi.data.sync

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.async.coroutines.awaitMigrate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import tachiyomi.data.Database
import yorin.sync.SyncSql

class SyncMigrationTest {

    @Test
    fun `migration 20 adds what a new database has`() = runTest {
        val fresh = SyncSql(JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY).also { Database.Schema.awaitCreate(it) })
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        Database.Schema.awaitCreate(driver)
        val sql = SyncSql(driver)

        // Back to version 20 (before 20.sqm): no change tracking and no category identity, with a category already there
        sql.query("SELECT name FROM sqlite_master WHERE type = 'trigger' AND name LIKE 'sync\\_%' ESCAPE '\\'") {
            it.string(0)
        }
            .forEach { sql.execute("DROP TRIGGER $it") }
        listOf("sync_changes", "sync_flags", "sync_position_devices").forEach { sql.execute("DROP TABLE $it") }
        sql.execute("DROP INDEX category_sync_uuid_index")
        sql.execute("ALTER TABLE category DROP COLUMN sync_uuid")
        sql.execute("INSERT INTO category(name, `order`, flags) VALUES ('Reading', 0, 0)")

        Database.Schema.awaitMigrate(driver, 20, 21)

        val names = "SELECT type || ' ' || name FROM sqlite_master " +
            "WHERE name LIKE 'sync%' OR name LIKE 'category_sync%' ORDER BY 1"
        sql.query(names) { it.string(0) } shouldBe fresh.query(names) { it.string(0) }
        sql.query("SELECT name, sync_uuid IS NULL FROM category ORDER BY id") { it.string(0) to it.bool(1) } shouldBe
            listOf("" to true, "Reading" to false)
        sql.query("SELECT suppress, clock IS NULL FROM sync_flags") { it.long(0) to it.bool(1) } shouldBe
            listOf(0L to true)
    }
}
