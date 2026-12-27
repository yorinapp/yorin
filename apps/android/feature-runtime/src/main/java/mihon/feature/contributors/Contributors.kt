package mihon.feature.contributors

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull

enum class Platform(val label: String?) {
    GITHUB("GitHub"),
    REDDIT("Reddit"),
    DISCORD("Discord"),
    OTHER(null),
}

data class Contribution(val text: String, val kind: Kind, val feature: String?) {
    enum class Kind { CODE, IDEA }
}

data class Contributor(
    val id: String,
    val name: String,
    val handle: String,
    val platform: Platform,
    val url: String?,
    val avatar: String?,
    val since: String,
    val contributions: List<Contribution>,
)

/** The Contributors page's data (`contracts/contributors.json`): parsed, grouped and sorted. */
data class Contributors(
    val code: List<Contributor>,
    val ideas: List<Contributor>,
    val fileOrder: List<Contributor> = code + ideas,
) {

    val isEmpty get() = code.isEmpty() && ideas.isEmpty()

    /** The first person in file order with a contribution for [feature]. */
    fun credit(feature: String): Contributor? =
        fileOrder.firstOrNull { person -> person.contributions.any { it.feature == feature } }

    companion object {
        private val json = Json

        /** Null unless [text] is JSON with `version: 1`, so a bad download never replaces a good list. */
        fun parse(text: String): Contributors? {
            val root = runCatching { json.parseToJsonElement(text) as? JsonObject }.getOrNull() ?: return null
            if ((root["version"] as? JsonPrimitive)?.intOrNull != 1) return null
            val entries = (root["contributors"] as? JsonArray).orEmpty().mapNotNull {
                (it as? JsonObject)?.let(::entry)
            }
            val (code, ideas) = entries.partition { person ->
                person.contributions.any {
                    it.kind ==
                        Contribution.Kind.CODE
                }
            }
            return Contributors(code.sortedBy { it.since }, ideas.sortedBy { it.since }, entries)
        }

        private fun entry(obj: JsonObject): Contributor? {
            val id = obj.string("id")?.takeIf { it.isNotBlank() } ?: return null
            val name = obj.string("name")?.takeIf { it.isNotBlank() } ?: return null
            val contributions = (obj["contributions"] as? JsonArray).orEmpty().mapNotNull { element ->
                val item = element as? JsonObject ?: return@mapNotNull null
                Contribution(
                    text = item.string("text") ?: return@mapNotNull null,
                    kind = if (item.string("kind") == "code") Contribution.Kind.CODE else Contribution.Kind.IDEA,
                    feature = item.string("feature"),
                )
            }
            return Contributor(
                id = id,
                name = name,
                handle = obj.string("handle") ?: name,
                platform = Platform.entries.firstOrNull { it.name.equals(obj.string("platform"), ignoreCase = true) }
                    ?: Platform.OTHER,
                url = obj.string("url")?.takeIf(::isHttp),
                avatar = obj.string("avatar")?.takeIf(::isHttp),
                since = obj.string("since").orEmpty(),
                contributions = contributions,
            )
        }

        private fun isHttp(url: String) = url.startsWith("https://", true) || url.startsWith("http://", true)

        private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
    }
}
