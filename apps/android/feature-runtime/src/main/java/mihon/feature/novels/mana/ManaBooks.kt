package mihon.feature.novels.mana

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import mihon.feature.novels.runtime.NovelRepoEntry

/**
 * Mana book sources (`contracts/source-shims/README.md`, Mana): a source whose chapters are documents (HTML or text)
 * is installed in Novels and runs there through `__manaShim.loadNovel`. A Mana repository index does not say which
 * sources are books, so the source's code decides ([isDocumentSource], the shim's rule; a unit test holds the two to
 * the same fixture).
 */
object ManaBooks {
    private val documentKey = Regex("""[{,]\s*["']?document["']?\s*:""")

    /** Whether [code] can send a chapter as `{document: …}`. */
    fun isDocumentSource(code: String): Boolean = documentKey.containsMatchIn(code)

    /** The Novels entry of a Mana source: plugin id `mana.<source id>`, [entry] being `{source, repoUrl}`. */
    fun novelEntry(entry: JsonObject, codeUrl: String, iconUrl: String?): NovelRepoEntry {
        val source = entry["source"] as? JsonObject ?: JsonObject(emptyMap())
        fun text(key: String) = (source[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
        val id = text("id").orEmpty()
        val langs = (source["supportedLanguages"] as? JsonArray).orEmpty()
            .mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
        return NovelRepoEntry(
            repository = (entry["repoUrl"] as? JsonPrimitive)?.contentOrNull.orEmpty(),
            pluginId = "mana.$id",
            name = text("name") ?: id,
            site = text("website").orEmpty(),
            lang = langs.singleOrNull()?.split('_', '-')?.firstOrNull()?.lowercase() ?: "all",
            version = text("version").orEmpty(),
            scriptUrl = codeUrl,
            iconUrl = iconUrl,
        )
    }
}
