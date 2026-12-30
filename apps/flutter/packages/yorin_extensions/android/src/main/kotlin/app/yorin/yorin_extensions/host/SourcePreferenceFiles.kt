package app.yorin.yorin_extensions.host

import android.content.Context
import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull

/** One value of a source's preferences to write, already resolved to the SharedPreferences type it is stored as. */
sealed interface SourcePreferenceWrite {
    val key: String

    data class Int(override val key: String, val value: kotlin.Int) : SourcePreferenceWrite
    data class Long(override val key: String, val value: kotlin.Long) : SourcePreferenceWrite
    data class Float(override val key: String, val value: kotlin.Float) : SourcePreferenceWrite
    data class Text(override val key: String, val value: String) : SourcePreferenceWrite
    data class Bool(override val key: String, val value: Boolean) : SourcePreferenceWrite
    data class Strings(override val key: String, val value: Set<String>) : SourcePreferenceWrite
    data class Remove(override val key: String) : SourcePreferenceWrite
}

/**
 * A source's own SharedPreferences (`source_<id>`, the file Mihon's `ConfigurableSource.getSourcePreferences` opens)
 * written from outside the settings screen: a backup's field 105 and the account setup's `source:<id>` rows. The rules
 * are native's, kept as pure functions so they can be tested without a device:
 * - [restoreWrites]: apps/android `PreferenceRestorer.restoreSource` / `restorePreferences`, which writes a value only
 *   when the preference is not stored yet or is stored as the same type.
 * - [settingWrites] / [readable]: apps/android `AndroidSetupDevice.writeSourcePrefs` / `sourcePrefs`, which leave out
 *   the keys that look like secrets.
 */
class SourcePreferenceFiles(private val context: Context) {

    private fun prefs(name: String): SharedPreferences = context.getSharedPreferences(name, Context.MODE_PRIVATE)

    /** `restoreSourcePreferences` `{sources: [{sourceKey, prefs: [{key, type, value}]}]}`: how many values were written. */
    fun restore(args: JsonObject): JsonElement {
        var written = 0
        for (source in args["sources"] as? JsonArray ?: JsonArray(emptyList())) {
            val obj = source as? JsonObject ?: continue
            val name = obj.stringOrNull("sourceKey")?.takeIf { it.isNotBlank() } ?: continue
            val sharedPreferences = prefs(name)
            val writes = restoreWrites(sharedPreferences.all, (obj["prefs"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject })
            apply(sharedPreferences, writes)
            written += writes.size
        }
        return JsonPrimitive(written)
    }

    /** `sourceSettings` `{id}`: the readable values of `source_<id>`, or `{id, set}`: writes them. */
    fun settings(args: JsonObject): JsonElement {
        val id = args.string("id")
        if (!id.all { it.isDigit() }) throw HostException("badRequest", "bad source id")
        val sharedPreferences = prefs("source_$id")
        val set = args["set"] as? JsonObject
        if (set != null) {
            apply(sharedPreferences, settingWrites(sharedPreferences.all, set))
            return JsonPrimitive(true)
        }
        return readable(sharedPreferences.all)
    }

    private fun apply(target: SharedPreferences, writes: List<SourcePreferenceWrite>) {
        if (writes.isEmpty()) return
        val editor = target.edit()
        for (write in writes) {
            when (write) {
                is SourcePreferenceWrite.Int -> editor.putInt(write.key, write.value)
                is SourcePreferenceWrite.Long -> editor.putLong(write.key, write.value)
                is SourcePreferenceWrite.Float -> editor.putFloat(write.key, write.value)
                is SourcePreferenceWrite.Text -> editor.putString(write.key, write.value)
                is SourcePreferenceWrite.Bool -> editor.putBoolean(write.key, write.value)
                is SourcePreferenceWrite.Strings -> editor.putStringSet(write.key, write.value)
                is SourcePreferenceWrite.Remove -> editor.remove(write.key)
            }
        }
        editor.apply()
    }

    companion object {
        /** `AndroidSetupDevice.SECRET_WORDS`. */
        val SECRET_WORDS = listOf("password", "passwd", "token", "secret", "apikey", "api_key", "cookie", "session")

        fun isSecret(key: String) = SECRET_WORDS.any { key.contains(it, ignoreCase = true) }

        /**
         * `PreferenceRestorer.restorePreferences` for one source: `prefs[key] is Int?` and the like, so a value
         * is restored over nothing or over a value of its own type, never over another type.
         */
        fun restoreWrites(existing: Map<String, Any?>, items: List<JsonObject>): List<SourcePreferenceWrite> =
            items.mapNotNull { item ->
                val key = item.stringOrNull("key") ?: return@mapNotNull null
                val value = item["value"]
                val current = existing[key]
                when (item.stringOrNull("type")) {
                    "int" -> (value as? JsonPrimitive)?.longOrNull?.takeIf { current is Int? && it in Int.MIN_VALUE..Int.MAX_VALUE }
                        ?.let { SourcePreferenceWrite.Int(key, it.toInt()) }
                    "long" -> (value as? JsonPrimitive)?.longOrNull?.takeIf { current is Long? }
                        ?.let { SourcePreferenceWrite.Long(key, it) }
                    "float" -> (value as? JsonPrimitive)?.doubleOrNull?.takeIf { current is Float? }
                        ?.let { SourcePreferenceWrite.Float(key, it.toFloat()) }
                    "string" -> (value as? JsonPrimitive)?.contentOrNull?.takeIf { current is String? }
                        ?.let { SourcePreferenceWrite.Text(key, it) }
                    "boolean" -> (value as? JsonPrimitive)?.booleanOrNull?.takeIf { current is Boolean? }
                        ?.let { SourcePreferenceWrite.Bool(key, it) }
                    "stringSet" -> (value as? JsonArray)?.takeIf { current is Set<*>? }
                        ?.let { list -> SourcePreferenceWrite.Strings(key, list.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet()) }
                    else -> null
                }
            }

        /** `AndroidSetupDevice.writeSourcePrefs`: the account's JSON values, keeping a stored number's type. */
        fun settingWrites(existing: Map<String, Any?>, settings: JsonObject): List<SourcePreferenceWrite> =
            settings.mapNotNull { (key, value) ->
                if (isSecret(key)) return@mapNotNull null
                when {
                    value is JsonArray ->
                        SourcePreferenceWrite.Strings(key, value.mapNotNull { (it as? JsonPrimitive)?.contentOrNull }.toSet())
                    value is JsonNull -> SourcePreferenceWrite.Remove(key)
                    value is JsonPrimitive -> when {
                        value.isString -> SourcePreferenceWrite.Text(key, value.content)
                        value.booleanOrNull != null -> SourcePreferenceWrite.Bool(key, value.booleanOrNull!!)
                        else -> {
                            val long = value.longOrNull
                            when {
                                existing[key] is Float || long == null ->
                                    SourcePreferenceWrite.Float(key, (value.doubleOrNull ?: 0.0).toFloat())
                                existing[key] is Long -> SourcePreferenceWrite.Long(key, long)
                                long in Int.MIN_VALUE..Int.MAX_VALUE -> SourcePreferenceWrite.Int(key, long.toInt())
                                else -> SourcePreferenceWrite.Long(key, long)
                            }
                        }
                    }
                    else -> null
                }
            }

        /** `AndroidSetupDevice.sourcePrefs`: what the account may carry of a source's settings. */
        fun readable(all: Map<String, Any?>): JsonObject = buildJsonObject {
            for ((key, value) in all.toSortedMap()) {
                if (isSecret(key)) continue
                val json: JsonElement = when (value) {
                    is Boolean -> JsonPrimitive(value)
                    is Int -> JsonPrimitive(value)
                    is Long -> JsonPrimitive(value)
                    is Float -> JsonPrimitive(value)
                    is String -> JsonPrimitive(value)
                    is Set<*> -> JsonArray(value.filterIsInstance<String>().sorted().map(::JsonPrimitive))
                    else -> continue
                }
                put(key, json)
            }
        }
    }
}
