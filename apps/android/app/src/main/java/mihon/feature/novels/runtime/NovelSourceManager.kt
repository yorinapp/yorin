package mihon.feature.novels.runtime

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mihon.feature.hosts.HostedNovelSources
import mihon.feature.media.runtime.MediaRepoFetcher
import mihon.feature.novels.ireader.IReaderEntry
import mihon.feature.novels.tsundoku.TsundokuNovelSources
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
    /** Tsundoku sources of the loaded Mihon extensions; they are listed and read like plugins. */
    private val tsundoku: TsundokuNovelSources = TsundokuNovelSources(),
    /** Shosetsu and IReader sources, installed from their own repositories; listed and read like plugins. */
    private val hosted: HostedNovelSources = HostedNovelSources(),
    /** The pinned `ireader-shim.js`; an IReader source cannot load without it. */
    private val ireaderShim: () -> String = {
        throw NovelRuntimeException.Load("IReader sources are not supported here")
    },
    /**
     * Takes a saved repository whose index turned out to be an IReader index (restored from an older backup's field 6);
     * it is then removed from these repositories (`contracts/fixtures/backup/repo_layout_cases.json`, `novelIndex`).
     */
    private val onIReaderIndex: (String) -> Unit = {},
    /** The pinned `shim-base.js` and `mana-shim.js`; a Mana book source cannot load without them. */
    private val manaShim: () -> Pair<String, String> = {
        throw NovelRuntimeException.Load("Mana book sources are not supported here")
    },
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
                val body = fetcher.fetch(repo.url).toString(Charsets.UTF_8)
                if (isIReaderIndex(repo.url, body)) {
                    onIReaderIndex(repo.url)
                    repos.remove(repo.url)
                    return@forEach
                }
                indexes += NovelRepoParser.parse(repo.url, body)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failures[repo.url] = e
            }
        }
        return indexes to failures
    }

    fun installed(): NovelPluginStore.Scan = store.scan().let { scan ->
        NovelPluginStore.Scan(scan.valid + tsundoku.records() + hosted.records(), scan.corrupt)
    }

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

    /**
     * Adds an IReader JS source: [entry] is the shim's index entry (JSON), [runtime] the list's `runtime.js` (when it has
     * one) and [script] the source's bundle; nothing is kept unless it loads. It is read like an LNReader plugin.
     */
    suspend fun installIReader(
        entry: NovelRepoEntry,
        ireaderEntry: String,
        runtime: String?,
        script: ByteArray,
    ): InstalledNovelPlugin = mutex.withLock {
        val load = IReaderLoad(ireaderShim(), ireaderEntry, runtime)
        NovelPlugin.load(
            scripts(),
            script.toString(Charsets.UTF_8),
            entry.pluginId,
            storageFor(entry.pluginId),
            environment,
            load,
        ).close()
        val record = store.install(entry, script)
        store.writeExtra(record, IREADER_ENTRY, ireaderEntry)
        if (runtime != null) store.writeExtra(record, IREADER_RUNTIME, runtime)
        loaded.remove(record.sourceId)?.close()
        record
    }

    /**
     * Adds a Mana book source (its chapters are documents): [manaEntry] is the `{source, repoUrl}` JSON the shim loads
     * with, [script] the source's bundle; nothing is kept unless it loads. It is read like an LNReader plugin.
     */
    suspend fun installMana(entry: NovelRepoEntry, manaEntry: String, script: ByteArray): InstalledNovelPlugin =
        mutex.withLock {
            val (shimBase, shim) = manaShim()
            NovelPlugin.load(
                scripts(),
                script.toString(Charsets.UTF_8),
                entry.pluginId,
                storageFor(entry.pluginId),
                environment,
                ManaLoad(shimBase, shim, manaEntry),
            ).close()
            val record = store.install(entry, script)
            store.writeExtra(record, MANA_ENTRY, manaEntry)
            loaded.remove(record.sourceId)?.close()
            record
        }

    /** Installed IReader sources whose index lists a newer version; an index that cannot be read is skipped. */
    suspend fun ireaderUpdates(): List<Pair<InstalledNovelPlugin, IReaderEntry>> {
        val mine = store.installed().filter { store.extra(it, IREADER_ENTRY) != null }
        val entries = mine.map { it.repository }.distinct().flatMap { index ->
            try {
                IReaderEntry.parse(index, fetcher.fetch(index).toString(Charsets.UTF_8))
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                emptyList()
            }
        }
        return IReaderEntry.updates(mine, entries, { it.pluginId }, { it.version })
    }

    /** Replaces an installed IReader source with [entry]'s newer version; same id, so its settings stay. */
    suspend fun updateIReader(entry: IReaderEntry): InstalledNovelPlugin {
        val code = fetcher.fetch(entry.jsUrl ?: error("${entry.name} has no code"))
        val runtime = entry.runtimeUrl?.let { fetcher.fetch(it).toString(Charsets.UTF_8) }
        return installIReader(entry.novelEntry(), entry.raw.toString(), runtime, code)
    }

    suspend fun uninstall(plugin: InstalledNovelPlugin) = mutex.withLock {
        if (plugin.ownSourceId != null) {
            throw NovelRuntimeException.Repository("Remove this source with its extension, in Browse > Extensions")
        }
        loaded.remove(plugin.sourceId)?.close()
        store.remove(plugin)
        storageFor(plugin.pluginId).clear()
    }

    suspend fun updates(): List<Pair<InstalledNovelPlugin, NovelRepoEntry>> =
        NovelPluginStore.updates(store.installed(), allIndexes().first)

    /** The running plugin for a source id; throws [NovelRuntimeException.NotInstalled], `Integrity` or `Load`. */
    suspend fun plugin(sourceId: Long): NovelPlugin = mutex.withLock {
        loaded[sourceId]?.let { return it }
        tsundoku.plugin(sourceId)?.let { return it }
        hosted.plugin(sourceId)?.let { return it }
        val scan = store.scan()
        val record = scan.valid.firstOrNull { it.sourceId == sourceId }
            ?: scan.corrupt.firstOrNull {
                it.sourceId == sourceId
            }?.let { throw NovelRuntimeException.Integrity(it.pluginId) }
            ?: throw NovelRuntimeException.NotInstalled(sourceId)
        val ireaderEntry = store.extra(record, IREADER_ENTRY)
        val manaEntry = store.extra(record, MANA_ENTRY)
        val shim = ireaderEntry?.let { IReaderLoad(ireaderShim(), it, store.extra(record, IREADER_RUNTIME)) }
            ?: manaEntry?.let { manaShim().let { (base, mana) -> ManaLoad(base, mana, it) } }
        NovelPlugin.load(
            scripts(),
            store.script(record),
            record.pluginId,
            storageFor(record.pluginId),
            environment,
            shim,
        ).also { loaded[sourceId] = it }
    }

    companion object {
        /** The `ireader` body rule of `contracts/fixtures/sources/format-links.json`. */
        fun isIReaderIndex(url: String, body: String): Boolean =
            mihon.feature.sources.SourceLinks.detectFormat(url, body).format == "ireader"

        private const val IREADER_ENTRY = "ireader.json"
        private const val IREADER_RUNTIME = "ireader-runtime.js"
        private const val MANA_ENTRY = "mana.json"
    }

    override fun close() {
        loaded.values.forEach { it.close() }
        loaded.clear()
    }
}
