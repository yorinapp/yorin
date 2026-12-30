package mihon.feature.suggestions

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

/** The caches of `docs/suggestions.md` (outside backups): a JSON payload that lives [Suggestions.ttl] seconds. */
interface SuggestionsCache {
    fun get(key: String, now: Long): String?
    fun put(key: String, payload: String, ttl: Long, now: Long)
}

class MemorySuggestionsCache : SuggestionsCache {
    private data class Entry(val storedAt: Long, val ttl: Long, val payload: String)

    private val entries = mutableMapOf<String, Entry>()

    override fun get(key: String, now: Long): String? =
        entries[key]?.takeIf { Suggestions.isFresh(it.storedAt, now, it.ttl) }?.payload

    override fun put(key: String, payload: String, ttl: Long, now: Long) {
        entries[key] = Entry(now, ttl, payload)
    }
}

@Serializable
private data class StoredEntry(val storedAt: Long, val ttl: Long, val payload: String)

/** [SuggestionsCache] in an app-state preference, so it survives launches without joining backups or sync. */
class PreferenceSuggestionsCache(preferenceStore: PreferenceStore, private val json: Json) : SuggestionsCache {
    private val store = preferenceStore.getObjectFromString(
        key = Preference.appStateKey("suggestions_cache_v1"),
        defaultValue = emptyMap<String, StoredEntry>(),
        serializer = { json.encodeToString(it) },
        deserializer = {
            runCatching { json.decodeFromString<Map<String, StoredEntry>>(it) }.getOrDefault(emptyMap())
        },
    )

    override fun get(key: String, now: Long): String? =
        store.get()[key]?.takeIf { Suggestions.isFresh(it.storedAt, now, it.ttl) }?.payload

    override fun put(key: String, payload: String, ttl: Long, now: Long) {
        val fresh = store.get().filterValues { Suggestions.isFresh(it.storedAt, now, it.ttl) }
        store.set(
            (fresh + (key to StoredEntry(now, ttl, payload))).entries.sortedByDescending { it.value.storedAt }
                .take(MAX_ENTRIES).associate { it.key to it.value },
        )
    }

    private companion object {
        const val MAX_ENTRIES = 200
    }
}
