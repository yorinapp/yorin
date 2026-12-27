package mihon.feature.hosts

import android.content.Context
import app.yorin.sourcehosts.NotLoaded
import app.yorin.sourcehosts.SourceIds
import app.yorin.sourcehosts.kotatsu.KotatsuBridgeFactory
import app.yorin.sourcehosts.kotatsu.KotatsuEnvironment
import app.yorin.sourcehosts.kotatsu.KotatsuHost
import app.yorin.sourcehosts.kotatsu.KotatsuLoadResult
import app.yorin.sourcehosts.kotatsu.bridge.YorinKotatsuBridge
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
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import okhttp3.CacheControl
import tachiyomi.core.common.util.system.logcat
import java.io.File

/**
 * Kotatsu parser files the user added: each is a JAR (or APK) with `classes.dex` that Yorin runs on its own
 * `MangaLoaderContext` and lists as manga sources (`contracts/source-shims/README.md`, Kotatsu). A file lives in
 * `files/kotatsu/<key>.jar` with its address in `files.json`; the dex loads through [HostFiles.loader] with the app as
 * parent, so the parsers link against the host's API declaration.
 */
@Inject
@SingleIn(AppScope::class)
class KotatsuManager(
    @AppCoroutineScope private val scope: CoroutineScope,
    private val context: Context,
    private val network: NetworkHelper,
) {
    @Serializable
    data class Stored(val url: String, val file: String)

    class Installed(
        val stored: Stored,
        val sources: List<HostedCatalogueSource>,
        val notLoaded: List<NotLoaded>,
    )

    /** An added file that could not be loaded, so it can be seen and removed. */
    data class Broken(val stored: Stored, val reason: String)

    private val headless = HeadlessJs(context) { network.defaultUserAgentProvider() }
    private val directory = File(context.filesDir, "kotatsu")
    private val index = File(directory, "files.json")
    private val mutex = Mutex()
    private val json = Json { ignoreUnknownKeys = true }
    private val settings = context.getSharedPreferences("kotatsu_settings", Context.MODE_PRIVATE)

    private val installedMap = MutableStateFlow<Map<String, Installed>?>(null)
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())

    /** Null until the added files have loaded. */
    val installed: StateFlow<Map<String, Installed>?> = installedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()

    /** The addresses of the files the user added, for backups. */
    val addresses: List<String> get() = stored().map { it.url }

    val sources: Flow<List<HostedCatalogueSource>> =
        installedMap.filterNotNull().map { map -> map.values.flatMap { it.sources } }

    init {
        scope.launch(Dispatchers.IO) { loadInstalled() }
    }

    /** Downloads the file at [url], loads it once (so one Android cannot run is refused in words) and keeps it. */
    suspend fun add(url: String): Installed = withContext(Dispatchers.IO) {
        val address = url.trim()
        val bytes = network.client.newCall(GET(address, cache = CacheControl.FORCE_NETWORK)).awaitSuccess()
            .use { it.body.bytes() }
        mutex.withLock {
            val stored = Stored(address, "${HostFiles.key(address)}.jar")
            val file = File(directory, stored.file)
            HostFiles.writeAtomically(file, bytes)
            val installed = try {
                load(stored, file)
            } catch (e: Throwable) {
                file.delete()
                throw e
            }
            if (installed.sources.isEmpty()) {
                file.delete()
                val why = installed.notLoaded.firstOrNull()?.reason
                throw IllegalStateException(why ?: "This file has no Kotatsu parsers")
            }
            writeIndex(stored().filter { it.url != address } + stored)
            installedMap.value = installedMap.value.orEmpty() + (stored.file to installed)
            brokenMap.value = brokenMap.value - stored.file
            installed
        }
    }

    /** Addresses from a backup; each is fetched in the background and one that fails is skipped. */
    fun restore(urls: List<String>) {
        if (urls.isEmpty()) return
        scope.launch(Dispatchers.IO) {
            for (url in urls) {
                try {
                    add(url)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    logcat(LogPriority.WARN, e) { "Couldn't restore a Kotatsu parser file" }
                }
            }
        }
    }

    suspend fun remove(file: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            File(directory, file).apply { setWritable(true) }.delete()
            writeIndex(stored().filter { it.file != file })
            installedMap.value = installedMap.value.orEmpty() - file
            brokenMap.value = brokenMap.value - file
        }
    }

    /** The parser's own setting the user changed (`domain`), or null for the parser's default. */
    fun setting(sourceId: Long, key: String): String? =
        settings.getString("$sourceId.$key", null)?.takeIf { it.isNotBlank() }

    fun setSetting(sourceId: Long, key: String, value: String?) = settings.edit().apply {
        if (value.isNullOrBlank()) remove("$sourceId.$key") else putString("$sourceId.$key", value.trim())
    }.apply()

    private fun environment() = KotatsuEnvironment(
        httpClient = network.client,
        userAgent = network.defaultUserAgentProvider(),
        setting = { name, key -> setting(SourceIds.of(KotatsuHost.FORMAT, name), key) },
        evaluateJs = { script -> headless.evaluate(script) },
    )

    private fun load(stored: Stored, file: File): Installed {
        val kind = HostFiles.kind(file)
        require(kind == HostFileKind.DEX) { HostFiles.refusal(kind) }
        val loader = HostFiles.loader(file, File(context.codeCacheDir, "kotatsu/${stored.file}"))
        val names = HostFiles.classNames(file).filterNot { it.startsWith(API) && !it.contains(".site.") }
        val bridge: KotatsuBridgeFactory = YorinKotatsuBridge()
        val result: KotatsuLoadResult = bridge.create(environment(), names, loader)
        val sources = result.sources.map { hosted ->
            HostedCatalogueSource(
                hosted,
                baseClient = { network.client },
                settings = HostedCatalogueSource.Settings(
                    keys = listOf("domain"),
                    get = { key -> setting(hosted.info.id, key) },
                    set = { key, value -> setSetting(hosted.info.id, key, value) },
                ),
            )
        }
        return Installed(stored, sources, result.notLoaded)
    }

    private fun loadInstalled() {
        val loaded = mutableMapOf<String, Installed>()
        val broken = mutableMapOf<String, Broken>()
        for (stored in stored()) {
            // Throwable: a file that won't load must not keep the app's other sources from loading
            try {
                loaded[stored.file] = load(stored, File(directory, stored.file))
            } catch (e: Throwable) {
                logcat(LogPriority.ERROR, e) { "Couldn't load Kotatsu parser file ${stored.file}" }
                broken[stored.file] = Broken(stored, e.message ?: e.toString())
            }
        }
        brokenMap.value = broken
        installedMap.value = loaded
    }

    private fun stored(): List<Stored> = try {
        if (index.exists()) {
            json.decodeFromString(
                ListSerializer(Stored.serializer()),
                index.readText(),
            )
        } else {
            emptyList()
        }
    } catch (_: Exception) {
        emptyList()
    }

    private fun writeIndex(list: List<Stored>) =
        HostFiles.writeAtomically(index, json.encodeToString(ListSerializer(Stored.serializer()), list).toByteArray())

    private companion object {
        const val API = "org.koitharu.kotatsu.parsers."
    }
}
