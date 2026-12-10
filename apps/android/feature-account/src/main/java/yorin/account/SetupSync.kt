package yorin.account

import kotlinx.coroutines.CancellationException
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.MapSerializer
import kotlinx.serialization.builtins.SetSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject

/** One of this device's setup items in contract shape. */
data class SetupLocal(val key: String, val kind: String, val data: JsonObject)

/** What this device can collect and do. The app implements it over its repos, extensions, add-ons and servers. */
interface SetupDevice {
    val platform: PlanPlatform

    /** Every live setup item this device has. Throws when it can't tell (so nothing is taken for removed). */
    suspend fun collect(): List<SetupLocal>

    /** The ids of the installed sources, as decimal text. */
    suspend fun sourceIds(): Set<String>

    /** Installs the row's item and applies its state. Null on success, else why not. */
    suspend fun install(row: PlanRow): String?

    /** Applies the row's state (settings, `enabled`, `position`) to the item this device has. */
    suspend fun update(row: PlanRow): String?

    suspend fun remove(key: String): String?
}

/** A line of the sheet. [reason] is the contract's reason (`secret`, `sign_in`, `system_installer`, `platform`...). */
@Serializable
data class SetupEntry(val key: String, val name: String, val reason: String? = null, val message: String? = null)

/** The last plan, as the sheet shows it. */
@Serializable
data class SetupResult(
    val at: Long = 0,
    val ready: List<SetupEntry> = emptyList(),
    val needsYou: List<SetupEntry> = emptyList(),
    val failed: List<SetupEntry> = emptyList(),
    val unavailable: List<SetupEntry> = emptyList(),
    /** Rows the user set aside on this device: not set up, not retried, not counted. */
    val skipped: List<SetupEntry> = emptyList(),
    /** Items this run installed, updated or removed: the snackbar shows only when above 0. */
    val changed: Int = 0,
) {
    val total: Int get() = ready.size + needsYou.size + failed.size
}

/**
 * Setup rows (contract README, Setup): scans this device's setup against the mirror to push, and works through the
 * mirror rows this device doesn't have yet.
 */
class SetupSync(
    private val store: SyncStore,
    private val device: SetupDevice,
    val enabled: () -> Boolean,
    private val clock: () -> Long = System::currentTimeMillis,
) {
    /** The keys the user chose not to set up on this device. Stored here only: never synced, never in a backup. */
    suspend fun skippedKeys(): Set<String> = store.meta(META_SKIPPED)?.let {
        runCatching { Json.decodeFromString(SKIPPED_SERIALIZER, it) }.getOrNull()
    }.orEmpty()

    /** Sets [key] aside: it leaves the groups and the counts at once (the stored result is edited, nothing runs). */
    suspend fun skip(key: String): SetupResult? {
        store.setMeta(META_SKIPPED, Json.encodeToString(SKIPPED_SERIALIZER, skippedKeys() + key))
        val last = result() ?: return null
        // What comes from a skipped repository leaves with it, unnamed
        val gone = setOf(key) + dependentsOf(key, store.mirror(SyncTable.SETUP).values.map { it.row })
        val entry = (last.needsYou + last.failed + last.unavailable).firstOrNull { it.key == key }
        val next = last.copy(
            needsYou = last.needsYou.filter { it.key !in gone },
            failed = last.failed.filter { it.key !in gone },
            unavailable = last.unavailable.filter { it.key !in gone },
            skipped = if (entry ==
                null
            ) {
                last.skipped
            } else {
                last.skipped.filter { it.key != key } + SetupEntry(key, entry.name)
            },
        )
        store.setMeta(META_RESULT, Json.encodeToString(SetupResult.serializer(), next))
        return next
    }

    /** Takes [key] back ("Set up here"); the next [apply] plans it again. */
    suspend fun unskip(key: String) {
        store.setMeta(META_SKIPPED, Json.encodeToString(SKIPPED_SERIALIZER, skippedKeys() - key))
    }

    suspend fun result(): SetupResult? = store.meta(META_RESULT)?.let {
        runCatching { Json.decodeFromString(SetupResult.serializer(), it) }.getOrNull()
    }

    /** Whether the first merge of setup is still to come on this account: tombstones remove nothing then. */
    suspend fun firstMerge(): Boolean = store.meta(META_BASELINE) == null

    /**
     * Compares this device's setup with the mirror and returns the rows to push: new items, local changes, items
     * removed here (tombstones) and live items an incoming first-sign-in tombstone must not remove.
     */
    suspend fun reconcile(firstMerge: Boolean, offset: Long): List<SyncRow> {
        val now = clock() + offset
        val local = device.collect().associateBy { it.key }
        val stamps = store.stamps().filterKeys { it.first == SyncTable.SETUP }.mapKeys { it.key.second }
        val mirror = store.mirror(SyncTable.SETUP)
        val updates = mutableMapOf<Pair<SyncTable, String>, Stamp>()
        for (l in local.values) {
            val fp = fingerprint(l.kind, l.data)
            val old = stamps[l.key]
            when {
                old == null -> updates[SyncTable.SETUP to l.key] = Stamp(fp, if (firstMerge) 0 else now)
                old.fingerprint == SyncEngine.ADOPT -> updates[SyncTable.SETUP to l.key] = Stamp(fp, old.stamp)
                old.fingerprint != fp -> updates[SyncTable.SETUP to l.key] = Stamp(fp, now)
            }
        }
        val gone = if (firstMerge) emptySet() else stamps.keys - local.keys
        store.putStamps(updates)
        store.deleteStamps(gone.map { SyncTable.SETUP to it })
        store.setMeta(META_BASELINE, "1")

        val push = mutableListOf<SyncRow>()
        for (key in (local.keys + mirror.keys).sorted()) {
            val l = local[key]
            val c = mirror[key]
            val stamp = updates[SyncTable.SETUP to key]?.stamp ?: stamps[key]?.stamp ?: 0
            when {
                l != null && c == null ->
                    push += SyncRow(SyncTable.SETUP, key, l.kind, l.data, if (stamp > 0) stamp else now, false)
                l != null && c != null -> {
                    val same = !c.row.deleted && !differs(l, c.row.data)
                    if (same) {
                        if (!c.applied) store.setApplied(SyncTable.SETUP, key)
                        continue
                    }
                    val row = SyncRow(SyncTable.SETUP, key, l.kind, l.data, stamp, false)
                    val r = SetupMerge.resolve(row, c.row, firstMerge)
                    when {
                        r.takeIncoming -> Unit
                        r.restamp -> push += row.copy(data = JsonObject(c.row.data + l.data), updatedAt = now)
                        else -> push += row.copy(
                            data = JsonObject((if (c.row.deleted) emptyMap() else c.row.data) + l.data),
                            updatedAt = maxOf(stamp, c.row.updatedAt + 1),
                        )
                    }
                }
                c != null && key in gone && !c.row.deleted ->
                    push += c.row.copy(deleted = true, updatedAt = maxOf(now, c.row.updatedAt + 1))
                c != null && c.row.deleted && !c.applied -> store.setApplied(SyncTable.SETUP, key)
            }
        }
        return push
    }

    /**
     * Works through the mirror rows this device doesn't have or hasn't applied (only [only] when given), records
     * the outcome and returns it.
     */
    suspend fun apply(only: Set<String>? = null, dryRun: Boolean = false): SetupResult {
        val mirror = store.mirror(SyncTable.SETUP)
        val here = device.collect().mapTo(HashSet()) { it.key }
        val absent = absentRows()
        val liveRows = mirror.values.map { it.row }.filter { !it.deleted }
        // A skipped key whose row is deleted or gone has nothing left to skip
        val named = skippedKeys()
        val liveKeys = liveRows.mapTo(HashSet()) { it.key }
        val skippedKeys = named.filterTo(HashSet()) { it in liveKeys }
        if (skippedKeys.size != named.size) {
            store.setMeta(META_SKIPPED, Json.encodeToString(SKIPPED_SERIALIZER, skippedKeys))
        }
        val skippedRepos = skippedKeys.mapNotNullTo(HashSet()) { repoUrl(it) }

        // Tombstones pass: a removal is not a setup the user declined
        fun isSkipped(row: SyncRow) =
            !row.deleted && (row.key in skippedKeys || parentUrl(row)?.let { it in skippedRepos } == true)

        val candidates = mirror.values.filter {
            !isSkipped(it.row) && (only == null || it.row.key in only) &&
                (!it.applied || (!it.row.deleted && it.row.key !in here))
        }
        // An install that succeeded but left no item must not run again until the row changes or the user retries
        val settled = if (only != null) {
            emptyList()
        } else {
            candidates.filter { !it.row.deleted && absent[it.row.key] == it.row.updatedAt && it.row.key !in here }
        }
        val rows = (candidates - settled.toSet())
            .map { PlanRow(it.row.key, it.row.kind ?: it.row.key.substringBefore(':'), it.row.data, it.row.deleted) }
        val plan = SetupPlanner.plan(rows, PlanLocal(here, device.sourceIds()), device.platform)
        val byKey = rows.associateBy { it.key }
        val failed = linkedMapOf<String, SetupEntry>()
        val held = mutableListOf<String>()
        val succeeded = mutableListOf<String>()

        suspend fun run(keys: List<String>, step: suspend (PlanRow) -> String?, afterwards: suspend (String) -> Unit) {
            for (key in keys.sortedBy { order(byKey.getValue(it).kind) }) {
                val row = byKey.getValue(key)
                if (dryRun) {
                    held += key
                    continue
                }
                val error = try {
                    step(row)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    e.message ?: e::class.java.simpleName
                }
                if (error == null) {
                    afterwards(key)
                    succeeded += key
                } else {
                    failed[key] = SetupEntry(key, name(row), "error", error)
                }
            }
        }

        run(plan.remove.sortedByDescending { order(byKey.getValue(it).kind) }, { device.remove(it.key) }) {
            store.setApplied(SyncTable.SETUP, it)
            store.deleteStamps(listOf(SyncTable.SETUP to it))
        }
        run(plan.install, device::install) { adopt(mirror.getValue(it)) }
        run(plan.update, device::update) { adopt(mirror.getValue(it)) }
        // Rows that need nothing more are done
        if (!dryRun) plan.update.filter { it !in failed }.forEach { store.setApplied(SyncTable.SETUP, it) }
        plan.failed.forEach { r -> failed.putIfAbsent(r.key, SetupEntry(r.key, name(byKey.getValue(r.key)), r.reason)) }

        // One scan after every step: collecting after each one is quadratic
        val after = if (succeeded.isEmpty()) here else device.collect().mapTo(HashSet()) { it.key }
        val nowAbsent = absent.toMutableMap()
        var changed = 0
        for (key in succeeded) {
            val cloudRow = mirror.getValue(key).row
            if (!cloudRow.deleted && key !in after) {
                nowAbsent[key] = cloudRow.updatedAt
            } else {
                nowAbsent.remove(key)
                changed++
            }
        }
        nowAbsent.keys.retainAll(mirror.keys)
        if (nowAbsent != absent) store.setMeta(META_ABSENT, Json.encodeToString(ABSENT_SERIALIZER, nowAbsent))
        for (c in (settled + candidates.filter { it.row.key in succeeded })) {
            val row = c.row
            if (!row.deleted && row.key !in after && nowAbsent[row.key] == row.updatedAt) {
                failed[row.key] = SetupEntry(row.key, name(row.key, row.data), "error", ABSENT_MESSAGE)
            }
        }
        val needs = plan.needsUser.map { SetupEntry(it.key, name(byKey.getValue(it.key)), it.reason) } +
            held.map { SetupEntry(it, name(byKey.getValue(it))) }
        val ready = liveRows
            .filter {
                it.key in after && !isSkipped(it) && it.key !in failed &&
                    needs.none { n -> n.key == it.key }
            }
            .map { SetupEntry(it.key, name(it.key, it.data)) }
        val unavailable = plan.unavailable.map { SetupEntry(it.key, name(byKey.getValue(it.key)), it.reason) }
        val skipped = liveRows
            .filter { it.key in skippedKeys }
            .map { SetupEntry(it.key, name(it.key, it.data)) }
        val result = SetupResult(clock(), ready, needs, failed.values.toList(), unavailable, skipped, changed)
        store.setMeta(META_RESULT, Json.encodeToString(SetupResult.serializer(), result))
        return result
    }

    /** Installs [keys] one after another (the system prompts of "Install all"), then applies what is left. */
    suspend fun installAll(keys: List<String>, progress: (done: Int, total: Int) -> Unit): SetupResult {
        val mirror = store.mirror(SyncTable.SETUP)
        keys.forEachIndexed { index, key ->
            progress(index, keys.size)
            val c = mirror[key]?.takeIf { !it.row.deleted } ?: return@forEachIndexed
            val row = PlanRow(key, c.row.kind ?: key.substringBefore(':'), c.row.data)
            try {
                device.install(row)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
            }
        }
        progress(keys.size, keys.size)
        return apply()
    }

    private suspend fun absentRows(): Map<String, Long> =
        store.meta(META_ABSENT)?.let { runCatching { Json.decodeFromString(ABSENT_SERIALIZER, it) }.getOrNull() }
            .orEmpty()

    private suspend fun adopt(c: CloudRow) {
        store.setApplied(SyncTable.SETUP, c.row.key)
        store.putStamps(mapOf((SyncTable.SETUP to c.row.key) to Stamp(SyncEngine.ADOPT, c.row.updatedAt)))
    }

    private fun name(row: PlanRow) = name(row.key, row.data)

    private fun name(key: String, data: JsonObject): String =
        data.string("name")?.takeIf { it.isNotBlank() } ?: key.substringAfter(':').substringAfter(':').ifEmpty { key }

    companion object {
        const val META_RESULT = "setup_result"
        const val META_BASELINE = "setup_baseline"
        const val META_CATCHUP = "setup_catchup"
        private const val ABSENT_MESSAGE = "Installed, but not found on this device"
        private const val META_ABSENT = "setup_absent"
        private const val META_SKIPPED = "setup_skipped"
        private val SKIPPED_SERIALIZER = SetSerializer(String.serializer())
        private val ABSENT_SERIALIZER = MapSerializer(String.serializer(), Long.serializer())

        private fun repoUrl(key: String): String? = (SetupKeys.parse(key) as? SetupItem.Repo)?.url

        /** The repository a row (`ext`, `media`, `plugin`, `nuvio`) comes from. */
        private fun parentUrl(row: SyncRow): String? =
            if (row.kind ?: row.key.substringBefore(':') in setOf("ext", "media", "plugin", "nuvio")) {
                row.data.string("repo_url")?.takeIf { it.isNotEmpty() }
            } else {
                null
            }

        private fun dependentsOf(key: String, rows: List<SyncRow>): Set<String> {
            val url = repoUrl(key) ?: return emptySet()
            return rows.filter { !it.deleted && parentUrl(it) == url }.mapTo(HashSet()) { it.key }
        }

        /** Repos first, then what comes from them, then what refers to those. */
        internal fun order(kind: String) = when (kind) {
            "repo" -> 0
            "ext", "media", "plugin", "nuvio" -> 1
            "addon", "server" -> 2
            "langs" -> 3
            else -> 4
        }

        /** The fields that are state, not description: names and versions differ between devices. */
        private fun stateFields(kind: String): List<String> = when (kind) {
            "media" -> listOf("settings")
            "nuvio" -> listOf("enabled")
            "addon" -> listOf("enabled", "position")
            "source" -> listOf("pinned", "hidden", "settings")
            "langs" -> listOf("codes")
            else -> emptyList()
        }

        fun fingerprint(kind: String, data: JsonObject): String =
            stateFields(kind).joinToString("|") { "$it=${data[it]}" }

        fun differs(l: SetupLocal, cloud: JsonObject): Boolean =
            stateFields(l.kind).any { l.data[it] != cloud[it] }
    }
}
