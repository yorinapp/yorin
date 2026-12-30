package app.yorin.yorin_extensions.host

import android.content.Context
import androidx.preference.CheckBoxPreference
import androidx.preference.DialogPreference
import androidx.preference.EditTextPreference
import androidx.preference.ListPreference
import androidx.preference.MultiSelectListPreference
import androidx.preference.Preference
import androidx.preference.PreferenceGroup
import androidx.preference.PreferenceManager
import androidx.preference.PreferenceScreen
import androidx.preference.TwoStatePreference
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.animesource.preferenceKey as animePreferenceKey
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.source.preferenceKey
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/**
 * A source's settings screen as JSON, the form of Yorin Server's host: the screen is built by the source
 * (`setupPreferenceScreen`) on the source's own SharedPreferences each time, as Mihon does when it opens the screen;
 * a value is set the way the screen would, the change listener first, then kept only when it accepts.
 *
 * Each preference: `{type, key, title, summary, enabled, visible}` and by type `list` (`entries`, `entryValues`,
 * `value`), `multiSelectList` (`entries`, `entryValues`, `values`), `switch` / `checkBox` (`value`), `editText`
 * (`value`, `dialogTitle`, `dialogMessage`), `category` (`preferences`), or `preference` (only shown).
 */
class PreferencesJson(private val context: Context) : SourceSettings {

    override fun preferences(source: ConfigurableSource, set: JsonObject?): JsonElement =
        screen(source.preferenceKey(), set) { source.setupPreferenceScreen(it) }

    override fun animePreferences(source: ConfigurableAnimeSource, set: JsonObject?): JsonElement =
        screen(source.animePreferenceKey(), set) { source.setupPreferenceScreen(it) }

    private fun screen(preferencesName: String, set: JsonObject?, setup: (PreferenceScreen) -> Unit): JsonElement {
        @Suppress("RestrictedApi")
        val manager = PreferenceManager(context).apply { sharedPreferencesName = preferencesName }
        val screen: PreferenceScreen = manager.createPreferenceScreen(context)
        setup(screen)
        val rejected = set?.mapNotNull { (key, value) ->
            val p: Preference = screen.findPreference(key) ?: return@mapNotNull key
            if (set(p, value)) null else key
        }.orEmpty()
        return buildJsonObject {
            put("preferences", encode(screen))
            put("rejected", JsonArray(rejected.map(::JsonPrimitive)))
        }
    }

    private fun encode(group: PreferenceGroup): JsonArray = buildJsonArray {
        for (i in 0 until group.preferenceCount) add(encode(group.getPreference(i)))
    }

    private fun encode(p: Preference): JsonObject = buildJsonObject {
        put("type", typeOf(p))
        put("key", p.key)
        put("title", p.title?.toString())
        put("summary", summaryOf(p))
        put("enabled", p.isEnabled)
        put("visible", p.isVisible)
        when (p) {
            is ListPreference -> {
                put("entries", strings(p.entries))
                put("entryValues", strings(p.entryValues))
                put("value", p.value)
            }
            is MultiSelectListPreference -> {
                put("entries", strings(p.entries))
                put("entryValues", strings(p.entryValues))
                put("values", JsonArray(p.values.map(::JsonPrimitive)))
            }
            is TwoStatePreference -> put("value", p.isChecked)
            is EditTextPreference -> put("value", p.text)
            is PreferenceGroup -> put("preferences", encode(p))
        }
        if (p is DialogPreference) {
            put("dialogTitle", p.dialogTitle?.toString())
            put("dialogMessage", p.dialogMessage?.toString())
        }
    }

    /**
     * Native `PreferenceItem.of`: a two-state preference shows `summaryOn` while it is checked and `summaryOff` while it
     * is not, when they are set, else its own summary.
     */
    internal fun summaryOf(p: Preference): String? = when {
        p !is TwoStatePreference -> p.summary
        p.isChecked && !p.summaryOn.isNullOrEmpty() -> p.summaryOn
        !p.isChecked && !p.summaryOff.isNullOrEmpty() -> p.summaryOff
        else -> p.summary
    }?.toString()

    private fun typeOf(p: Preference) = when (p) {
        is ListPreference -> "list"
        is MultiSelectListPreference -> "multiSelectList"
        is CheckBoxPreference -> "checkBox"
        is TwoStatePreference -> "switch"
        is EditTextPreference -> "editText"
        is PreferenceGroup -> "category"
        else -> "preference"
    }

    private fun strings(values: Array<CharSequence>?) = JsonArray(values.orEmpty().map { JsonPrimitive(it.toString()) })

    private fun set(p: Preference, value: JsonElement): Boolean {
        val primitive = value as? JsonPrimitive
        return when (p) {
            is ListPreference -> {
                val v = primitive?.takeIf { it.isString }?.content ?: return false
                if (p.findIndexOfValue(v) < 0 || !p.callChangeListener(v)) return false
                p.value = v
                true
            }
            is MultiSelectListPreference -> {
                val v = (value as? JsonArray)?.map {
                    (it as? JsonPrimitive)?.takeIf { e -> e.isString }?.content ?: return false
                }?.toSet() ?: return false
                if (v.any { p.findIndexOfValue(it) < 0 } || !p.callChangeListener(v)) return false
                p.values = v
                true
            }
            is TwoStatePreference -> {
                val v = primitive?.takeIf { !it.isString }?.booleanOrNull ?: return false
                if (!p.callChangeListener(v)) return false
                p.isChecked = v
                true
            }
            is EditTextPreference -> {
                val v = primitive?.takeIf { it.isString }?.content ?: return false
                if (!p.callChangeListener(v)) return false
                p.text = v
                true
            }
            else -> false
        }
    }
}
