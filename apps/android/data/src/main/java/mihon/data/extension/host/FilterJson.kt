package mihon.data.extension.host

import eu.kanade.tachiyomi.source.model.Filter
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.put

/**
 * The JSON form of a source's FilterList that the extension host hands to apps (`filters`) and takes back
 * (`search`). Golden cases in `contracts/fixtures/extension-host/filters.json`.
 */
object FilterJson {

    fun encode(filters: List<Filter<*>>): JsonArray = buildJsonArray {
        filters.forEach { add(encode(it)) }
    }

    fun encode(filter: Filter<*>): JsonObject = buildJsonObject {
        put("type", typeOf(filter))
        put("name", filter.name)
        when (filter) {
            is Filter.Header, is Filter.Separator -> Unit
            is Filter.Text -> put("state", filter.state)
            is Filter.CheckBox -> put("state", filter.state)
            is Filter.TriState -> put("state", filter.state)
            is Filter.Select<*> -> {
                put("values", JsonArray(filter.values.map { JsonPrimitive(it.toString()) }))
                put("state", filter.state)
            }
            is Filter.Sort -> {
                put("values", JsonArray(filter.values.map(::JsonPrimitive)))
                val selection = filter.state
                put(
                    "state",
                    if (selection == null) {
                        JsonNull
                    } else {
                        buildJsonObject {
                            put("index", selection.index)
                            put("ascending", selection.ascending)
                        }
                    },
                )
            }
            is Filter.Group<*> -> put("state", encode(filter.state.filterIsInstance<Filter<*>>()))
        }
    }

    /** Sets the states in [state] on [filters], by position; entries that don't fit are skipped. */
    fun apply(filters: List<Filter<*>>, state: JsonArray) {
        filters.zip(state).forEach { (filter, entry) ->
            val obj = entry as? JsonObject ?: return@forEach
            if ((obj["type"] as? JsonPrimitive)?.takeIf { it.isString }?.content != typeOf(filter)) return@forEach
            if ("state" !in obj) return@forEach
            apply(filter, obj["state"]!!)
        }
    }

    private fun apply(filter: Filter<*>, value: JsonElement) {
        when (filter) {
            is Filter.Header, is Filter.Separator -> Unit
            is Filter.Text -> value.string()?.let { filter.state = it }
            is Filter.CheckBox -> value.boolean()?.let { filter.state = it }
            is Filter.TriState -> value.int()?.takeIf { it in 0..2 }?.let { filter.state = it }
            is Filter.Select<*> -> value.int()?.takeIf { it in filter.values.indices }?.let { filter.state = it }
            is Filter.Sort -> when (value) {
                JsonNull -> filter.state = null
                is JsonObject -> {
                    val index = value["index"]?.int()?.takeIf { it in filter.values.indices }
                    val ascending = value["ascending"]?.boolean()
                    if (index != null && ascending != null) filter.state = Filter.Sort.Selection(index, ascending)
                }
                else -> Unit
            }
            is Filter.Group<*> -> (value as? JsonArray)?.let { apply(filter.state.filterIsInstance<Filter<*>>(), it) }
        }
    }

    private fun typeOf(filter: Filter<*>): String = when (filter) {
        is Filter.Header -> "header"
        is Filter.Separator -> "separator"
        is Filter.Text -> "text"
        is Filter.CheckBox -> "checkbox"
        is Filter.TriState -> "tristate"
        is Filter.Select<*> -> "select"
        is Filter.Sort -> "sort"
        is Filter.Group<*> -> "group"
    }

    private fun JsonElement.string(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun JsonElement.boolean(): Boolean? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull

    private fun JsonElement.int(): Int? = (this as? JsonPrimitive)?.takeIf { !it.isString }?.intOrNull
}
