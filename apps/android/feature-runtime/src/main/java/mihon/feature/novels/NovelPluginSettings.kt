package mihon.feature.novels

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import mihon.feature.novels.runtime.NovelFilterOption
import mihon.feature.novels.runtime.NovelPluginStorage
import mihon.feature.novels.runtime.novelJson
import java.time.Instant

/** One setting a plugin declares in `pluginSettings` (LNReader): `{value, label, type, options?}`. */
data class NovelSettingDefinition(
    val key: String,
    val label: String,
    val kind: Kind,
    val options: List<NovelFilterOption>,
    val defaultValue: JsonElement,
) {
    enum class Kind { TEXT, SWITCH, SELECT, CHECKBOX_GROUP }
}

/** Declared settings and their saved values: `{"created": ISO date, "value": v}` per key in the plugin's storage. */
object NovelPluginSettings {

    /** The declared settings in key order; an unknown `type` is shown as text. */
    fun definitions(declared: JsonElement): List<NovelSettingDefinition> {
        val settings = declared as? JsonObject ?: return emptyList()
        return settings.keys.sorted().mapNotNull { key ->
            val entry = settings[key] as? JsonObject ?: return@mapNotNull null
            val kind = when ((entry["type"] as? JsonPrimitive)?.contentOrNull) {
                "Switch" -> NovelSettingDefinition.Kind.SWITCH
                "Select" -> NovelSettingDefinition.Kind.SELECT
                "CheckboxGroup" -> NovelSettingDefinition.Kind.CHECKBOX_GROUP
                else -> NovelSettingDefinition.Kind.TEXT
            }
            val options = (entry["options"] as? JsonArray).orEmpty().mapNotNull { option ->
                val item = option as? JsonObject ?: return@mapNotNull null
                val value = (item["value"] as? JsonPrimitive)?.contentOrNull ?: return@mapNotNull null
                NovelFilterOption((item["label"] as? JsonPrimitive)?.contentOrNull ?: value, value)
            }
            NovelSettingDefinition(
                key = key,
                label = (entry["label"] as? JsonPrimitive)?.contentOrNull ?: key,
                kind = kind,
                options = options,
                defaultValue = entry["value"] ?: JsonNull,
            )
        }
    }

    /** The saved value of [key], or null when nothing (readable) is saved. */
    fun saved(storage: NovelPluginStorage, key: String): JsonElement? {
        val raw = storage.get(key) ?: return null
        val entry = runCatching { novelJson.parseToJsonElement(raw) }.getOrNull() as? JsonObject ?: return null
        return entry["value"]
    }

    /** Saved values over the declared ones, for every definition. */
    fun values(storage: NovelPluginStorage, definitions: List<NovelSettingDefinition>): Map<String, JsonElement> =
        definitions.associate { it.key to (saved(storage, it.key) ?: it.defaultValue) }

    fun save(storage: NovelPluginStorage, key: String, value: JsonElement) {
        val entry = buildJsonObject {
            put("created", JsonPrimitive(Instant.now().toString()))
            put("value", value)
        }
        storage.set(key, novelJson.encodeToString(JsonElement.serializer(), entry))
    }

    /** Deletes every declared key, so the declared defaults apply again. */
    fun reset(storage: NovelPluginStorage, definitions: List<NovelSettingDefinition>) =
        definitions.forEach { storage.set(it.key, "") }

    fun text(value: JsonElement?): String = (value as? JsonPrimitive)?.takeIf { it !is JsonNull }?.content.orEmpty()

    fun flag(value: JsonElement?): Boolean = (value as? JsonPrimitive)?.booleanOrNull == true

    fun list(value: JsonElement?): List<String> =
        (value as? JsonArray)?.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.orEmpty()
}
