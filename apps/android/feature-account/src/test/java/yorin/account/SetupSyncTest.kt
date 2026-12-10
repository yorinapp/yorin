package yorin.account

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import org.junit.jupiter.api.Test

class SetupSyncTest {

    private class FakeDevice(val platform0: PlanPlatform = PlanPlatform("android", "private")) : SetupDevice {
        val items = linkedMapOf<String, SetupLocal>()
        val installed = mutableListOf<String>()
        val removed = mutableListOf<String>()
        var failWith: String? = null
        override val platform get() = platform0
        override suspend fun collect() = items.values.toList()
        override suspend fun sourceIds() = emptySet<String>()
        override suspend fun install(row: PlanRow): String? {
            failWith?.let { return it }
            installed += row.key
            items[row.key] = SetupLocal(row.key, row.kind, row.data)
            return null
        }
        override suspend fun update(row: PlanRow): String? = null
        override suspend fun remove(key: String): String? {
            removed += key
            items.remove(key)
            return null
        }
    }

    private val repoKey = "repo:yorin-js:https://example.org/index.json"
    private val repoData: JsonObject = buildJsonObject { put("url", "https://example.org/index.json") }

    private fun cloud(key: String, deleted: Boolean, at: Long, data: JsonObject = repoData) =
        SyncRow(SyncTable.SETUP, key, key.substringBefore(':'), data, at, deleted)

    @Test
    fun `a new local item is pushed, a cloud item is installed`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        device.items[repoKey] = SetupLocal(repoKey, "repo", repoData)
        val sync = SetupSync(store, device, { true }, { 1_000 })
        val pushed = sync.reconcile(firstMerge = true, offset = 0)
        pushed.map { it.key } shouldBe listOf(repoKey)
        store.recordPushed(pushed)

        val extKey = "ext:yorin-js:en.example"
        store.storePulled(
            listOf(cloud(extKey, false, 500, buildJsonObject { put("repo_url", "https://example.org/index.json") })),
        )
        val result = sync.apply()
        device.installed shouldBe listOf(extKey)
        result.changed shouldBe 1
        result.ready.map { it.key }.toSet() shouldBe setOf(extKey, repoKey)
    }

    @Test
    fun `a first-merge tombstone never removes a live local item and the item is re-stamped`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        device.items[repoKey] = SetupLocal(repoKey, "repo", repoData)
        store.storePulled(listOf(cloud(repoKey, true, 5_000)))
        val sync = SetupSync(store, device, { true }, { 9_000 })
        val pushed = sync.reconcile(firstMerge = true, offset = 0)
        pushed.single().deleted shouldBe false
        pushed.single().updatedAt shouldBe 9_000
        store.recordPushed(pushed)
        sync.apply()
        device.removed shouldBe emptyList()
    }

    @Test
    fun `an item removed here becomes a tombstone, one removed elsewhere is removed here`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        device.items[repoKey] = SetupLocal(repoKey, "repo", repoData)
        val sync = SetupSync(store, device, { true }, { 1_000 })
        store.recordPushed(sync.reconcile(firstMerge = true, offset = 0))
        device.items.remove(repoKey)
        val tomb = sync.reconcile(firstMerge = false, offset = 0)
        tomb.single().deleted shouldBe true

        device.items[repoKey] = SetupLocal(repoKey, "repo", repoData)
        store.storePulled(listOf(cloud(repoKey, true, 99_000)))
        sync.reconcile(firstMerge = false, offset = 0)
        sync.apply()
        device.removed shouldBe listOf(repoKey)
    }

    @Test
    fun `a failed install is listed with its reason`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice().apply { failWith = "checksum mismatch" }
        val extKey = "ext:yorin-js:en.example"
        store.storePulled(
            listOf(cloud(extKey, false, 500, buildJsonObject { put("repo_url", "https://example.org/index.json") })),
        )
        val result = SetupSync(store, device, { true }, { 1_000 }).apply()
        result.failed.single().message shouldBe "checksum mismatch"
        result.total shouldBe 1
    }

    @Test
    fun `a skipped row leaves the groups and counts, is never retried, and comes back on undo`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice().apply { failWith = "boom" }
        val extKey = "ext:yorin-js:en.example"
        store.storePulled(
            listOf(cloud(extKey, false, 500, buildJsonObject { put("repo_url", "https://example.org/index.json") })),
        )
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.apply().failed.single().key shouldBe extKey

        val skipped = sync.skip(extKey)!!
        skipped.failed shouldBe emptyList()
        skipped.total shouldBe 0
        skipped.skipped.map { it.key } shouldBe listOf(extKey)
        sync.skippedKeys() shouldBe setOf(extKey)

        device.failWith = null
        val again = sync.apply()
        device.installed shouldBe emptyList()
        again.total shouldBe 0
        again.skipped.map { it.key } shouldBe listOf(extKey)

        sync.unskip(extKey)
        val undone = sync.apply()
        device.installed shouldBe listOf(extKey)
        undone.skipped shouldBe emptyList()
        undone.ready.map { it.key } shouldBe listOf(extKey)
        sync.skippedKeys() shouldBe emptySet()
    }

    @Test
    fun `apks wait under Needs you with the system installer`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice(PlanPlatform("android", "packageinstaller"))
        val key = "ext:mihon-apk:eu.kanade.tachiyomi.extension.en.example"
        store.storePulled(
            listOf(cloud(key, false, 500, buildJsonObject { put("repo_url", "https://example.org/repo") })),
        )
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.apply().needsYou.single().reason shouldBe "system_installer"
        device.installed shouldBe emptyList()
        sync.installAll(listOf(key)) { _, _ -> }.ready.map { it.key } shouldBe listOf(key)
    }

    @Test
    fun `an install that leaves no item neither counts as changed nor runs again`() = runTest {
        val store = inMemoryStore()
        val device = object : SetupDevice by FakeDevice() {
            var installs = 0
            override suspend fun install(row: PlanRow): String? {
                installs++
                return null
            }
        }
        val extKey = "ext:yorin-js:en.example"
        store.storePulled(
            listOf(
                cloud(
                    extKey,
                    false,
                    500,
                    buildJsonObject {
                        put("repo_url", "https://e.org/i.json")
                    },
                ),
            ),
        )
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.apply().changed shouldBe 0
        sync.apply().changed shouldBe 0
        device.installs shouldBe 1
    }

    private val extKey = "ext:yorin-js:en.example"
    private val extData = buildJsonObject { put("repo_url", "https://example.org/index.json") }

    private class VanishingDevice(val inner: FakeDevice = FakeDevice()) : SetupDevice by inner {
        var installs = 0
        var collects = 0
        override suspend fun collect(): List<SetupLocal> {
            collects++
            return inner.collect()
        }
        override suspend fun install(row: PlanRow): String? {
            installs++
            return null
        }
    }

    @Test
    fun `a settled row shows under Failed and Retry runs it once`() = runTest {
        val store = inMemoryStore()
        val device = VanishingDevice()
        store.storePulled(listOf(cloud(extKey, false, 500, extData)))
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.apply().failed.single().message shouldBe "Installed, but not found on this device"
        device.installs shouldBe 1
        sync.apply().failed.map { it.key } shouldBe listOf(extKey)
        device.installs shouldBe 1
        sync.apply(setOf(extKey)).failed.map { it.key } shouldBe listOf(extKey)
        device.installs shouldBe 2
    }

    @Test
    fun `unskip with setup off puts the row back without installing`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        store.storePulled(listOf(cloud(extKey, false, 500, extData)))
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.skip(extKey)
        sync.apply(dryRun = true).skipped.map { it.key } shouldBe listOf(extKey)
        sync.unskip(extKey)
        val result = sync.apply(dryRun = true)
        device.installed shouldBe emptyList()
        result.skipped shouldBe emptyList()
        result.needsYou.map { it.key } shouldBe listOf(extKey)
    }

    @Test
    fun `skipping a repository hides what comes from it`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        store.storePulled(listOf(cloud(repoKey, false, 400), cloud(extKey, false, 500, extData)))
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.skip(repoKey)
        val result = sync.apply()
        device.installed shouldBe emptyList()
        result.total shouldBe 0
        result.skipped.map { it.key } shouldBe listOf(repoKey)
        sync.unskip(repoKey)
        sync.apply().ready.map { it.key }.toSet() shouldBe setOf(repoKey, extKey)
    }

    @Test
    fun `a skipped key whose row is deleted is pruned and the tombstone applied`() = runTest {
        val store = inMemoryStore()
        val device = FakeDevice()
        store.storePulled(listOf(cloud(extKey, false, 500, extData)))
        val sync = SetupSync(store, device, { true }, { 1_000 })
        sync.apply()
        sync.skip(extKey)
        store.storePulled(listOf(cloud(extKey, true, 900, extData)))
        sync.apply()
        device.removed shouldBe listOf(extKey)
        sync.skippedKeys() shouldBe emptySet()
    }

    @Test
    fun `a run collects a bounded number of times`() = runTest {
        val store = inMemoryStore()
        val device = VanishingDevice()
        val rows = (1..20).map { cloud("ext:yorin-js:e$it", false, 500, extData) }
        store.storePulled(rows)
        SetupSync(store, device, { true }, { 1_000 }).apply()
        device.installs shouldBe 20
        (device.collects <= 2) shouldBe true
    }
}
