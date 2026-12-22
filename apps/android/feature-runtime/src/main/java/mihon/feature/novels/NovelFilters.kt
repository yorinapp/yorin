package mihon.feature.novels

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import mihon.feature.novels.runtime.NovelFilterOption

/** One filter a plugin declares (LNReader `filters`), as the filter sheet shows it. */
data class NovelFilterDefinition(
    val key: String,
    val label: String,
    val kind: Kind,
    /** The `type` string the plugin expects back. */
    val typeName: String,
    val options: List<NovelFilterOption>,
    val defaultValue: JsonElement,
) {
    enum class Kind {
        /** `Picker`: one of the options, the value is a string. */
        PICKER,

        /** `Switch`: the value is a bool. */
        TOGGLE,

        /** `Checkbox`: any of the options, the value is an array of strings. */
        CHECKBOX,

        /** `XCheckbox`: each option included or excluded, the value is `{include: [], exclude: []}`. */
        EXCLUDABLE,

        /** `Text`: the value is a string. */
        TEXT,
    }
}

object NovelFilters {

    /** The definitions in key order; filter types the app cannot show (`MultiText` and unknown ones) are left out. */
    fun definitions(filters: JsonElement): List<NovelFilterDefinition> {
        val declared = filters as? JsonObject ?: return emptyList()
        return declared.keys.sorted().mapNotNull { key ->
            val entry = declared[key] as? JsonObject ?: return@mapNotNull null
            val typeName = entry.string("type") ?: return@mapNotNull null
            val kind = when (typeName) {
                "Picker" -> NovelFilterDefinition.Kind.PICKER
                "Switch" -> NovelFilterDefinition.Kind.TOGGLE
                "Checkbox" -> NovelFilterDefinition.Kind.CHECKBOX
                "XCheckbox" -> NovelFilterDefinition.Kind.EXCLUDABLE
                "Text" -> NovelFilterDefinition.Kind.TEXT
                else -> return@mapNotNull null
            }
            val options = (entry["options"] as? JsonArray).orEmpty().mapNotNull { option ->
                val item = option as? JsonObject ?: return@mapNotNull null
                val value = item.string("value") ?: return@mapNotNull null
                NovelFilterOption(item.string("label") ?: value, value)
            }
            NovelFilterDefinition(
                key = key,
                label = entry.string("label") ?: key,
                kind = kind,
                typeName = typeName,
                options = options,
                defaultValue = entry["value"] ?: defaultValue(kind),
            )
        }
    }

    fun defaultValue(kind: NovelFilterDefinition.Kind): JsonElement = when (kind) {
        NovelFilterDefinition.Kind.PICKER, NovelFilterDefinition.Kind.TEXT -> JsonPrimitive("")
        NovelFilterDefinition.Kind.TOGGLE -> JsonPrimitive(false)
        NovelFilterDefinition.Kind.CHECKBOX -> JsonArray(emptyList())
        NovelFilterDefinition.Kind.EXCLUDABLE -> buildJsonObject {
            put("include", JsonArray(emptyList()))
            put("exclude", JsonArray(emptyList()))
        }
    }

    /** The values to send, as `{key: {type, value}}`: only those that differ from the defaults. */
    fun changed(
        values: Map<String, JsonElement>,
        definitions: List<NovelFilterDefinition>,
    ): Map<String, JsonElement> = buildMap {
        for (definition in definitions) {
            val value = values[definition.key] ?: continue
            if (value == definition.defaultValue) continue
            if (definition.kind == NovelFilterDefinition.Kind.TEXT && value == JsonPrimitive("")) continue
            put(
                definition.key,
                buildJsonObject {
                    put("type", JsonPrimitive(definition.typeName))
                    put("value", value)
                },
            )
        }
    }

    /** The strings of an array value. */
    fun list(value: JsonElement?): List<String> =
        (value as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }

    private fun JsonObject.string(key: String): String? = (this[key] as? JsonPrimitive)?.contentOrNull
}
