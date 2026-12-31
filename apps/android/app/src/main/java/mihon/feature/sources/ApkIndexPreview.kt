package mihon.feature.sources

import kotlinx.serialization.decodeFromByteArray
import kotlinx.serialization.json.Json
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.model.NetworkExtensionStore
import mihon.feature.media.aniyomi.AniyomiStoreReader.Companion.gunzip
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CodingErrorAction
import kotlin.coroutines.cancellation.CancellationException

/** One extension a Mihon or Aniyomi APK repository lists, as the Add sheet previews it. */
data class ApkIndexEntry(
    val pkg: String,
    val name: String,
    val lang: String,
    val version: String,
    val lib: Double?,
    val nsfw: Boolean,
    val langs: List<String> = emptyList(),
    val icon: String? = null,
)

/**
 * Reads the store index Mihon publishes as `index.pb` (protobuf, or its JSON form, possibly gzipped) for the Add
 * sheet's preview, with the same models the install path reads. Pure apart from [fetch], used for a separate
 * extension list address.
 */
object ApkIndexPreview {

    private val json = Json { ignoreUnknownKeys = true }

    /**
     * True for a reply that can't be a text index: gzip, a NUL or control byte (protobuf starts with a field tag), or
     * bytes that aren't UTF-8. Text of any other shape (JSON, HTML, a plain list) is not binary. [head] may end in the
     * middle of a character.
     */
    fun looksBinary(head: ByteArray): Boolean {
        if (head.size >= 2 && head[0] == 0x1F.toByte() && head[1] == 0x8B.toByte()) return true
        val sample = if (head.size > SAMPLE) head.copyOf(SAMPLE) else head
        if (sample.any { b -> b.toInt() in 0..0x1F && b.toInt() !in TEXT_CONTROLS }) {
            return true
        }
        val result = Charsets.UTF_8.newDecoder()
            .onMalformedInput(CodingErrorAction.REPORT)
            .onUnmappableCharacter(CodingErrorAction.REPORT)
            .decode(ByteBuffer.wrap(sample), CharBuffer.allocate(sample.size + 1), head.size <= SAMPLE)
        return result.isError
    }

    /** [data] as text, gunzipped when needed with a BOM and blanks dropped; null when it still isn't text. */
    fun asText(data: ByteArray): String? {
        val bytes = try {
            gunzip(data)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            return null
        }
        if (looksBinary(bytes)) return null
        return bytes.decodeToString().trimStart('\uFEFF').trim()
    }

    /** True when [url] or [text] can be a store index worth the store reader: a `.pb` address or a JSON object. */
    fun maybeStore(url: String, text: String?): Boolean =
        url.substringBefore('?').endsWith(".pb") ||
            text?.trimStart('\uFEFF', ' ', '\t', '\r', '\n')?.startsWith("{") == true

    private fun trimmed(bytes: ByteArray): ByteArray {
        var start = 0
        if (bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte()) {
            start = 3
        }
        while (start < bytes.size && bytes[start].toInt().toChar() in " \t\r\n") start++
        return if (start == 0) bytes else bytes.copyOfRange(start, bytes.size)
    }

    private fun isJson(bytes: ByteArray) = trimmed(bytes).firstOrNull() == '{'.code.toByte()

    /** The extensions of the store index [data], or null when it isn't a store index. */
    suspend fun read(data: ByteArray, fetch: suspend (String) -> ByteArray?): List<ApkIndexEntry>? = try {
        val bytes = gunzip(data)
        val store = if (isJson(bytes)) {
            json.decodeFromString<NetworkExtensionStore>(trimmed(bytes).decodeToString())
        } else {
            ProtoBuf.decodeFromByteArray<NetworkExtensionStore>(bytes)
        }
        val list = store.extensionList ?: store.extensionListUrl?.let { url ->
            val listBytes = gunzip(fetch(url) ?: return null)
            if (isJson(listBytes)) {
                json.decodeFromString<NetworkExtensionStore.ExtensionList>(trimmed(listBytes).decodeToString())
            } else {
                ProtoBuf.decodeFromByteArray<NetworkExtensionStore.ExtensionList>(listBytes)
            }
        }
        list?.extensions?.map { ext ->
            val langs = ext.sources.map { it.language }.toSet()
            ApkIndexEntry(
                pkg = ext.packageName,
                name = ext.name,
                lang = if (langs.size == 1) langs.first() else "all",
                version = ext.versionName,
                lib = ext.extensionLib.toDoubleOrNull(),
                nsfw = ext.contentWarning == NetworkExtensionStore.ContentWarning.MIXED ||
                    ext.contentWarning == NetworkExtensionStore.ContentWarning.NSFW,
                langs = langs.toList(),
                icon = ext.resources.iconUrl.ifBlank { null },
            )
        }
    } catch (e: CancellationException) {
        throw e
    } catch (_: Exception) {
        null
    }

    private const val SAMPLE = 8192
    private val TEXT_CONTROLS = setOf(0x09, 0x0A, 0x0D)
}
