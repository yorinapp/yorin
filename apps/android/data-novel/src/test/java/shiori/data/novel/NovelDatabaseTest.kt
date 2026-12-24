package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.async.coroutines.awaitMigrate
import app.cash.sqldelight.db.QueryResult
import app.cash.sqldelight.db.SqlDriver
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import io.kotest.matchers.collections.shouldContainExactlyInAnyOrder
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import java.io.File

class NovelDatabaseTest {

    @Test
    fun `a new database has every novel table`() = runTest {
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        NovelDatabaseSchema.awaitCreate(driver)

        driver.names("table") shouldContainExactlyInAnyOrder listOf(
            "novel",
            "novel_chapter",
            "novel_history",
            "novel_category",
            "novel_categories",
            "novel_external_id",
            "novel_track",
            "novel_source_repo",
            "novel_sync_changes",
            "novel_sync_position_devices",
            "sync_flags",
            "novel_annotation",
            "novel_pin",
        )
    }

    @Test
    fun `schema is at version 3`() {
        NovelDatabase.Schema.version shouldBe 3L
    }

    @Test
    fun `the pinned version 1 schema migrated to the current version equals a new database`() = runTest {
        val copy = File.createTempFile("novel", ".db").apply { deleteOnExit() }
        File("src/main/sqldelight/databases/1.db").copyTo(copy, overwrite = true)
        val migrated = JdbcSqliteDriver("jdbc:sqlite:${copy.absolutePath}")
        NovelDatabase.Schema.awaitMigrate(migrated, 1, NovelDatabase.Schema.version)

        val fresh = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        NovelDatabase.Schema.awaitCreate(fresh)

        val schema = "SELECT type || ' ' || name || ' ' || coalesce(sql, '') FROM sqlite_master " +
            "WHERE name NOT LIKE 'sqlite_%' ORDER BY type, name"
        migrated.strings(schema) shouldBe fresh.strings(schema)
    }

    @Test
    fun `columns match the iOS schema`() = runTest {
        val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY)
        NovelDatabaseSchema.awaitCreate(driver)

        driver.columns("novel") shouldBe listOf(
            "_id", "source_id", "url", "title", "author", "artist", "description", "genre", "status", "cover_url",
            "kind", "favorite", "date_added", "last_update", "initialized", "viewer_flags", "chapter_flags",
            "file_path", "file_sha256",
        )
        driver.columns("novel_chapter") shouldBe listOf(
            "_id", "novel_id", "url", "name", "number", "volume", "source_order", "date_upload", "date_fetch", "read",
            "bookmark", "locator", "progress", "last_read", "downloaded",
        )
        driver.columns("novel_track") shouldBe listOf(
            "_id", "novel_id", "tracker_id", "remote_id", "library_id", "title", "last_chapter_read",
            "total_chapters", "status", "score", "remote_url", "start_date", "finish_date", "private",
        )
        driver.columns("novel_source_repo") shouldBe listOf("_id", "url", "name", "kind", "added_at", "position")
        driver.columns("novel_annotation") shouldBe listOf(
            "_id", "novel_id", "chapter_url", "locator", "kind", "color", "text", "note", "created_at", "updated_at",
        )
    }

    private fun SqlDriver.names(type: String): List<String> =
        strings("SELECT name FROM sqlite_master WHERE type = '$type' AND name NOT LIKE 'sqlite_%'")

    private fun SqlDriver.columns(table: String): List<String> = strings("SELECT name FROM pragma_table_info('$table')")

    private fun SqlDriver.strings(sql: String): List<String> = executeQuery(
        identifier = null,
        sql = sql,
        mapper = { cursor ->
            QueryResult.Value(
                buildList {
                    while (cursor.next().value) add(cursor.getString(0)!!)
                },
            )
        },
        parameters = 0,
    ).value
}
