package mihon.feature.novels.runtime

import android.content.Context
import java.io.File
import java.security.MessageDigest

/**
 * `prelude.js`, `vendor.js` and `runtime.js` of `shared/novel-runtime/dist`, copied into the app's assets at build
 * time and checked against the pinned `SHA256SUMS` next to them before any plugin runs.
 */
class NovelScripts(val prelude: String, val vendor: String, val runtime: String) {

    companion object {
        const val ASSET_DIR = "novel-runtime"
        val FILES = listOf("prelude.js", "vendor.js", "runtime.js")

        fun fromAssets(context: Context): NovelScripts = load { name ->
            context.assets.open("$ASSET_DIR/$name").use { it.readBytes() }
        }

        fun fromDirectory(directory: File): NovelScripts = load { name -> File(directory, name).readBytes() }

        /** Throws [NovelRuntimeException.Load] when a file does not match its pin. */
        private fun load(read: (String) -> ByteArray): NovelScripts {
            val pins = read("SHA256SUMS").toString(Charsets.UTF_8).lineSequence()
                .mapNotNull { line -> line.trim().split(Regex("\\s+"), limit = 2).takeIf { it.size == 2 } }
                .associate { (hash, name) -> name.removePrefix("*") to hash }
            val bytes = FILES.associateWith { name ->
                read(name).also {
                    val actual = sha256(it)
                    if (pins[name] != actual) {
                        throw NovelRuntimeException.Load("The bundled $name does not match its pin ($actual)")
                    }
                }
            }
            return NovelScripts(
                prelude = bytes.getValue("prelude.js").toString(Charsets.UTF_8),
                vendor = bytes.getValue("vendor.js").toString(Charsets.UTF_8),
                runtime = bytes.getValue("runtime.js").toString(Charsets.UTF_8),
            )
        }

        internal fun sha256(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    }
}
