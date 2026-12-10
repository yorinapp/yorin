package mihon.feature.novels.runtime

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mihon.feature.media.runtime.MediaRepoFetcher
import shiori.domain.novel.repository.NovelSourceRepoRepository
import java.io.Closeable

/**
 * Repositories, installs, updates and loaded plugins. Repositories are saved in `novel_source_repo`, installed plugins
 * live in the [NovelPluginStore], and a plugin's context is created on first use and kept until it is replaced.
 */
class NovelSourceManager(
    private val repos: NovelSourceRepoRepository,
    private val store: NovelPluginStore,
    private val fetcher: MediaRepoFetcher,
    private val scripts: () -> NovelScripts,
    storage: (pluginId: String) -> NovelPluginStorage,
    private val environment: NovelHostEnvironment,
) : Closeable {

    private val storages = HashMap<String, NovelPluginStorage>()
    private val storageFor: (
        String,
    ) -> NovelPluginStorage = { id -> synchronized(storages) { storages.getOrPut(id) { storage(id) } } }
    private val mutex = Mutex()
    private val loaded = java.util.concurrent.ConcurrentHashMap<Long, NovelPlugin>()

    /** Fetches [url] and remembers it when it is a plugin index. */
    suspend fun addRepository(url: String): NovelRepoIndex {
        val address = url.trim()
        val index = try {
            fetchIndex(address)
        } catch (e: NovelRuntimeException.Challenge) {
            // A repository behind a browser check is still added: its row offers the check, and the list fills in
            // once the user has passed it.
            repos.save(address, NovelRepoParser.displayName(address))
            throw e
        }
        repos.save(index.url, index.name)
        return index
    }

    suspend fun removeRepository(url: String) = repos.remove(url)

    suspend fun fetchIndex(url: String): NovelRepoIndex =
        NovelRepoParser.parse(url, fetcher.fetch(url).toString(Charsets.UTF_8))

    /** The entries of every saved repository; one that cannot be fetched is skipped and named in `failures`. */
    suspend fun allIndexes(): Pair<List<NovelRepoIndex>, Map<String, String>> {
        val (indexes, errors) = allIndexResults()
        return indexes to errors.mapValues { it.value.message ?: it.value.toString() }
    }

    /** Like [allIndexes], with each failure itself (a repository behind a check has a `Challenge`). */
    suspend fun allIndexResults(): Pair<List<NovelRepoIndex>, Map<String, Exception>> {
        val indexes = ArrayList<NovelRepoIndex>()
        val failures = LinkedHashMap<String, Exception>()
        repos.getAll().forEach { repo ->
            try {
                indexes += fetchIndex(repo.url)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failures[repo.url] = e
            }
        }
        return indexes to failures
    }

    fun installed(): NovelPluginStore.Scan = store.scan()

    /** The hosts the running plugin of [sourceId] has requested; empty when it is not loaded. */
    fun requestedHosts(sourceId: Long): Set<String> = loaded[sourceId]?.requestedHosts().orEmpty()

    /** The persistent store of one plugin (`@libs/storage`), the same instance the running plugin reads. */
    fun storageOf(pluginId: String): NovelPluginStorage = storageFor(pluginId)

    /** Downloads [entry]'s script; it must load before it is kept. */
    suspend fun install(entry: NovelRepoEntry): InstalledNovelPlugin = mutex.withLock {
        val script = fetcher.fetch(entry.scriptUrl)
        NovelPlugin.load(
            scripts(),
            script.toString(Charsets.UTF_8),
            entry.pluginId,
            storageFor(entry.pluginId),
            environment,
        )
            .close()
        val record = store.install(entry, script)
        loaded.remove(record.sourceId)?.close()
        record
    }

    suspend fun uninstall(plugin: InstalledNovelPlugin) = mutex.withLock {
        loaded.remove(plugin.sourceId)?.close()
        store.remove(plugin)
        storageFor(plugin.pluginId).clear()
    }

    suspend fun updates(): List<Pair<InstalledNovelPlugin, NovelRepoEntry>> =
        NovelPluginStore.updates(store.installed(), allIndexes().first)

    /** The running plugin for a source id; throws [NovelRuntimeException.NotInstalled], `Integrity` or `Load`. */
    suspend fun plugin(sourceId: Long): NovelPlugin = mutex.withLock {
        loaded[sourceId]?.let { return it }
        val scan = store.scan()
        val record = scan.valid.firstOrNull { it.sourceId == sourceId }
            ?: scan.corrupt.firstOrNull {
                it.sourceId == sourceId
            }?.let { throw NovelRuntimeException.Integrity(it.pluginId) }
            ?: throw NovelRuntimeException.NotInstalled(sourceId)
        NovelPlugin.load(scripts(), store.script(record), record.pluginId, storageFor(record.pluginId), environment)
            .also { loaded[sourceId] = it }
    }

    override fun close() {
        loaded.values.forEach { it.close() }
        loaded.clear()
    }
}
