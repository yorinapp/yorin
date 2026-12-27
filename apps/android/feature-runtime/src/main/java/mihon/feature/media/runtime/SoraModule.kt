package mihon.feature.media.runtime

import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull

/** What the Add sheet and the installer need from a Sora module's JSON (`contracts/source-shims/README.md`, Sora). */
class SoraModule(
    /** The address the module JSON was read from; it keys the source id. */
    val moduleUrl: String,
    val name: String,
    val version: String,
    val scriptUrl: String,
    val iconUrl: String?,
    val baseUrl: String?,
    val author: String?,
) {
    fun entry() = MediaRepoEntry(
        repoUrl = moduleUrl,
        key = KEY,
        name = name,
        lang = "",
        type = emptyList(),
        version = version,
        scriptUrl = scriptUrl,
        iconUrl = iconUrl,
        baseUrl = baseUrl,
        format = MediaRepoFormat.SORA,
    )

    companion object {
        /** The `key` of every Sora source: its id is `md5(moduleUrl|sora)`. */
        const val KEY = "sora"

        /** Throws [MediaRepoFormatException] when [text] is not a module (`sourceName` and a script address). */
        fun parse(moduleUrl: String, text: String): SoraModule {
            val root = try {
                mediaJson.parseToJsonElement(text)
            } catch (e: Exception) {
                throw MediaRepoFormatException("Not a Sora module: the file is not JSON")
            } as? JsonObject ?: throw MediaRepoFormatException("Not a Sora module: expected a JSON object")
            val name = root.string("sourceName") ?: throw MediaRepoFormatException("This Sora module has no sourceName")
            val script = root.string("scriptUrl") ?: throw MediaRepoFormatException("$name has no scriptUrl")
            val base = moduleUrl.toHttpUrlOrNull()
            fun resolve(path: String?) = path?.let { base?.resolve(it)?.toString() ?: it }
            return SoraModule(
                moduleUrl = moduleUrl,
                name = name,
                version = root.string("version") ?: "0",
                scriptUrl = resolve(script)!!,
                iconUrl = resolve(root.string("iconUrl")),
                baseUrl = root.string("baseUrl"),
                author = ((root["author"] as? JsonObject)?.string("name")) ?: root.string("author"),
            )
        }

        private fun JsonObject.string(key: String): String? =
            (this[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull?.takeIf { it.isNotBlank() }
    }
}
