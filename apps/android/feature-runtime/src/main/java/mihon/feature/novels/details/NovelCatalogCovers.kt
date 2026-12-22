package mihon.feature.novels.details

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.novels.NovelPreferences

/**
 * The lazy lookup of catalog covers: at most [limit] lookups in flight, in the order they were asked; a key is looked
 * up once (a result, null included, is kept); a failure is not kept, so a later ask tries again.
 */
class LookupQueue<V>(
    private val scope: CoroutineScope,
    val limit: Int,
    private val run: suspend (String) -> V,
    private val done: (String, V) -> Unit,
) {
    private val lock = Any()
    private val results = HashMap<String, V>()
    private val asked = HashSet<String>()
    private val waiting = ArrayDeque<String>()
    private var flying = 0

    val inFlight: Int get() = synchronized(lock) { flying }

    fun ask(key: String) {
        synchronized(lock) {
            if (key in results || key in asked) return
            asked.add(key)
            waiting.addLast(key)
        }
        pump()
    }

    private fun pump() {
        while (true) {
            val key = synchronized(lock) {
                if (flying >= limit || waiting.isEmpty()) return
                flying++
                waiting.removeFirst()
            }
            scope.launch {
                val value = runCatching { run(key) }
                synchronized(lock) {
                    value.onSuccess { results[key] = it }
                    flying--
                    asked.remove(key)
                }
                value.onSuccess { done(key, it) }
                pump()
            }
        }
    }
}

/** Where a card's catalog cover stands. */
data class CatalogCover(
    /** The source is on "Catalog first". */
    val catalogFirst: Boolean = false,
    val url: String? = null,
    val pending: Boolean = false,
) {
    companion object {
        val Off = CatalogCover()
    }
}

/**
 * "Covers: Catalog first" for cards (`docs/NOVELS_PLAN.md`, "Details from catalogs"). Sources on the default never
 * look anything up. For the others a card asks when it appears; two lookups run at a time and each novel is asked once.
 */
@Inject
@SingleIn(AppScope::class)
class NovelCatalogCovers(
    private val preferences: NovelPreferences,
    private val service: NovelDetailsService,
) {
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val modes: StateFlow<Set<String>> = preferences.catalogFirstSources.stateIn(scope)

    /** `<source id>|<url>` to the catalog cover, null for "no match". */
    val found = MutableStateFlow<Map<String, String?>>(emptyMap())

    private val queue = LookupQueue<String?>(
        scope,
        NovelDetailsRules.MAX_IN_FLIGHT,
        run = { key ->
            val at = key.indexOf('|')
            val titleAt = key.indexOf('\u0000')
            val sourceId = key.substring(0, at).toLong()
            service.catalogCover(sourceId, key.substring(at + 1, titleAt), key.substring(titleAt + 1))
        },
        done = { key, cover -> found.update { it + (key.substringBefore('\u0000') to cover) } },
    )

    fun isCatalogFirst(sourceId: Long) = sourceId.toString() in modes.value

    fun setCatalogFirst(sourceId: Long, catalogFirst: Boolean) {
        val id = sourceId.toString()
        val current = preferences.catalogFirstSources.get()
        preferences.catalogFirstSources.set(if (catalogFirst) current + id else current - id)
        found.value = emptyMap()
    }

    /** The card for this novel became visible. */
    fun visible(sourceId: Long, url: String, title: String) {
        if (isCatalogFirst(sourceId)) queue.ask("$sourceId|$url\u0000$title")
    }

    fun cover(sourceId: Long, url: String, all: Map<String, String?>, catalogFirst: Boolean): CatalogCover {
        if (!catalogFirst) return CatalogCover.Off
        val key = "$sourceId|$url"
        return if (key in all) CatalogCover(true, all[key]) else CatalogCover(true, null, pending = true)
    }
}
