package yorin.sync

import app.cash.sqldelight.SuspendingTransacterImpl
import app.cash.sqldelight.db.QueryResult
import app.cash.sqldelight.db.SqlCursor
import app.cash.sqldelight.db.SqlDriver
import app.cash.sqldelight.db.SqlPreparedStatement

/*
 * What the manga and media stores share: SQL over a driver, the change times (`sync_changes` /
 * `media_sync_changes`, port of apps/desktop/crates/yorin-sync/src/stamps.rs and `SyncStamps` in iOS
 * SyncLocalState.swift) and the table of the other device behind a position (`SyncPositionSchema`).
 */

/** A result row; columns are read by position. */
class SqlRow internal constructor(private val cursor: SqlCursor) {
    fun long(i: Int): Long = cursor.getLong(i) ?: error("column $i is NULL")
    fun longOrNull(i: Int): Long? = cursor.getLong(i)
    fun double(i: Int): Double = cursor.getDouble(i) ?: error("column $i is NULL")
    fun string(i: Int): String = cursor.getString(i) ?: error("column $i is NULL")
    fun stringOrNull(i: Int): String? = cursor.getString(i)
    fun bool(i: Int): Boolean = long(i) != 0L
}

/**
 * Raw SQL on the app's own driver, so a transaction here is the same one the generated queries join. Values are
 * bound as `null`, `Boolean`, `Int`, `Long`, `Double` or `String`.
 */
class SyncSql(driver: SqlDriver) : SuspendingTransacterImpl(driver) {

    /**
     * A synchronous driver (JDBC) closes the cursor when the mapper returns, so rows are read right away while the
     * driver says it has them; only a driver that answers later is awaited.
     */
    suspend fun <T> query(sql: String, vararg args: Any?, map: (SqlRow) -> T): List<T> = driver.executeQuery(
        identifier = null,
        sql = sql,
        mapper = { cursor ->
            val out = ArrayList<T>()
            val row = SqlRow(cursor)
            val first = cursor.next()
            if (first is QueryResult.Value<*>) {
                var more = first.value as Boolean
                while (more) {
                    out.add(map(row))
                    more = (cursor.next() as QueryResult.Value<Boolean>).value
                }
                QueryResult.Value(out)
            } else {
                QueryResult.AsyncValue {
                    var more = first.await()
                    while (more) {
                        out.add(map(row))
                        more = cursor.next().await()
                    }
                    out
                }
            }
        },
        parameters = args.size,
        binders = binder(args),
    ).await()

    suspend fun <T : Any> queryOne(sql: String, vararg args: Any?, map: (SqlRow) -> T): T? =
        query(sql, *args, map = map).firstOrNull()

    /** The number of rows changed. */
    suspend fun execute(sql: String, vararg args: Any?): Long =
        driver.execute(null, sql, args.size, binder(args)).await()

    /**
     * Wakes the generated queries' `asFlow()` subscribers on [tables] (raw SQL here bypasses their own
     * notifications). Call it after the transaction committed.
     */
    fun notifyTables(vararg tables: String) = driver.notifyListeners(*tables)

    /** `last_insert_rowid()` of the connection that just inserted. */
    suspend fun lastInsertRowId(): Long = queryOne("SELECT last_insert_rowid()") { it.long(0) } ?: 0

    /** Everything in [body] commits together or not at all. */
    suspend fun <T> inTransaction(body: suspend SyncSql.() -> T): T = transactionWithResult { body() }

    private fun binder(args: Array<out Any?>): (SqlPreparedStatement.() -> Unit) = {
        args.forEachIndexed { i, arg ->
            when (arg) {
                null -> bindString(i, null)
                is Boolean -> bindLong(i, if (arg) 1L else 0L)
                is Int -> bindLong(i, arg.toLong())
                is Long -> bindLong(i, arg)
                is Double -> bindDouble(i, arg)
                is String -> bindString(i, arg)
                else -> error("cannot bind ${arg::class}")
            }
        }
    }
}

/** `sync_changes` by entity, key and field. */
class Stamps(private val entries: Map<String, Map<String, Map<String, Millis>>> = emptyMap()) {
    /** 0 when the field never changed. */
    fun get(entity: String, key: String, field: String): Millis = entries[entity]?.get(key)?.get(field) ?: 0

    /** Every key of [entity] with its fields. */
    fun entity(entity: String): Map<String, Map<String, Millis>> = entries[entity].orEmpty()

    /** Tracker entries removed here (a `deleted` stamp), by parent key and tracker id (`trackTombstones`). */
    fun trackTombstones(): Map<String, Map<Long, Millis>> {
        val result = HashMap<String, MutableMap<Long, Millis>>()
        for ((key, fields) in entity("track")) {
            val deleted = fields["deleted"] ?: continue
            val i = key.lastIndexOf('\n')
            if (i < 0) continue
            val id = key.substring(i + 1).toLongOrNull() ?: continue
            result.getOrPut(key.substring(0, i)) { HashMap() }[id] = deleted
        }
        return result
    }

    companion object {
        /** [table] is `sync_changes` or `media_sync_changes`. */
        suspend fun read(sql: SyncSql, table: String): Stamps {
            val map = HashMap<String, HashMap<String, HashMap<String, Millis>>>()
            sql.query("SELECT entity, key, field, updated_at FROM $table") {
                map.getOrPut(it.string(0)) { HashMap() }.getOrPut(it.string(1)) { HashMap() }[it.string(2)] = it.long(3)
            }
            return Stamps(map)
        }
    }
}

/** Category sync keys: the `sync_uuid` a category goes by on every device. */
internal fun newSyncUuid(): String = java.util.UUID.randomUUID().toString().replace("-", "")

/** [table] is `sync_position_devices` or `media_sync_position_devices`. */
suspend fun readPositions(sql: SyncSql, table: String): Map<String, PositionEntry> {
    val result = HashMap<String, PositionEntry>()
    sql.query("SELECT key, device_id, device_name, updated_at FROM $table") {
        result[it.string(0)] = PositionEntry.fromRow(it.string(1), it.string(2), it.long(3))
    }
    return result
}

/** Remembers that the position at [key] now comes from [device] (null: unknown). */
suspend fun SyncSql.recordPosition(table: String, device: SyncPositionDevice?, key: String, time: Millis) {
    execute(
        "INSERT INTO $table(key, device_id, device_name, updated_at) VALUES (?, ?, ?, ?) " +
            "ON CONFLICT(key) DO UPDATE SET device_id = excluded.device_id, device_name = excluded.device_name, " +
            "updated_at = excluded.updated_at",
        key,
        device?.id.orEmpty(),
        device?.name.orEmpty(),
        time,
    )
}

/** Records a merged change time unless this device already has it (`SyncApplier.stamp`). */
suspend fun SyncSql.stamp(
    table: String,
    local: Stamps,
    time: Millis,
    entity: String,
    key: String,
    field: String,
) {
    if (time <= 0 || time <= local.get(entity, key, field)) return
    execute(
        "INSERT INTO $table(entity, key, field, updated_at) VALUES (?, ?, ?, ?) " +
            "ON CONFLICT(entity, key, field) DO UPDATE SET updated_at = MAX(updated_at, excluded.updated_at)",
        entity,
        key,
        field,
        time,
    )
}

/**
 * While sync applies other devices' changes the triggers are off (`sync_flags.suppress`), so the changes land with
 * the other devices' times instead of "now". [table] is `sync_flags` or `media_sync_flags`.
 */
suspend fun SyncSql.setSuppressed(table: String, on: Boolean) {
    execute("UPDATE $table SET suppress = ? WHERE id = 1", on)
}

/**
 * Categories made on two devices under one name take the first one's id (`apply_aliases`): the local row takes
 * the canonical `sync_uuid` and its change times move with it. When both already exist here, the alias row hands
 * its memberships ([memberships] rows of ([ownerColumn], `category_id`)) to the canonical one and is deleted, so no
 * row is left outside the merge. [categoryIds] maps `sync_uuid` to the row id. Returns how many rows were merged.
 */
suspend fun SyncSql.applyCategoryAliases(
    table: String,
    changes: String,
    aliases: Map<String, String>,
    categoryIds: MutableMap<String, Long>,
    memberships: String,
    ownerColumn: String,
    /** The category table's primary key column. */
    idColumn: String = "id",
): Int {
    var merged = 0
    for ((alias, canonical) in aliases) {
        val id = categoryIds[alias] ?: continue
        val canonicalId = categoryIds[canonical]
        if (canonicalId != null) {
            if (canonicalId != id) {
                execute(
                    "INSERT OR IGNORE INTO $memberships($ownerColumn, category_id) " +
                        "SELECT $ownerColumn, ? FROM $memberships WHERE category_id = ?",
                    canonicalId,
                    id,
                )
                execute("DELETE FROM $memberships WHERE category_id = ?", id)
                execute("DELETE FROM $table WHERE $idColumn = ?", id)
                execute("DELETE FROM $changes WHERE entity = 'category' AND key = ?", alias)
                merged++
            }
            categoryIds.remove(alias)
            continue
        }
        execute("UPDATE $table SET sync_uuid = ? WHERE $idColumn = ?", canonical, id)
        execute("DELETE FROM $changes WHERE entity = 'category' AND key = ?", canonical)
        execute("UPDATE $changes SET key = ? WHERE entity = 'category' AND key = ?", canonical, alias)
        categoryIds[canonical] = id
        categoryIds.remove(alias)
    }
    return merged
}

/** Categories deleted here (a `deleted` stamp, no row any more) as tombstones to publish. */
fun categoryTombstones(stamps: Stamps, present: Set<String>): List<SyncCategory> {
    val tombstones = ArrayList<SyncCategory>()
    for ((id, fields) in stamps.entity("category")) {
        if (id in present) continue
        val deleted = fields["deleted"] ?: continue
        tombstones.add(SyncCategory(id, Stamped.unset(""), deleted = Stamped(true, deleted)))
    }
    return tombstones
}
