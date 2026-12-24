package yorin.core.translation

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertThrows
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.ByteArrayInputStream
import java.io.File
import java.security.MessageDigest

class DeviceModelsTest {
    @Test
    fun `the app catalogue equals the shared fixture`() {
        val dir = requireNotNull(System.getProperty("yorin.translation.fixtures"))
        val root = Json.parseToJsonElement(File(dir, "device-models.json").readText()).jsonObject
        val fixture = root["models"]!!.jsonArray.map {
            val o = it.jsonObject
            DeviceModel(
                id = o["id"]!!.jsonPrimitive.content,
                name = o["name"]!!.jsonPrimitive.content,
                blurb = o["blurb"]!!.jsonPrimitive.content,
                url = o["url"]!!.jsonPrimitive.content,
                bytes = o["bytes"]!!.jsonPrimitive.long,
                sha256 = o["sha256"]!!.jsonPrimitive.content,
                licence = o["licence"]!!.jsonPrimitive.content,
                minMemoryGB = o["minMemoryGB"]!!.jsonPrimitive.int,
                context = o["context"]!!.jsonPrimitive.int,
                noThink = o["noThink"]!!.jsonPrimitive.boolean,
            )
        }
        assertEquals(fixture, DeviceModels.all)
    }

    @Test
    fun `memory check allows a 4 GB phone that reports a little less`() {
        val m = DeviceModels.get("gemma-3-1b")!!
        assertTrue(DeviceModels.supported(m, 3_700_000_000L))
        assertFalse(DeviceModels.supported(m, 2_700_000_000L))
    }

    @Test
    fun `think blocks are stripped from a reply`() {
        assertEquals("Zdravo", LocalLlmPrompt.clean("<think>\nhm\n</think>\n\nZdravo"))
        assertEquals("a", LocalLlmPrompt.clean("a<think>never closed"))
    }

    @Test
    fun `4B models need 6 GB and files of removed models are deleted`(@TempDir dir: File) {
        assertEquals(
            setOf("gemma-3-1b", "qwen3-1.7b", "gemma-3-4b", "qwen3-4b"),
            DeviceModels.all.map {
                it.id
            }.toSet(),
        )
        assertEquals(6, DeviceModels.get("gemma-3-4b")!!.minMemoryGB)
        assertTrue(DeviceModels.supported(DeviceModels.get("gemma-3-4b")!!, 5_500_000_000L))
        File(dir, "gemma-3-270m.gguf").writeText("x")
        File(dir, "qwen3-0.6b.gguf.part").writeText("x")
        File(dir, "gemma-3-1b.gguf").writeText("x")
        DeviceModelStore(dir, Fake(payload)).deleteUnknown(DeviceModels.all.map { it.id }.toSet())
        assertEquals(listOf("gemma-3-1b.gguf"), dir.list()!!.toList())
    }

    // The download state machine, against a fake transport.

    private val payload = ByteArray(10_000) { (it % 251).toByte() }
    private fun sha(
        b: ByteArray,
    ) = MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }
    private fun model(bytes: ByteArray = payload) = DeviceModels.get("gemma-3-1b")!!.copy(
        id = "fake",
        bytes = bytes.size.toLong(),
        sha256 = sha(bytes),
    )

    private class Fake(val data: ByteArray, val breakAt: Int = -1, val ignoreRange: Boolean = false) : ModelTransport {
        val offsets = ArrayList<Long>()
        override suspend fun open(url: String, offset: Long): ModelResponse {
            offsets += offset
            val from = if (ignoreRange) 0 else offset.toInt()
            val end = if (breakAt in (from + 1)..data.size) breakAt else data.size
            return ModelResponse(if (from > 0) 206 else 200, ByteArrayInputStream(data, from, end - from))
        }
    }

    @Test
    fun `download verifies and keeps the file`(@TempDir dir: File) = runBlocking {
        val m = model()
        val store = DeviceModelStore(dir, Fake(payload))
        val seen = ArrayList<Long>()
        store.download(m) { seen += it }
        assertTrue(store.isDownloaded(m))
        assertEquals(payload.size.toLong(), seen.last())
        assertFalse(File(dir, "fake.gguf.part").exists())
        store.delete(m)
        assertFalse(store.isDownloaded(m))
    }

    @Test
    fun `a dropped connection keeps the partial file and the retry resumes with Range`(
        @TempDir dir: File,
    ) = runBlocking {
        val m = model()
        val first = Fake(payload, breakAt = 4000)
        val store = DeviceModelStore(dir, first)
        val e = assertThrows(DeviceModelFailure::class.java) { runBlocking { store.download(m) {} } }
        assertEquals(DeviceModelFailure.Kind.NETWORK, e.kind)
        assertEquals(4000L, store.partialBytes(m))
        val second = Fake(payload)
        DeviceModelStore(dir, second).download(m) {}
        assertEquals(listOf(4000L), second.offsets)
        assertTrue(store.isDownloaded(m))
    }

    @Test
    fun `a server that ignores Range restarts the file`(@TempDir dir: File) = runBlocking {
        val m = model()
        File(dir, "fake.gguf.part").writeBytes(ByteArray(3000) { 9 })
        DeviceModelStore(dir, Fake(payload, ignoreRange = true)).download(m) {}
        assertEquals(sha(payload), DeviceModelStore.sha256(File(dir, "fake.gguf")))
    }

    @Test
    fun `a wrong checksum deletes the partial file and does not count`(@TempDir dir: File) = runBlocking {
        val m = model().copy(sha256 = sha(byteArrayOf(1)))
        val store = DeviceModelStore(dir, Fake(payload))
        val e = assertThrows(DeviceModelFailure::class.java) { runBlocking { store.download(m) {} } }
        assertEquals(DeviceModelFailure.Kind.CHECKSUM, e.kind)
        assertFalse(File(dir, "fake.gguf.part").exists())
        assertFalse(store.isDownloaded(m))
    }

    @Test
    fun `cancelling can discard the partial file`(@TempDir dir: File) = runBlocking {
        val m = model()
        val store = DeviceModelStore(dir, Fake(payload, breakAt = 2000))
        runCatching { store.download(m) {} }
        assertTrue(store.partialBytes(m) > 0)
        store.discardPartial(m)
        assertEquals(0L, store.partialBytes(m))
    }

    @Test
    fun `cancellation of the coroutine stops the copy`(@TempDir dir: File) {
        val m = model()
        val store = DeviceModelStore(dir, Fake(payload))
        assertThrows(CancellationException::class.java) {
            runBlocking {
                val job = kotlinx.coroutines.currentCoroutineContext()[kotlinx.coroutines.Job]!!
                store.download(m) { if (it > 1000) job.cancel() }
            }
        }
        assertFalse(store.isDownloaded(m))
    }
}
