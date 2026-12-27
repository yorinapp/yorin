package mihon.feature.novels.ireader

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.feature.novels.runtime.NovelVersion

/**
 * One entry of an IReader repository index (`index.min.json`, Mihon-style entries), read as `__ireaderShim.parseIndex`
 * reads it (a unit test holds the two to the same fixture). [raw] is the JSON the shim's `load` takes back.
 */
class IReaderEntry(val index: String, val raw: JsonObject) {
    val id: String get() = text("id").orEmpty()
    val name: String get() = text("name") ?: id
    val lang: String get() = text("lang") ?: "all"
    val version: String get() = text("version").orEmpty()
    val nsfw: Boolean get() = (raw["nsfw"] as? JsonPrimitive)?.booleanOrNull == true
    val jsUrl: String? get() = text("jsUrl")
    val runtimeUrl: String? get() = text("runtimeUrl")
    val supported: Boolean get() = (raw["supported"] as? JsonPrimitive)?.booleanOrNull == true

    /** In words, when [supported] is false (an APK or JAR source needs the JVM host). */
    val reason: String? get() = text("reason")

    /** The entry as the novel store keeps a plugin; the id is the source's own. */
    fun novelEntry() = NovelRepoEntry(
        repository = index,
        pluginId = id,
        name = name,
        site = "",
        lang = lang,
        version = version,
        scriptUrl = jsUrl.orEmpty(),
        iconUrl = null,
    )

    private fun text(key: String) = (raw[key] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull

    companion object {
        /** The newest listed entry that is newer than each installed source of the same id. */
        fun <T> updates(
            installed: List<T>,
            entries: List<IReaderEntry>,
            id: (T) -> String,
            version: (T) -> String,
        ): List<Pair<T, IReaderEntry>> = installed.mapNotNull { have ->
            val newest = entries
                .filter { it.supported && it.id == id(have) && NovelVersion.compare(it.version, version(have)) > 0 }
                .maxWithOrNull { a, b -> NovelVersion.compare(a.version, b.version) }
            newest?.let { have to it }
        }

        const val UNSUPPORTED = "IReader APK and JAR extensions need the JVM host, which is not in Yorin yet"

        fun parse(indexUrl: String, text: String): List<IReaderEntry> {
            val list = try {
                Json.parseToJsonElement(text) as? JsonArray
            } catch (_: Exception) {
                null
            } ?: throw IllegalArgumentException("Not an IReader repository index")
            val base = indexUrl.substringBefore('#').substringBefore('?').substringBeforeLast('/') + "/"
            fun resolve(file: String?, dir: String): String? = when {
                file.isNullOrEmpty() -> null
                file.startsWith("http://", true) || file.startsWith("https://", true) -> file
                else -> "$base$dir/$file"
            }
            return list.filterIsInstance<JsonObject>().map { e ->
                fun s(key: String) = (e[key] as? JsonPrimitive)?.takeIf { it !is JsonNull }?.contentOrNull
                val js = s("js") ?: s("jsFile")
                val flag = e["nsfw"] as? JsonPrimitive
                val nsfw = flag?.booleanOrNull == true || flag?.contentOrNull == "1"
                val raw = JsonObject(
                    mapOf<String, kotlinx.serialization.json.JsonElement>(
                        "id" to JsonPrimitive(s("id") ?: s("pkg").orEmpty()),
                        "pkg" to JsonPrimitive(s("pkg").orEmpty()),
                        "name" to JsonPrimitive(s("name").orEmpty().replace(Regex("^IReader:\\s*"), "")),
                        "lang" to JsonPrimitive(s("lang") ?: "all"),
                        "version" to JsonPrimitive(s("version").orEmpty()),
                        "nsfw" to JsonPrimitive(nsfw),
                        "jsUrl" to (resolve(js, "js")?.let(::JsonPrimitive) ?: JsonNull),
                        "runtimeUrl" to (
                            if (js != null) resolve(s("runtime") ?: "runtime.js", "js")?.let(::JsonPrimitive) else null
                            ).let { it ?: JsonNull },
                        "supported" to JsonPrimitive(js != null),
                        "reason" to (if (js != null) JsonNull else JsonPrimitive(UNSUPPORTED)),
                    ),
                )
                IReaderEntry(indexUrl, raw)
            }
        }
    }
}
