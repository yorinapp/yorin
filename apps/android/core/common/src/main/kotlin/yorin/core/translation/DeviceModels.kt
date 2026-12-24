package yorin.core.translation

import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.InputStream
import java.io.RandomAccessFile
import java.security.MessageDigest

/** One on-device AI model of `contracts/fixtures/translation/device-models.json` (llama.cpp, GGUF). */
data class DeviceModel(
    val id: String,
    val name: String,
    val blurb: String,
    val url: String,
    val bytes: Long,
    val sha256: String,
    val licence: String,
    val minMemoryGB: Int,
    val context: Int,
    val noThink: Boolean,
)

/** The catalogue; a unit test keeps it equal to the shared fixture. */
object DeviceModels {
    val all: List<DeviceModel> = listOf(
        DeviceModel(
            id = "gemma-3-1b",
            name = "Gemma 3 · 1B",
            blurb = "Fast but rough; short lines",
            url = "https://huggingface.co/ggml-org/gemma-3-1b-it-GGUF/resolve/main/gemma-3-1b-it-Q4_K_M.gguf",
            bytes = 806058240,
            sha256 = "8ccc5cd1f1b3602548715ae25a66ed73fd5dc68a210412eea643eb20eb75a135",
            licence = "Gemma Terms of Use",
            minMemoryGB = 4,
            context = 4096,
            noThink = false,
        ),
        DeviceModel(
            id = "qwen3-1.7b",
            name = "Qwen 3 · 1.7B",
            blurb = "Fast but rough; better for Japanese, Chinese and Korean",
            url = "https://huggingface.co/unsloth/Qwen3-1.7B-GGUF/resolve/main/Qwen3-1.7B-Q4_K_M.gguf",
            bytes = 1107409472,
            sha256 = "b139949c5bd74937ad8ed8c8cf3d9ffb1e99c866c823204dc42c0d91fa181897",
            licence = "Apache-2.0",
            minMemoryGB = 6,
            context = 4096,
            noThink = true,
        ),
        DeviceModel(
            id = "gemma-3-4b",
            name = "Gemma 3 · 4B",
            blurb = "Best offline quality, most languages",
            url = "https://huggingface.co/ggml-org/gemma-3-4b-it-GGUF/resolve/main/gemma-3-4b-it-Q4_K_M.gguf",
            bytes = 2489757856,
            sha256 = "882e8d2db44dc554fb0ea5077cb7e4bc49e7342a1f0da57901c0802ea21a0863",
            licence = "Gemma Terms of Use",
            minMemoryGB = 6,
            context = 4096,
            noThink = false,
        ),
        DeviceModel(
            id = "qwen3-4b",
            name = "Qwen 3 · 4B",
            blurb = "Very good offline quality; strong for Japanese, Chinese and Korean",
            url = "https://huggingface.co/unsloth/Qwen3-4B-Instruct-2507-GGUF/resolve/main/" +
                "Qwen3-4B-Instruct-2507-Q4_K_M.gguf",
            bytes = 2497281120,
            sha256 = "3605803b982cb64aead44f6c1b2ae36e3acdb41d8e46c8a94c6533bc4c67e597",
            licence = "Apache-2.0",
            minMemoryGB = 6,
            context = 4096,
            noThink = false,
        ),
    )

    fun get(id: String): DeviceModel? = all.firstOrNull { it.id == id }

    /** Whether a phone with [totalBytes] of RAM may use [m]; Android reports a little under the marketed size. */
    fun supported(m: DeviceModel, totalBytes: Long): Boolean =
        totalBytes >= (m.minMemoryGB * 1024.0 * 1024.0 * 1024.0 * 0.85).toLong()
}

/** Reply handling for a local model. */
object LocalLlmPrompt {
    private val thinkBlock = Regex("<think>.*?</think>", RegexOption.DOT_MATCHES_ALL)

    /** The reply without `<think>…</think>` (an unclosed block drops the rest). */
    fun clean(reply: String): String {
        var s = thinkBlock.replace(reply, "")
        val open = s.indexOf("<think>")
        if (open >= 0) s = s.substring(0, open)
        return s.trim()
    }
}

/**
 * A local model: one chat in ([turns]: system, then user/assistant pairs, the last one user), the reply out. Greedy
 * with [TranslationSmall.REPEAT_PENALTY] over the last [TranslationSmall.PENALTY_WINDOW] tokens, at most [maxTokens]
 * new tokens. Implemented over llama.cpp by the app.
 */
interface LocalLlm {
    suspend fun complete(model: DeviceModel, turns: List<ChatTurn>, maxTokens: Int): String
}

/** Where a model is in its life on this device. */
sealed interface DeviceModelState {
    data object Absent : DeviceModelState
    data class Downloading(val done: Long, val total: Long) : DeviceModelState
    data object Ready : DeviceModelState
    data class Failed(val kind: DeviceModelFailure.Kind) : DeviceModelState
}

class DeviceModelFailure(val kind: Kind, message: String) : Exception(message) {
    enum class Kind { NETWORK, DISK, SIZE, CHECKSUM }
}

/** One HTTP answer: [status] 200 (whole file) or 206 (from the asked offset), and the body. */
class ModelResponse(val status: Int, val body: InputStream) : AutoCloseable {
    override fun close() = body.close()
}

fun interface ModelTransport {
    /** GET [url]; with [offset] > 0 ask for `Range: bytes=offset-`. Throws on a connection error. */
    suspend fun open(url: String, offset: Long): ModelResponse
}

class OkHttpModelTransport(private val client: OkHttpClient) : ModelTransport {
    override suspend fun open(url: String, offset: Long): ModelResponse {
        val req = Request.Builder().url(url).apply { if (offset > 0) header("Range", "bytes=$offset-") }.build()
        val resp = kotlinx.coroutines.withContext(kotlinx.coroutines.Dispatchers.IO) { client.newCall(req).execute() }
        if (resp.code != 200 && resp.code != 206) {
            val code = resp.code
            resp.close()
            throw DeviceModelFailure(DeviceModelFailure.Kind.NETWORK, "HTTP $code")
        }
        return ModelResponse(resp.code, resp.body.byteStream())
    }
}

/**
 * The model files in [dir] (app data, not cache): `<id>.gguf`, and `<id>.gguf.part` while downloading. A download
 * resumes from the partial file; size and sha256 must match the catalogue before the file counts.
 */
class DeviceModelStore(private val dir: File, private val transport: ModelTransport) {
    fun file(m: DeviceModel) = File(dir, "${m.id}.gguf")
    private fun part(m: DeviceModel) = File(dir, "${m.id}.gguf.part")

    fun isDownloaded(m: DeviceModel) = file(m).let { it.isFile && it.length() == m.bytes }

    fun partialBytes(m: DeviceModel) = part(m).takeIf { it.isFile }?.length() ?: 0L

    /** Deletes the files of models no longer in the catalogue (kept ids stay). */
    fun deleteUnknown(known: Set<String>) {
        dir.listFiles()?.forEach { f ->
            val id = f.name.removeSuffix(".part").removeSuffix(".gguf")
            if (f.name.endsWith(".gguf") || f.name.endsWith(".gguf.part")) if (id !in known) f.delete()
        }
    }

    fun delete(m: DeviceModel) {
        file(m).delete()
        part(m).delete()
    }

    /** Removes the partial file (the user cancelled). */
    fun discardPartial(m: DeviceModel) {
        part(m).delete()
    }

    /**
     * Downloads [m]; [onProgress] gets the bytes on disk so far. A network failure keeps the partial file for a
     * retry; a wrong size or checksum, or a full disk, deletes it. Cancelling the coroutine keeps it too: the caller
     * decides with [discardPartial].
     */
    suspend fun download(m: DeviceModel, onProgress: (Long) -> Unit) {
        dir.mkdirs()
        val part = part(m)
        var offset = part.takeIf { it.isFile }?.length() ?: 0L
        if (offset > m.bytes) {
            part.delete()
            offset = 0
        }
        if (offset < m.bytes) {
            val response = try {
                transport.open(m.url, offset)
            } catch (e: DeviceModelFailure) {
                throw e
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                throw DeviceModelFailure(DeviceModelFailure.Kind.NETWORK, e.message ?: "No connection")
            }
            response.use { r ->
                if (r.status == 200) offset = 0
                try {
                    RandomAccessFile(part, "rw").use { out ->
                        out.setLength(offset)
                        out.seek(offset)
                        val buf = ByteArray(256 * 1024)
                        var done = offset
                        onProgress(done)
                        while (true) {
                            currentCoroutineContext().ensureActive()
                            val n = r.body.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            done += n
                            onProgress(done)
                        }
                    }
                } catch (e: java.io.IOException) {
                    val full = e.message?.contains("ENOSPC") == true || e.message?.contains("space") == true
                    if (full) {
                        part.delete()
                        throw DeviceModelFailure(DeviceModelFailure.Kind.DISK, "The phone is out of space")
                    }
                    throw DeviceModelFailure(DeviceModelFailure.Kind.NETWORK, e.message ?: "The connection dropped")
                }
            }
        }
        if (part.length() != m.bytes) {
            // Shorter than expected: the connection ended early; keep the partial file to resume. Longer: broken.
            if (part.length() > m.bytes) part.delete()
            throw DeviceModelFailure(
                if (part.exists()) DeviceModelFailure.Kind.NETWORK else DeviceModelFailure.Kind.SIZE,
                "The download ended early",
            )
        }
        if (sha256(part) != m.sha256) {
            part.delete()
            throw DeviceModelFailure(DeviceModelFailure.Kind.CHECKSUM, "The downloaded file is damaged")
        }
        file(m).delete()
        if (!part.renameTo(file(m))) {
            part.delete()
            throw DeviceModelFailure(DeviceModelFailure.Kind.DISK, "The file could not be saved")
        }
    }

    companion object {
        fun sha256(f: File): String {
            val md = MessageDigest.getInstance("SHA-256")
            f.inputStream().use { input ->
                val buf = ByteArray(1024 * 1024)
                while (true) {
                    val n = input.read(buf)
                    if (n < 0) break
                    md.update(buf, 0, n)
                }
            }
            return md.digest().joinToString("") { "%02x".format(it) }
        }
    }
}
