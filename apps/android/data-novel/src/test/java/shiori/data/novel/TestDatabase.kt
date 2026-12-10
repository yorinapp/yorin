package shiori.data.novel

import app.cash.sqldelight.async.coroutines.awaitCreate
import app.cash.sqldelight.driver.jdbc.sqlite.JdbcSqliteDriver
import java.util.Properties

internal suspend fun inMemoryNovelDatabase(): NovelDatabase {
    val driver = JdbcSqliteDriver(JdbcSqliteDriver.IN_MEMORY, Properties().apply { put("foreign_keys", "true") })
    NovelDatabaseSchema.awaitCreate(driver)
    return NovelDatabase(driver)
}
