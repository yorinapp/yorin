package mihon.feature.hosts

import android.content.Context
import android.content.pm.PackageManager
import app.yorin.sourcehosts.HostedNovelSource
import app.yorin.sourcehosts.NotLoaded
import app.yorin.sourcehosts.ireader.IReaderEnvironment
import app.yorin.sourcehosts.ireader.IReaderHost
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.awaitSuccess
import ireader.core.prefs.PreferenceStore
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
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.intOrNull
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import okhttp3.CacheControl
import tachiyomi.core.common.util.system.logcat
import java.io.File

/** One extension an IReader repository lists (a Mihon-style entry whose `name` starts `IReader:` or that has a `jar`). */
@Serializable
data class IReaderEntry(
    val pkg: String,
    val name: String,
    val lang: String,
    val version: String,
    val code: Int,
    val nsfw: Boolean,
    /** The file the repository serves the extension as: [apk] under `apk/`, else [jar] under `jar/` (`confirm`). */
    val apk: String?,
    val jar: String?,
    val fileUrl: String,
)

/** IReader repository indexes and extension packages, as pure functions. */
object IReaderIndex {

    /** The extensions of an index body, with each file's address next to the index (layout `confirm`). */
    fun parse(indexUrl: String, body: String): List<IReaderEntry> {
        val root = Json.parseToJsonElement(body.trimStart('\uFEFF').trim()) as? JsonArray
            ?: throw IllegalArgumentException("This is not an IReader repository")
        val base = indexUrl.substringBeforeLast('/') + "/"
        return root.filterIsInstance<JsonObject>().mapNotNull { o ->
            fun text(key: String) = (o[key] as? JsonPrimitive)?.contentOrNull?.ifBlank { null }
            val pkg = text("pkg") ?: return@mapNotNull null
            val raw = text("name").orEmpty()
            val apk = text("apk")
            val jar = text("jar")
            if (!raw.startsWith(PREFIX) && jar == null) return@mapNotNull null
            val file = when {
                apk != null -> "${base}apk/$apk"
                jar != null -> "${base}jar/$jar"
                else -> return@mapNotNull null
            }
            IReaderEntry(
                pkg = pkg,
                name = raw.removePrefix(PREFIX).trim().ifEmpty { pkg },
                lang = text("lang") ?: "all",
                version = text("version") ?: "0",
                code = (o["code"] as? JsonPrimitive)?.intOrNull ?: 0,
                nsfw = (o["nsfw"] as? JsonPrimitive)?.let { it.booleanOrNull ?: (it.intOrNull == 1) } ?: false,
                apk = apk,
                jar = jar,
                fileUrl = file,
            )
        }
    }

    /**
     * The source class names of a package's `source.class` metadata: `;` separated, a leading `.` is relative to the
     * package (`confirm`, as Mihon's extensions do).
     */
    fun sourceClasses(pkg: String, metadata: String?): List<String> = metadata.orEmpty().split(';')
        .map { it.trim() }
        .filter { it.isNotEmpty() }
        .map { if (it.startsWith(".")) pkg + it else it }

    private const val PREFIX = "IReader:"
}

/**
 * IReader repositories and the extensions installed from them. An extension is an APK (or JAR with `classes.dex`)
 * that Yorin loads itself with a DexClassLoader; it is never installed into Android. It lives in
 * `files/ireader/<pkg>/` as `extension.apk` and `meta.json`, and its sources join Novels through [HostedNovelSources].
 */
@Inject
@SingleIn(AppScope::class)
class IReaderManager(
    @AppCoroutineScope private val scope: CoroutineScope,
    private val context: Context,
    private val network: NetworkHelper,
    private val novels: HostedNovelSources,
) {
    @Serializable
    data class Meta(val entry: IReaderEntry, val repoUrl: String, val sourceClasses: List<String>)

    class Installed(val meta: Meta, val sources: List<HostedNovelSource>, val notLoaded: List<NotLoaded>)

    class Offered(val entry: IReaderEntry, val repoUrl: String)

    data class Broken(val pkg: String, val reason: String)

    private val directory = File(context.filesDir, "ireader")
    private val mutex = Mutex()
    private val json = Json { ignoreUnknownKeys = true }
    private val preferences = context.getSharedPreferences("ireader_repos", Context.MODE_PRIVATE)

    private val urls = MutableStateFlow(readRepos())
    private val installedMap = MutableStateFlow<Map<String, Installed>?>(null)
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())
    private val offered = MutableStateFlow<List<Offered>>(emptyList())

    val repositories: StateFlow<List<String>> = urls.asStateFlow()
    val installed: StateFlow<Map<String, Installed>?> = installedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()
    val available: StateFlow<List<Offered>> = offered.asStateFlow()

    init {
        scope.launch(Dispatchers.IO) { loadInstalled() }
    }

    suspend fun addRepository(url: String) = withContext(Dispatchers.IO) {
        val address = url.trim()
        if (address in urls.value) return@withContext
        fetchIndex(address)
        saveRepos(urls.value + address)
        refresh()
    }

    fun restoreRepositories(new: List<String>) {
        if (new.isEmpty()) return
        saveRepos(urls.value + new)
        scope.launch(Dispatchers.IO) {
            try {
                refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a restored IReader repository" }
            }
        }
    }

    /** Forgets a repository; extensions installed from it stay installed. */
    fun removeRepository(url: String) {
        saveRepos(urls.value - url)
        offered.update { list -> list.filter { it.repoUrl != url } }
    }

    suspend fun refresh() = withContext(Dispatchers.IO) {
        val all = mutableListOf<Offered>()
        var failure: Exception? = null
        for (url in urls.value) {
            try {
                fetchIndex(url).forEach { all += Offered(it, url) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failure = failure ?: e
            }
        }
        offered.value = all.distinctBy { it.entry.pkg }
        failure?.let { throw it }
    }

    /** The saved preferences of each source class of [pkg], by class name: what the extension has stored. */
    fun preferences(pkg: String): Map<String, android.content.SharedPreferences> =
        installedMap.value?.get(pkg)?.meta?.sourceClasses.orEmpty().associateWith {
            context.getSharedPreferences("ireader_$it", Context.MODE_PRIVATE)
        }

    fun hasUpdate(installed: Installed): Boolean =
        offered.value.any { it.entry.pkg == installed.meta.entry.pkg && it.entry.code > installed.meta.entry.code }

    /** Downloads [offer]'s file, loads it once (a file Android cannot run is refused in words) and keeps it. */
    suspend fun install(offer: Offered) = withContext(Dispatchers.IO) {
        val entry = offer.entry
        val data = download(entry.fileUrl)
        mutex.withLock {
            val folder = File(directory, entry.pkg)
            val file = File(folder, FILE)
            file.setWritable(true)
            HostFiles.writeAtomically(file, data)
            try {
                val classes = sourceClassesOf(file, entry.pkg)
                val meta = Meta(entry, offer.repoUrl, classes)
                val installed = load(meta, file)
                if (installed.sources.isEmpty()) {
                    error(installed.notLoaded.firstOrNull()?.reason ?: "This extension has no IReader sources")
                }
                HostFiles.writeAtomically(
                    File(folder, META),
                    json.encodeToString(Meta.serializer(), meta).toByteArray(),
                )
                replace(entry.pkg, installed)
            } catch (e: Throwable) {
                if (installedMap.value.orEmpty()[entry.pkg] == null) folder.deleteRecursively()
                throw e
            }
        }
    }

    suspend fun uninstall(pkg: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            File(directory, pkg).apply { listFiles()?.forEach { it.setWritable(true) } }.deleteRecursively()
            replace(pkg, null)
        }
    }

    @Suppress("DEPRECATION")
    private fun sourceClassesOf(file: File, pkg: String): List<String> {
        val info = context.packageManager.getPackageArchiveInfo(file.absolutePath, PackageManager.GET_META_DATA)
        val raw = info?.applicationInfo?.metaData?.getString("source.class")
        return IReaderIndex.sourceClasses(info?.packageName ?: pkg, raw)
    }

    private fun load(meta: Meta, file: File): Installed {
        val kind = HostFiles.kind(file)
        require(kind == HostFileKind.DEX) { HostFiles.refusal(kind) }
        val loader = HostFiles.loader(file, File(context.codeCacheDir, "ireader/${meta.entry.pkg}"))
        val result = IReaderHost.load(
            loader,
            meta.sourceClasses,
            IReaderEnvironment(network.client) { sourceClass -> SharedPreferenceStore(context, sourceClass) },
        )
        return Installed(meta, result.sources, result.notLoaded)
    }

    private fun loadInstalled() {
        val loaded = mutableMapOf<String, Installed>()
        val broken = mutableMapOf<String, Broken>()
        directory.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
            val pkg = folder.name
            try {
                val meta = json.decodeFromString(Meta.serializer(), File(folder, META).readText())
                loaded[pkg] = load(meta, File(folder, FILE))
            } catch (e: Throwable) {
                logcat(LogPriority.ERROR, e) { "Couldn't load IReader extension $pkg" }
                broken[pkg] = Broken(pkg, e.message ?: e.toString())
            }
        }
        brokenMap.value = broken
        installedMap.value = loaded
        publish()
    }

    private fun replace(pkg: String, installed: Installed?) {
        installedMap.update { map ->
            if (installed ==
                null
            ) {
                map.orEmpty() - pkg
            } else {
                map.orEmpty() + (pkg to installed)
            }
        }
        brokenMap.update { it - pkg }
        publish()
    }

    private fun publish() {
        novels.update(
            IReaderHost.FORMAT,
            installedMap.value.orEmpty().values.flatMap { installed ->
                installed.sources.map {
                    HostedNovelSources.Entry(
                        format = IReaderHost.FORMAT,
                        key = installed.meta.entry.pkg,
                        plugin = HostedNovelPlugin(it),
                        version = installed.meta.entry.version,
                        repository = installed.meta.repoUrl,
                    )
                }
            },
        )
    }

    private suspend fun fetchIndex(url: String): List<IReaderEntry> {
        val body = download(url).decodeToString()
        val entries = try {
            IReaderIndex.parse(url, body)
        } catch (e: Exception) {
            throw IllegalArgumentException("This is not an IReader repository (a list of extensions)", e)
        }
        require(entries.isNotEmpty()) { "This repository lists no IReader extensions" }
        return entries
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
        const val FILE = "extension.apk"
        const val META = "meta.json"
    }
}

/** An IReader source's preference store, kept in the app's shared preferences under the source class. */
class SharedPreferenceStore(context: Context, sourceClass: String) : PreferenceStore {
    private val prefs = context.getSharedPreferences("ireader_$sourceClass", Context.MODE_PRIVATE)
    override fun getString(key: String, defaultValue: String): String =
        prefs.getString(key, defaultValue) ?: defaultValue
    override fun getInt(key: String, defaultValue: Int): Int = prefs.getInt(key, defaultValue)
    override fun getBoolean(key: String, defaultValue: Boolean): Boolean = prefs.getBoolean(key, defaultValue)
    override fun putString(key: String, value: String) = prefs.edit().putString(key, value).apply()
}
