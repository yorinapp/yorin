package app.yorin.yorin_extensions.hosted

import android.content.SharedPreferences
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put

/** A hosted source with a settings screen: the host's `preferences` call answers it ([HostedSettingsStore.preferences]). */
interface HostedSettingsSource {
    fun preferences(set: JsonObject?): JsonElement
}

/**
 * The settings of a Kotatsu parser the app can offer (the `ConfigKey`s of the parser API: `domain`, `user_agent`,
 * `show_suspicious`), kept per source in [prefs] under `<source id>.<key>` and read back by the parser's
 * `MangaSourceConfig` ([value]). The screen is the host's usual preference JSON (`PreferencesJson`), so the app's
 * shared settings rows draw it. A change is stored only when valid, then [onChanged] loads the parsers again so a
 * parser that read its domain at start-up sees the new one.
 */
class HostedSettingsStore(private val prefs: SharedPreferences, private val onChanged: () -> Unit) {

    fun value(sourceId: Long, key: String): Any? = when (key) {
        DOMAIN, USER_AGENT -> prefs.getString("$sourceId.$key", null)?.takeIf { it.isNotBlank() }
        SUSPICIOUS -> if (prefs.contains("$sourceId.$key")) prefs.getBoolean("$sourceId.$key", false) else null
        else -> null
    }

    fun preferences(sourceId: Long, defaultDomain: String?, set: JsonObject?): JsonElement {
        val rejected = ArrayList<String>()
        var changed = false
        val edit = prefs.edit()
        for ((key, raw) in set.orEmpty()) {
            val primitive = raw as? JsonPrimitive
            when (key) {
                DOMAIN, USER_AGENT -> {
                    val text = primitive?.takeIf { it.isString }?.content?.trim()
                    // A domain is a host name, not an address.
                    if (text == null || (key == DOMAIN && (text.contains("://") || text.contains('/') || text.contains(' ')))) {
                        rejected += key
                    } else {
                        if (text.isEmpty()) edit.remove("$sourceId.$key") else edit.putString("$sourceId.$key", text)
                        changed = true
                    }
                }
                SUSPICIOUS -> {
                    val on = primitive?.takeIf { !it.isString }?.booleanOrNull
                    if (on == null) rejected += key else {
                        edit.putBoolean("$sourceId.$key", on)
                        changed = true
                    }
                }
                else -> rejected += key
            }
        }
        if (changed) {
            edit.apply()
            onChanged()
        }
        val domain = value(sourceId, DOMAIN) as? String
        val agent = value(sourceId, USER_AGENT) as? String
        val suspicious = value(sourceId, SUSPICIOUS) as? Boolean ?: false
        return buildJsonObject {
            put("preferences", buildJsonArray {
                add(text(DOMAIN, "Domain", domain ?: defaultDomain, "The site's host name, without https://. Empty uses the parser's own.", domain ?: defaultDomain))
                add(text(USER_AGENT, "User agent", agent, "Sent with the parser's requests. Empty uses the app's.", agent))
                add(buildJsonObject {
                    put("type", "switch")
                    put("key", SUSPICIOUS)
                    put("title", "Show suspicious content")
                    put("summary", "Lets the parser list content it marks as suspicious.")
                    put("enabled", true)
                    put("visible", true)
                    put("value", suspicious)
                })
            })
            put("rejected", JsonArray(rejected.map(::JsonPrimitive)))
        }
    }

    private fun text(key: String, title: String, summary: String?, message: String, value: String?) = buildJsonObject {
        put("type", "editText")
        put("key", key)
        put("title", title)
        put("summary", summary?.takeIf { it.isNotEmpty() } ?: message)
        put("enabled", true)
        put("visible", true)
        put("value", value.orEmpty())
        put("dialogTitle", title)
        put("dialogMessage", message)
    }

    companion object {
        const val DOMAIN = "domain"
        const val USER_AGENT = "user_agent"
        const val SUSPICIOUS = "show_suspicious"
    }
}
