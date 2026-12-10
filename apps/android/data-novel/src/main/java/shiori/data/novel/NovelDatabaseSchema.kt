package shiori.data.novel

import app.cash.sqldelight.db.QueryResult
import app.cash.sqldelight.db.SqlDriver
import app.cash.sqldelight.db.SqlSchema

/**
 * [NovelDatabase.Schema] plus the sync triggers, which SQLDelight cannot compile. A trigger added later also goes into
 * a migration of its own, since [migrate] only runs what the generated schema knows.
 */
object NovelDatabaseSchema : SqlSchema<QueryResult.AsyncValue<Unit>> by NovelDatabase.Schema {

    override fun create(driver: SqlDriver): QueryResult.AsyncValue<Unit> = QueryResult.AsyncValue {
        NovelDatabase.Schema.create(driver).await()
        NOVEL_SYNC_TRIGGERS.forEach { driver.execute(null, it, 0).await() }
    }
}
