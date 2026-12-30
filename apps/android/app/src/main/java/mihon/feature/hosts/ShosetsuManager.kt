package mihon.feature.hosts

import android.content.Context
import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.shosetsu.ShosetsuHost
import app.yorin.sourcehosts.shosetsu.ShosetsuLibrary
import app.yorin.sourcehosts.shosetsu.ShosetsuRepo
import app.yorin.sourcehosts.shosetsu.ShosetsuRepoEntry
import app.yorin.sourcehosts.shosetsu.ShosetsuRepoParser
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import okhttp3.CacheControl
import tachiyomi.core.common.util.system.logcat
import java.io.File

/**
 * Shosetsu repositories, and the Lua extensions installed from them. A repository (`index.json` with `scripts` and
 * `libraries`) is saved by address; an installed extension lives in `files/shosetsu/<id>/` as `script.lua`,
 * `lib/<name>.lua` and `meta.json`, and runs on luaj through [ShosetsuHost]. Its source joins Novels through
 * [HostedNovelSources].
 */
@Inject
@SingleIn(AppScope::class)
class ShosetsuManager(
    @AppCoroutineScope private val scope: CoroutineScope,
    private val context: Context,
    private val network: NetworkHelper,
    private val novels: HostedNovelSources,
) {
    @Serializable
    data class Meta(val entry: ShosetsuRepoEntry, val repoUrl: String)

    class Installed(val meta: Meta, val source: HostedNovelSource)

    /** What a repository lists, with the repository it came from and the libraries it shares. */
    class Offered(val entry: ShosetsuRepoEntry, val repo: ShosetsuRepo)

    data class Broken(val id: String, val reason: String)

    private val directory = File(context.filesDir, "shosetsu")
    private val mutex = Mutex()
    private val json = Json { ignoreUnknownKeys = true }
    private val preferences = context.getSharedPreferences("shosetsu_repos", Context.MODE_PRIVATE)

    private val urls = MutableStateFlow(readRepos())
    private val installedMap = MutableStateFlow<Map<String, Installed>?>(null)
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())
    private val offered = MutableStateFlow<List<Offered>>(emptyList())

    /** The repository addresses the user added; none are built in. */
    val repositories: StateFlow<List<String>> = urls.asStateFlow()

    /** Null until the installed extensions have loaded. */
    val installed: StateFlow<Map<String, Installed>?> = installedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()
    val available: StateFlow<List<Offered>> = offered.asStateFlow()

    init {
        scope.launch(Dispatchers.IO) { loadInstalled() }
    }

    /** Adds a repository by the address of its `index.json`, after checking that it is one. */
    suspend fun addRepository(url: String) = withContext(Dispatchers.IO) {
        val address = url.trim()
        if (address in urls.value) return@withContext
        fetchRepo(address)
        saveRepos(urls.value + address)
        refresh()
    }

    /** Repositories from a backup, added without checking (a restore may run offline). [new] are all new. */
    fun restoreRepositories(new: List<String>) {
        if (new.isEmpty()) return
        saveRepos(urls.value + new)
        scope.launch(Dispatchers.IO) {
            try {
                refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a restored Shosetsu repository" }
            }
        }
    }

    /** Forgets a repository; extensions installed from it stay installed. */
    fun removeRepository(url: String) {
        saveRepos(urls.value - url)
        offered.update { list -> list.filter { it.repo.url != url } }
    }

    /** Reads every repository again; one that fails doesn't hide the others, and the first failure is rethrown. */
    suspend fun refresh() = withContext(Dispatchers.IO) {
        val all = mutableListOf<Offered>()
        var failure: Exception? = null
        for (url in urls.value) {
            try {
                val repo = fetchRepo(url)
                repo.scripts.forEach { all += Offered(it, repo) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failure = failure ?: e
            }
        }
        offered.value = all
        failure?.let { throw it }
    }

    fun hasUpdate(installed: Installed): Boolean = offered.value.any {
        it.entry.id == installed.meta.entry.id &&
            ShosetsuVersions.isNewer(it.entry.version, installed.meta.entry.version)
    }

    /**
     * Downloads [offer]'s script and the libraries it needs, checks its `md5` when the repository gives one, loads it
     * once (so a script that cannot run is refused in words) and keeps it.
     */
    suspend fun install(offer: Offered) = withContext(Dispatchers.IO) {
        val entry = offer.entry
        val script = download(entry.scriptUrl)
        entry.md5?.let { expected ->
            check(ShosetsuChecksum.matches(script, expected)) {
                "${entry.name} doesn't match the checksum its repository lists"
            }
        }
        val libraries = fetchLibraries(script.decodeToString(), offer.repo)
        mutex.withLock {
            val folder = File(directory, entry.id.toString())
            val loaded = load(entry, script.decodeToString(), libraries)
            folder.deleteRecursively()
            HostFiles.writeAtomically(File(folder, SCRIPT), script)
            libraries.forEach { (name, text) ->
                HostFiles.writeAtomically(File(folder, "lib/$name.lua"), text.toByteArray())
            }
            val meta = Meta(entry, offer.repo.url)
            HostFiles.writeAtomically(File(folder, META), json.encodeToString(Meta.serializer(), meta).toByteArray())
            replace(entry.id.toString(), Installed(meta, loaded))
        }
    }

    suspend fun uninstall(id: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            File(directory, id).deleteRecursively()
            replace(id, null)
        }
    }

    private suspend fun fetchLibraries(script: String, repo: ShosetsuRepo): Map<String, String> {
        val found = LinkedHashMap<String, String>()
        val queue = ArrayDeque(ShosetsuRequires.names(script))
        while (queue.isNotEmpty()) {
            val name = queue.removeFirst()
            if (name in found) continue
            val library: ShosetsuLibrary = repo.libraries.firstOrNull { it.name == name } ?: continue
            val text = download(library.url).decodeToString()
            found[name] = text
            queue += ShosetsuRequires.names(text)
        }
        return found
    }

    private fun load(entry: ShosetsuRepoEntry, script: String, libraries: Map<String, String>): HostedNovelSource {
        val result = ShosetsuHost.load(script, network.client, { libraries[it] }, entry.lang)
        return result.source ?: error(result.notLoaded?.reason ?: "This Shosetsu extension cannot run")
    }

    private fun loadInstalled() {
        val loaded = mutableMapOf<String, Installed>()
        val broken = mutableMapOf<String, Broken>()
        directory.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
            val id = folder.name
            try {
                val meta = json.decodeFromString(Meta.serializer(), File(folder, META).readText())
                val libraries = File(folder, "lib").listFiles().orEmpty()
                    .filter { it.name.endsWith(".lua") }
                    .associate { it.name.removeSuffix(".lua") to it.readText() }
                loaded[id] = Installed(meta, load(meta.entry, File(folder, SCRIPT).readText(), libraries))
            } catch (e: Throwable) {
                logcat(LogPriority.ERROR, e) { "Couldn't load Shosetsu extension $id" }
                broken[id] = Broken(id, e.message ?: e.toString())
            }
        }
        brokenMap.value = broken
        installedMap.value = loaded
        publish()
    }

    private fun replace(id: String, installed: Installed?) {
        installedMap.update { map -> if (installed == null) map.orEmpty() - id else map.orEmpty() + (id to installed) }
        brokenMap.update { it - id }
        publish()
    }

    private fun publish() {
        novels.update(
            ShosetsuHost.FORMAT,
            installedMap.value.orEmpty().values.map {
                HostedNovelSources.Entry(
                    format = ShosetsuHost.FORMAT,
                    key = it.meta.entry.id.toString(),
                    plugin = HostedNovelPlugin(it.source),
                    version = it.meta.entry.version,
                    repository = it.meta.repoUrl,
                )
            },
        )
    }

    private suspend fun fetchRepo(url: String): ShosetsuRepo {
        val body = download(url).decodeToString()
        return try {
            ShosetsuRepoParser.parse(url, body)
        } catch (e: Exception) {
            throw IllegalArgumentException("This is not a Shosetsu repository (no index.json with scripts)", e)
        }
    }

    private suspend fun download(url: String): ByteArray =
        network.client.newCall(GET(url, cache = CacheControl.FORCE_NETWORK)).awaitSuccess().use { it.body.bytes() }

    private fun readRepos(): List<String> =
        preferences.getString(REPOS, null)?.let { json.decodeFromString(ListSerializer(String.serializer()), it) }
            .orEmpty()

    private fun saveRepos(list: List<String>) {
        preferences.edit().putString(REPOS, json.encodeToString(ListSerializer(String.serializer()), list)).apply()
        urls.value = list
    }

    private companion object {
        const val REPOS = "repos"
        const val SCRIPT = "script.lua"
        const val META = "meta.json"
    }
}

/** A repository's `md5` of a script, which holds an MD5 or, in some repositories, a SHA-256. */
object ShosetsuChecksum {
    fun matches(script: ByteArray, expected: String): Boolean =
        HostFiles.hex(if (expected.length == 64) "SHA-256" else "MD5", script).equals(expected, ignoreCase = true)
}

/** The `require("name")` calls (also `Require`, Shosetsu's own name) of a Lua script: the libraries it needs. */
object ShosetsuRequires {
    private val pattern = Regex("""[Rr]equire\s*\(?\s*["']([^"']+)["']""")

    fun names(script: String): List<String> = pattern.findAll(script).map { it.groupValues[1] }.distinct().toList()
}

/** Shosetsu versions are dotted numbers (`1.2.0`). */
object ShosetsuVersions {
    fun isNewer(candidate: String, current: String): Boolean {
        val a = candidate.split('.').map { it.toIntOrNull() ?: 0 }
        val b = current.split('.').map { it.toIntOrNull() ?: 0 }
        for (i in 0 until maxOf(a.size, b.size)) {
            val x = a.getOrElse(i) { 0 }
            val y = b.getOrElse(i) { 0 }
            if (x != y) return x > y
        }
        return false
    }
}
