package mihon.feature.queue

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.combine
import kotlinx.serialization.json.Json
import mihon.feature.common.utils.parseSeriesKey
import mihon.feature.common.utils.seriesKey
import mihon.feature.habits.ReadingPlan
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.domain.manga.interactor.GetMangaByUrlAndSourceId
import tachiyomi.domain.manga.model.Manga

/** The user-ordered "Up next" queue across series, as series keys. */
@Inject
@SingleIn(AppScope::class)
class BingeQueue(
    preferenceStore: PreferenceStore,
    json: Json,
    private val getMangaByUrlAndSourceId: GetMangaByUrlAndSourceId,
) {

    private val preference = preferenceStore.getObjectFromString(
        key = "binge_queue",
        defaultValue = emptyList<String>(),
        serializer = { json.encodeToString(it) },
        deserializer = { runCatching { json.decodeFromString<List<String>>(it) }.getOrDefault(emptyList()) },
    )

    private val counts = preferenceStore.getObjectFromString(
        key = "binge_daily_counts",
        defaultValue = emptyMap<String, Int>(),
        serializer = { json.encodeToString<Map<String, Int>>(it.toSortedMap()) },
        deserializer = { runCatching { json.decodeFromString<Map<String, Int>>(it) }.getOrDefault(emptyMap()) },
    )

    fun changes(): Flow<List<String>> = preference.changes()

    /** Chapters a day per series key, read through [ReadingPlan.dailyCount] and only for queued series. */
    fun countsChanges(): Flow<Map<String, Int>> = combine(preference.changes(), counts.changes()) { queue, stored ->
        planCounts(queue, stored)
    }

    fun counts(): Map<String, Int> = planCounts(get(), counts.get())

    /** Sets the chapters a day of [key], or takes the series out of today's plan with null. */
    fun setCount(key: String, count: Int?) {
        val stored = counts.get() - key
        counts.set(ReadingPlan.dailyCount(count)?.let { stored + (key to it) } ?: stored)
    }

    /**
     * Merges a backup's queue: the device's order stays, series it lacks are appended, and a count fills in only
     * where the device has none.
     */
    fun merge(entries: List<Pair<String, Int?>>) {
        val queue = get()
        preference.set(queue + entries.map { it.first }.filter { it !in queue }.distinct())
        val stored = counts.get()
        val added = entries.mapNotNull { (key, count) -> ReadingPlan.dailyCount(count)?.let { key to it } }
            .filter { it.first !in stored }
            .toMap()
        if (added.isNotEmpty()) counts.set(stored + added)
    }

    private fun planCounts(queue: List<String>, stored: Map<String, Int>): Map<String, Int> =
        queue.mapNotNull { key -> ReadingPlan.dailyCount(stored[key])?.let { key to it } }.toMap()

    fun get(): List<String> = preference.get()

    fun contains(manga: Manga): Boolean = manga.seriesKey in get()

    fun add(manga: List<Manga>) {
        val queue = get()
        preference.set(queue + manga.map { it.seriesKey }.filter { it !in queue }.distinct())
    }

    fun remove(key: String) {
        preference.set(get() - key)
        counts.set(counts.get() - key)
    }

    fun toggle(manga: Manga) {
        if (contains(manga)) remove(manga.seriesKey) else add(listOf(manga))
    }

    fun move(from: Int, to: Int) {
        val queue = get().toMutableList()
        if (from !in queue.indices || to !in queue.indices) return
        queue.add(to, queue.removeAt(from))
        preference.set(queue)
    }

    /** The queued series in order, taken from [known] when there and looked up otherwise. */
    suspend fun resolve(keys: List<String>, known: List<Manga>): List<Manga> {
        val byKey = known.associateBy { it.seriesKey }
        return keys.mapNotNull { key ->
            byKey[key] ?: parseSeriesKey(key)?.let { (source, url) -> getMangaByUrlAndSourceId.await(url, source) }
        }
    }

    companion object {
        /** The entry to offer once the series [finished] has nothing left to read. */
        fun nextAfter(queue: List<String>, finished: String): String? = queue.firstOrNull { it != finished }
    }
}
