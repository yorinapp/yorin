package mihon.feature.aidoku

import android.content.Context
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import okhttp3.CacheControl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import tachiyomi.core.common.util.system.logcat
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/**
 * Installs, updates and removes Aidoku sources and keeps the installed ones loaded. A source list (`index.min.json`)
 * names `.aix` packages; each installed one lives in `files/aidoku/<package id>/` as `source.aix`, `manifest.json`
 * (the list entry, the list and the package's SHA-256, re-checked at launch) and `icon.png`. Mirrors the desktop's
 * `manga/aidoku.rs` and iOS.
 */
@Inject
@SingleIn(AppScope::class)
class AidokuManager(
    @AppCoroutineScope private val scope: CoroutineScope,
    private val context: Context,
    private val network: NetworkHelper,
) {
    class Installed internal constructor(
        val entry: AidokuEntry,
        val listUrl: String,
        val source: AidokuSource,
        val icon: File?,
    )

    /** Installed but not loadable (changed on disk, or one this engine can't run), so it can be seen and removed. */
    data class Broken(val id: String, val reason: String)

    private val directory = File(context.filesDir, "aidoku")
    private val mutex = Mutex()

    private val installedMap = MutableStateFlow<Map<String, Installed>?>(null)
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())

    // One state: a list that repeats another's entries changes only who lists them
    private val mergedLists = MutableStateFlow(MergedAidokuLists())
    private val listPreferences = context.getSharedPreferences("aidoku_lists", Context.MODE_PRIVATE)
    private val listUrls = MutableStateFlow(readLists().orEmpty())

    /** List address → what it named when it was last read. */
    @Volatile
    private var catalogs: Map<String, List<AidokuEntry>> = emptyMap()

    /** The source list addresses the user added; none are built in. */
    val repositories: StateFlow<List<String>> = listUrls.asStateFlow()

    /** Null until the installed sources have loaded. */
    val installed: StateFlow<Map<String, Installed>?> = installedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()
    val available: StateFlow<MergedAidokuLists> = mergedLists.asStateFlow()

    val sources: Flow<List<AidokuSource>> = installedMap.filterNotNull().map { map -> map.values.map { it.source } }

    /** False when the engine isn't in this build (an ABI it wasn't built for). */
    val isAvailable: Boolean get() = AidokuNative.available

    init {
        scope.launch(Dispatchers.IO) { loadInstalled() }
    }

    private val host by lazy { AidokuHost(context, network) }

    private fun start() {
        check(AidokuNative.available) { "Aidoku sources are not available on this device" }
        AidokuNative.init(host)
    }

    fun iconFile(sourceId: Long): File? =
        installedMap.value?.values?.firstOrNull { it.source.id == sourceId }?.icon

    /** Adds a source list by the address of its `index.min.json`, after checking that it is one. */
    suspend fun addRepository(url: String) = withContext(Dispatchers.IO) {
        val list = url.trim()
        require(list.toHttpUrlOrNull() != null) { "Not a URL: $list" }
        if (list in listUrls.value) return@withContext
        fetchList(list, reload = true)
        saveLists(listUrls.value + list)
        refresh()
    }

    /** Adds lists from a backup without checking them first (a restore may run offline). [urls] are all new. */
    fun restoreRepositories(urls: List<String>) {
        if (urls.isEmpty()) return
        saveLists(listUrls.value + urls)
        scope.launch(Dispatchers.IO) {
            try {
                refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a restored Aidoku source list" }
            }
        }
    }

    /** Forgets a list; sources installed from it stay installed. */
    suspend fun removeRepository(url: String) = withContext(Dispatchers.IO) {
        saveLists(listUrls.value - url)
        publish(catalogs - url)
    }

    /**
     * Reads every list again; one that fails keeps what it named before, doesn't hide the others, and the first
     * failure is rethrown.
     */
    suspend fun refresh(reload: Boolean = false) = withContext(Dispatchers.IO) {
        val read = mutableMapOf<String, List<AidokuEntry>>()
        var failure: Exception? = null
        for (list in listUrls.value) {
            try {
                read[list] = fetchList(list, reload)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read an Aidoku source list" }
                catalogs[list]?.let { read[list] = it }
                failure = failure ?: e
            }
        }
        publish(read)
        failure?.let { throw it }
    }

    private fun publish(read: Map<String, List<AidokuEntry>>) {
        val merged = mergeAidokuLists(read)
        catalogs = read
        mergedLists.value = merged
    }

    private suspend fun fetchList(url: String, reload: Boolean): List<AidokuEntry> {
        start()
        val request = if (reload) GET(url, cache = CacheControl.FORCE_NETWORK) else GET(url)
        val data = network.client.newCall(request).awaitSuccess().use { it.body.bytes() }
        return aidokuJson.decodeFromString(AidokuList.serializer(), AidokuNative.parseList(data, url)).sources
    }

    private fun readLists(): List<String>? =
        listPreferences.getString(LISTS, null)
            ?.let { aidokuJson.decodeFromString(ListSerializer(String.serializer()), it) }

    private fun saveLists(list: List<String>) {
        listPreferences.edit()
            .putString(LISTS, aidokuJson.encodeToString(ListSerializer(String.serializer()), list))
            .apply()
        listUrls.value = list
    }

    fun hasUpdate(installed: Installed): Boolean =
        mergedLists.value.entries.any { it.id == installed.entry.id && it.version > installed.entry.version }

    /** Downloads, loads once (so a package this engine can't run is refused) and installs [entry]. */
    suspend fun install(entry: AidokuEntry) = withContext(Dispatchers.IO) {
        start()
        val listUrl = mergedLists.value.listedIn[entry.id]?.first() ?: installedMap.value?.get(entry.id)?.listUrl
            ?: error("No source list names ${entry.id}")
        val data = download(entry.packageUrl)
        mutex.withLock {
            val (source, dynamic) = load(data, null)
            if (source.packageId != entry.id) {
                AidokuNative.close(source.id)
                error("The package is ${source.packageId}, not ${entry.id} as the source list says")
            }
            val folder = File(directory, entry.id).apply { mkdirs() }
            File(folder, PACKAGE).writeAtomically(data)
            File(folder, MANIFEST).writeAtomically(
                aidokuJson.encodeToString(
                    AidokuManifest.serializer(),
                    AidokuManifest(entry, listUrl, sha256(data), dynamic),
                ).toByteArray(),
            )
            val icon = File(folder, ICON)
            val iconData = entry.iconUrl?.let { runCatching { download(it) }.getOrNull() }
            if (iconData != null) icon.writeAtomically(iconData) else icon.delete()
            replace(entry.id, Installed(entry, listUrl, source, icon.takeIf { it.exists() }))
        }
    }

    suspend fun uninstall(id: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            File(directory, id).deleteRecursively()
            replace(id, null)
        }
    }

    /** Loads [data] into the engine and starts it once; its dynamic settings are probed unless [known] has them. */
    private fun load(data: ByteArray, known: JsonElement?): Pair<AidokuSource, JsonElement?> {
        val extra = known?.takeIf { it !is JsonNull }?.toString()
        val info = aidokuJson.decodeFromString(AidokuSourceInfo.serializer(), AidokuNative.open(data, extra))
        val dynamic = if (known != null) {
            known
        } else {
            try {
                aidokuJson.parseToJsonElement(AidokuNative.probe(info.id)).also {
                    // The probe found settings the source declares at run time: reload with them
                    if (it is kotlinx.serialization.json.JsonArray && it.isNotEmpty()) {
                        AidokuNative.open(data, it.toString())
                    }
                }
            } catch (e: IOException) {
                AidokuNative.close(info.id)
                throw e
            }
        }
        return AidokuSource(info) { network.client } to dynamic
    }

    private suspend fun loadInstalled() = mutex.withLock {
        val loaded = mutableMapOf<String, Installed>()
        val broken = mutableMapOf<String, Broken>()
        if (isAvailable) {
            start()
            directory.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
                val id = folder.name
                // Throwable: a library that won't load must not keep the app's other sources from loading
                try {
                    val manifest = aidokuJson.decodeFromString(
                        AidokuManifest.serializer(),
                        File(folder, MANIFEST).readText(),
                    )
                    val data = File(folder, PACKAGE).readBytes()
                    check(sha256(data) == manifest.sha256) { "The package changed on disk since it was installed" }
                    val (source, _) = load(data, manifest.dynamicSettings ?: JsonNull)
                    val icon = File(folder, ICON).takeIf { it.exists() }
                    loaded[id] = Installed(manifest.entry, manifest.listUrl, source, icon)
                } catch (e: Throwable) {
                    logcat(LogPriority.ERROR, e) { "Couldn't load Aidoku source $id" }
                    broken[id] = Broken(id, e.message ?: e.toString())
                }
            }
        }
        brokenMap.value = broken
        installedMap.value = loaded
    }

    private fun replace(id: String, installed: Installed?) {
        val previous = installedMap.value?.get(id)
        installedMap.update { map -> if (installed == null) map.orEmpty() - id else map.orEmpty() + (id to installed) }
        brokenMap.update { it - id }
        if (previous != null && previous.source.id != installed?.source?.id) AidokuNative.close(previous.source.id)
    }

    private suspend fun download(url: String): ByteArray =
        network.client.newCall(GET(url, cache = CacheControl.FORCE_NETWORK)).awaitSuccess().use { it.body.bytes() }

    private fun File.writeAtomically(data: ByteArray) {
        val temporary = File(parentFile, "$name.tmp")
        temporary.writeBytes(data)
        if (!temporary.renameTo(this)) {
            temporary.delete()
            throw IllegalStateException("Couldn't write $path")
        }
    }

    companion object {
        private const val LISTS = "lists"
        private const val PACKAGE = "source.aix"
        private const val MANIFEST = "manifest.json"
        private const val ICON = "icon.png"

        fun sha256(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    }
}
