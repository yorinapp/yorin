package mihon.feature.jssources

import android.content.Context
import androidx.core.os.LocaleListCompat
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.network.GET
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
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
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonObject
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.feature.media.runtime.AndroidKeystoreSecretCipher
import mihon.feature.media.runtime.MediaShims
import mihon.feature.media.seanime.SeanimeListing
import mihon.feature.media.seanime.SeanimeMarketplace
import mihon.feature.novels.runtime.NovelScripts
import okhttp3.CacheControl
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import tachiyomi.core.common.util.system.logcat
import java.io.File
import java.security.MessageDigest

/**
 * Installs, updates and removes our JavaScript extensions, the ones the iOS app runs, and keeps the installed ones
 * loaded. Mirrors the iOS `ExtensionManager`: a repository serves an `index.json`; each installed extension lives in
 * `files/js-extensions/<pkg>/` as `extension.js`, `extension.json` (the index entry and repository it came from) and
 * `icon.png`.
 */
@Inject
@SingleIn(AppScope::class)
class JsExtensionManager(
    @AppCoroutineScope private val scope: CoroutineScope,
    private val context: Context,
    private val network: NetworkHelper,
) {
    class Installed internal constructor(
        val info: JsExtensionInfo,
        val repository: String,
        val sources: List<JsSource>,
        val icon: File?,
        internal val runtime: JsExtensionRuntime,
    )

    /** Installed but not loadable, for example after an app downgrade, so it can be seen and removed. */
    data class Broken(val pkg: String, val reason: String)

    /** What a shim source keeps next to its code: the format and the entry `<loader>.load` takes. */
    @Serializable
    private data class ShimRecord(val format: String, val entry: JsonObject)

    @Serializable
    private data class Manifest(val info: JsExtensionInfo, val repository: String, val shim: ShimRecord? = null)

    /** A Paperback, Mana, Suwatte or Seanime repository the user added (kept, backed up, shown in Manage Sources). */
    @Serializable
    data class ShimRepoRef(val format: String, val url: String)

    private val directory = File(context.filesDir, "js-extensions")
    private val mutex = Mutex()

    private val installedMap = MutableStateFlow<Map<String, Installed>?>(null)
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())
    private val availableList = MutableStateFlow<List<JsExtensionInfo>>(emptyList())
    private val repoPreferences = context.getSharedPreferences("js_extension_repos", Context.MODE_PRIVATE)
    private val repoList = MutableStateFlow(readRepositories().orEmpty())

    private val shimRepoList = MutableStateFlow(readShimRepositories())
    private val shimUpdateMap = MutableStateFlow<Map<String, ShimRepoEntry>>(emptyMap())

    /** Installed shim sources whose repository lists a newer version, by `pkg`; filled by [refresh]. */
    val shimUpdates: StateFlow<Map<String, ShimRepoEntry>> = shimUpdateMap.asStateFlow()

    /** The shim repositories (Paperback, Mana, Suwatte, Seanime) the user added; none are built in. */
    val shimRepositories: StateFlow<List<ShimRepoRef>> = shimRepoList.asStateFlow()

    private val marketplaceMap = MutableStateFlow<Map<String, List<SeanimeListing>>>(emptyMap())

    /** What the Seanime marketplaces among [shimRepositories] list, by address; filled by [refresh]. */
    val marketplaces: StateFlow<Map<String, List<SeanimeListing>>> = marketplaceMap.asStateFlow()

    /** Package → the repository whose index listed it in the last refresh. */
    @Volatile
    private var listedIn: Map<String, String> = emptyMap()

    /** The `index.json` URLs the user added; none are built in. */
    val repositories: StateFlow<List<String>> = repoList.asStateFlow()

    /** The repository that lists [pkg], if any (the first one read when several do). */
    fun listUrlOf(pkg: String): String? = listedIn[pkg]

    /** Null until the installed extensions have loaded. */
    val installed: StateFlow<Map<String, Installed>?> = installedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()
    val available: StateFlow<List<JsExtensionInfo>> = availableList.asStateFlow()

    /** Every source of every installed extension, once they have loaded. */
    val sources: Flow<List<JsSource>> = installedMap.filterNotNull().map { map -> map.values.flatMap { it.sources } }

    private val environment by lazy {
        JsEnvironment(
            client = network.client,
            preferences = { id ->
                ShimSecureStore(
                    SharedPreferencesJsStore(context.getSharedPreferences("source_$id", Context.MODE_PRIVATE)),
                    AndroidKeystoreSecretCipher,
                )
            },
            scope = scope,
            acceptLanguage = acceptLanguage(
                LocaleListCompat.getAdjustedDefault().let { list -> (0..<list.size()).mapNotNull(list::get) },
            ),
            webView = AndroidJsWebViewRunner(context, network::defaultUserAgentProvider),
            challenge = ::passChallenge,
            imageTools = AndroidJsImageTools,
            log = { level, message ->
                val priority = when (level) {
                    "error" -> LogPriority.ERROR
                    "warn" -> LogPriority.WARN
                    else -> LogPriority.DEBUG
                }
                logcat(priority) { message }
            },
        )
    }

    /** Runs the shared site-check gate for a shim source's page; the cookies the WebView ended with, null if not passed. */
    private suspend fun passChallenge(request: ShimCloudflareRequest): List<ShimCookie>? =
        withContext(Dispatchers.IO) {
            val host = request.url.toHttpUrl().host
            try {
                network.challenges.onChallenge(
                    host,
                    network.challenges.newId(),
                    request.url,
                    null,
                    request.headers,
                    retried = false,
                )
                webViewCookies(request.url)
            } catch (_: java.io.IOException) {
                null
            }
        }

    init {
        scope.launch(Dispatchers.IO) { loadInstalled() }
    }

    fun iconFile(sourceId: Long): File? =
        installedMap.value?.values?.firstOrNull { extension -> extension.sources.any { it.id == sourceId } }?.icon

    /** Adds a repository by the URL of its `index.json`, after checking that it is one. */
    suspend fun addRepository(url: String) = withContext(Dispatchers.IO) {
        val repository = url.trim()
        require(repository.toHttpUrlOrNull() != null) { "Not a URL: $repository" }
        if (repository in repoList.value) return@withContext
        fetchIndex(repository, reload = true)
        saveRepositories(repoList.value + repository)
        refresh()
    }

    /**
     * Adds repositories from a backup without checking them first (a restore may run offline), then reads their
     * indexes in the background. [urls] are already merged: none is here yet.
     */
    fun restoreRepositories(urls: List<String>) {
        if (urls.isEmpty()) return
        saveRepositories(repoList.value + urls)
        scope.launch(Dispatchers.IO) {
            try {
                refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a restored JS repository" }
            }
        }
    }

    /** Forgets a repository; extensions installed from it stay installed. */
    suspend fun removeRepository(url: String) = withContext(Dispatchers.IO) {
        if (shimRepoList.value.any { it.url == url }) removeShimRepository(url)
        saveRepositories(repoList.value - url)
        availableList.update { list -> list.filter { listedIn[it.pkg] != url } }
        listedIn = listedIn.filterValues { it != url }
    }

    /**
     * Reads every repository's index; [reload] skips the HTTP cache, for an explicit refresh. A repository that
     * fails doesn't hide the others; the first failure is rethrown at the end.
     */
    suspend fun refresh(reload: Boolean = false) = withContext(Dispatchers.IO) {
        val entries = mutableListOf<JsExtensionInfo>()
        val from = mutableMapOf<String, String>()
        var failure: Exception? = null
        for (repository in repoList.value) {
            try {
                val index = fetchIndex(repository, reload)
                index.filter { it.pkg !in from }.forEach {
                    entries += it
                    from[it.pkg] = repository
                }
                refreshIcons(index, repository)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                failure = failure ?: e
            }
        }
        listedIn = from
        availableList.value = entries
        refreshShimUpdates(reload)
        refreshMarketplaces(reload)
        failure?.let { throw it }
    }

    private suspend fun fetchIndex(repository: String, reload: Boolean): List<JsExtensionInfo> {
        val request = if (reload) GET(repository, cache = CacheControl.FORCE_NETWORK) else GET(repository)
        val json = network.client.newCall(request).awaitSuccess().use { it.body.string() }
        return jsJson.decodeFromString(ListSerializer(JsExtensionInfo.serializer()), json)
    }

    private fun readRepositories(): List<String>? =
        repoPreferences.getString(REPOSITORIES, null)
            ?.let { jsJson.decodeFromString(ListSerializer(String.serializer()), it) }

    private fun saveRepositories(list: List<String>) {
        repoPreferences.edit()
            .putString(REPOSITORIES, jsJson.encodeToString(ListSerializer(String.serializer()), list))
            .apply()
        repoList.value = list
    }

    /** Reads each shim repository that has an installed source and keeps the entries that are newer. */
    private suspend fun refreshShimUpdates(reload: Boolean) {
        val installedNow = installedMap.value.orEmpty().values
        val found = mutableMapOf<String, ShimRepoEntry>()
        for (ref in shimRepoList.value) {
            val format = ShimFormat.of(ref.format)?.takeIf { it.id in SHIM_INDEXED } ?: continue
            val mine = installedNow.filter { ShimFormat.ofPkg(it.info.pkg) == format && it.repository == ref.url }
            if (mine.isEmpty()) continue
            try {
                val address = if (format == ShimFormat.PAPERBACK) {
                    ShimRepoReader.folder(ref.url) + "/versioning.json"
                } else {
                    ref.url
                }
                val request = if (reload) GET(address, cache = CacheControl.FORCE_NETWORK) else GET(address)
                val text = network.client.newCall(request).awaitSuccess().use { it.body.string() }
                ShimRepoReader.read(format, ref.url, text).entries.forEach { entry ->
                    val have = mine.firstOrNull { it.info.pkg == entry.pkg }?.info ?: return@forEach
                    if (entry.unsupported == null && ShimVersions.isNewer(entry.version, have.versionName)) {
                        found[entry.pkg] = entry
                    }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a shim repository for updates" }
            }
        }
        // Updates found by other means (a Seanime manifest) stay until applied
        shimUpdateMap.update { old -> old.filterValues { it.format.id !in SHIM_INDEXED } + found }
    }

    /** A Seanime repository that is a list is a marketplace; one manifest is not, and a failed read keeps the last. */
    private suspend fun refreshMarketplaces(reload: Boolean) {
        for (ref in shimRepoList.value.filter { it.format == ShimFormat.SEANIME.id }) {
            try {
                val request = if (reload) GET(ref.url, cache = CacheControl.FORCE_NETWORK) else GET(ref.url)
                val text = network.client.newCall(request).awaitSuccess().use { it.body.string() }
                val listings = SeanimeMarketplace.read(ref.url, text) ?: continue
                marketplaceMap.update { it + (ref.url to listings) }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't read a Seanime marketplace" }
            }
        }
    }

    /** Keeps the marketplace at [url] as a repository. */
    fun addMarketplace(url: String, listings: List<SeanimeListing>) {
        addShimRepository(ShimFormat.SEANIME, url)
        marketplaceMap.update { it + (url.trim() to listings) }
    }

    /** Offers [entry] as the update of an installed source whose repository is not an index (a Seanime manifest). */
    fun offerShimUpdate(entry: ShimRepoEntry) = shimUpdateMap.update { it + (entry.pkg to entry) }

    /** Updates a shim source in place: same package and source id, so its settings and secrets stay. */
    suspend fun updateShim(pkg: String) {
        shimUpdateMap.value[pkg]?.let { installShim(it) }
        shimUpdateMap.update { it - pkg }
    }

    fun hasUpdate(installed: Installed): Boolean =
        installed.info.pkg in shimUpdateMap.value ||
            availableList.value.any { it.pkg == installed.info.pkg && it.versionCode > installed.info.versionCode }

    /**
     * Downloads, verifies and loads [info], replacing any installed version. Nothing is written unless the script
     * matches the index's SHA-256, needs a host API this app has, and loads without error.
     */
    suspend fun install(info: JsExtensionInfo) = withContext(Dispatchers.IO) {
        if (info.api > JS_HOST_API_LEVEL) throw JsUnsupportedApiException(info.api)
        val repository = listedIn[info.pkg] ?: installedMap.value?.get(info.pkg)?.repository
            ?: error("No repository lists ${info.pkg}")
        val base = repository.toHttpUrl()
        val data = download(base.resolve(info.file) ?: error("Invalid file ${info.file}"))
        val digest = sha256(data)
        if (!digest.equals(info.sha256, ignoreCase = true)) {
            throw IllegalStateException(
                "The downloaded extension does not match the repository (expected ${info.sha256}, got $digest)",
            )
        }
        val script = data.toString(Charsets.UTF_8)
        mutex.withLock {
            val runtime = JsExtensionRuntime.load(script, info.pkg, environment)
            val folder = File(directory, info.pkg).apply { mkdirs() }
            File(folder, SCRIPT).writeAtomically(data)
            File(folder, MANIFEST).writeAtomically(
                jsJson.encodeToString(Manifest.serializer(), Manifest(info, repository)).toByteArray(),
            )
            val icon = File(folder, ICON)
            val iconData = iconUrl(info, base)?.let { runCatching { download(it) }.getOrNull() }
            if (iconData != null) icon.writeAtomically(iconData) else icon.delete()
            replace(info.pkg, installed(info, repository, runtime, icon))
        }
    }

    private fun readShimRepositories(): List<ShimRepoRef> = runCatching {
        repoPreferences.getString(SHIM_REPOSITORIES, null)
            ?.let { jsJson.decodeFromString(ListSerializer(ShimRepoRef.serializer()), it) }
    }.getOrNull().orEmpty()

    private fun saveShimRepositories(list: List<ShimRepoRef>) {
        repoPreferences.edit()
            .putString(SHIM_REPOSITORIES, jsJson.encodeToString(ListSerializer(ShimRepoRef.serializer()), list))
            .apply()
        shimRepoList.value = list
    }

    /** Remembers a shim repository the Add sheet read (and installed from); the same address twice is one. */
    fun addShimRepository(format: ShimFormat, url: String) {
        val ref = ShimRepoRef(format.id, url.trim())
        if (shimRepoList.value.none { it.url == ref.url }) saveShimRepositories(shimRepoList.value + ref)
    }

    fun removeShimRepository(url: String) {
        saveShimRepositories(shimRepoList.value.filter { it.url != url })
        marketplaceMap.update { it - url }
    }

    /** Adds shim repositories from a backup without reading them; [refs] are already merged (none is here yet). */
    fun restoreShimRepositories(refs: List<ShimRepoRef>) {
        if (refs.isNotEmpty()) saveShimRepositories(shimRepoList.value + refs)
    }

    /**
     * The scripts a manga shim source loads, in order, each checked against its pin. A Seanime TypeScript extension
     * ([entry] is its load entry) also gets `ts-strip.js`.
     */
    private fun shimScripts(format: ShimFormat, entry: String): List<Pair<String, String>> {
        val novel = NovelScripts.fromAssets(context)
        return listOf(
            "prelude.js" to novel.prelude,
            "vendor.js" to novel.vendor,
            "shim-base.js" to MediaShims.fromAssets(context, "common/shim-base.js"),
            "manga-base.js" to MediaShims.fromAssets(context, "common/manga-base.js"),
            format.shimPath.substringAfterLast('/') to MediaShims.fromAssets(context, format.shimPath),
        ) + if (format == ShimFormat.SEANIME) MediaShims.tsStripFor(context, entry) else emptyList()
    }

    /**
     * Downloads [entry]'s code and loads it through its format's shim; nothing is kept unless it loads. The source is
     * an ordinary JS extension afterwards (`pkg` = [ShimRepoEntry.pkg]), listed, searched and removed like one.
     */
    suspend fun installShim(entry: ShimRepoEntry, code: ByteArray? = null) = withContext(Dispatchers.IO) {
        entry.unsupported?.let { throw JsLoadException(it) }
        val data = code ?: entry.inlineCode ?: download(
            (entry.codeUrl ?: error("${entry.name} has no code address")).toHttpUrl(),
        )
        val record = ShimRecord(entry.format.id, entry.raw)
        mutex.withLock {
            val runtime = JsExtensionRuntime.loadShim(
                JsShimLoad(
                    shimScripts(entry.format, entry.raw.toString()),
                    entry.format.loader,
                    entry.raw.toString(),
                    data.toString(Charsets.UTF_8),
                ),
                entry.pkg,
                environment,
            )
            val info = JsExtensionInfo(
                name = entry.name,
                pkg = entry.pkg,
                versionCode = entry.version.hashCode(),
                versionName = entry.version,
                lang = entry.lang,
                nsfw = entry.nsfw,
                api = JS_HOST_API_LEVEL,
                file = "",
                sha256 = sha256(data),
                icon = entry.iconUrl,
                sources = runtime.sources.map {
                    JsExtensionSourceInfo(it.info.name, it.info.lang, it.id.toString(), it.info.baseUrl)
                },
            )
            val folder = File(directory, entry.pkg).apply { mkdirs() }
            File(folder, SCRIPT).writeAtomically(data)
            File(folder, MANIFEST).writeAtomically(
                jsJson.encodeToString(Manifest.serializer(), Manifest(info, entry.repoUrl, record)).toByteArray(),
            )
            val icon = File(folder, ICON)
            val iconData = entry.iconUrl?.toHttpUrlOrNull()?.let { runCatching { download(it) }.getOrNull() }
            if (iconData != null) icon.writeAtomically(iconData) else icon.delete()
            // A marketplace's extension belongs to the marketplace, not to its own manifest address
            val listed = marketplaceMap.value.values.any { rows -> rows.any { it.manifestUrl == entry.repoUrl } }
            if (!listed) addShimRepository(entry.format, entry.repoUrl)
            replace(entry.pkg, installed(info, entry.repoUrl, runtime, icon))
        }
    }

    suspend fun uninstall(pkg: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            File(directory, pkg).deleteRecursively()
            replace(pkg, null)
        }
    }

    private suspend fun loadInstalled() = mutex.withLock {
        val loaded = mutableMapOf<String, Installed>()
        val broken = mutableMapOf<String, Broken>()
        directory.listFiles()?.filter { it.isDirectory }?.forEach { folder ->
            val pkg = folder.name
            // Throwable: a native library that won't load must not keep the app's other sources from loading
            try {
                val manifest = jsJson.decodeFromString(Manifest.serializer(), File(folder, MANIFEST).readText())
                val runtime = manifest.shim?.let { shim ->
                    val format = ShimFormat.of(shim.format) ?: throw JsLoadException("Unknown format ${shim.format}")
                    val code = File(folder, SCRIPT).readBytes()
                    check(sha256(code).equals(manifest.info.sha256, ignoreCase = true)) {
                        "The installed file of ${manifest.info.name} changed. Reinstall it."
                    }
                    JsExtensionRuntime.loadShim(
                        JsShimLoad(
                            shimScripts(format, shim.entry.toString()),
                            format.loader,
                            shim.entry.toString(),
                            code.toString(Charsets.UTF_8),
                        ),
                        pkg,
                        environment,
                    )
                } ?: JsExtensionRuntime.load(File(folder, SCRIPT).readText(), pkg, environment)
                loaded[pkg] = installed(manifest.info, manifest.repository, runtime, File(folder, ICON))
            } catch (e: Throwable) {
                logcat(LogPriority.ERROR, e) { "Couldn't load JS extension $pkg" }
                broken[pkg] = Broken(pkg, e.message ?: e.toString())
            }
        }
        brokenMap.value = broken
        installedMap.value = loaded
        // Older versions used one built-in repository without storing it: keep it for those who installed from it.
        if (!repoPreferences.contains(REPOSITORIES)) {
            saveRepositories(
                loaded.values.filter { ShimFormat.ofPkg(it.info.pkg) == null }.map { it.repository }.distinct(),
            )
        }
    }

    /** Saves icons that are missing, such as for an extension installed before the repository published them. */
    private suspend fun refreshIcons(index: List<JsExtensionInfo>, repository: String) = mutex.withLock {
        val base = repository.toHttpUrl()
        index.forEach { info ->
            val current = installedMap.value?.get(info.pkg)?.takeIf { it.repository == repository } ?: return@forEach
            val icon = File(directory, "${info.pkg}/$ICON")
            if (icon.exists()) return@forEach
            val data = iconUrl(info, base)?.let { runCatching { download(it) }.getOrNull() } ?: return@forEach
            icon.writeAtomically(data)
            installedMap.update {
                it.orEmpty() +
                    (info.pkg to installed(current.info, repository, current.runtime, icon))
            }
        }
    }

    private fun installed(info: JsExtensionInfo, repository: String, runtime: JsExtensionRuntime, icon: File) =
        Installed(
            info = info,
            repository = repository,
            sources = runtime.sources.map { JsSource(runtime, it, info.pkg, environment) },
            icon = icon.takeIf { it.exists() },
            runtime = runtime,
        )

    private fun replace(pkg: String, extension: Installed?) {
        val previous = installedMap.value?.get(pkg)
        installedMap.update { map ->
            if (extension ==
                null
            ) {
                map.orEmpty() - pkg
            } else {
                map.orEmpty() + (pkg to extension)
            }
        }
        brokenMap.update { it - pkg }
        if (previous != null && previous.runtime !== extension?.runtime) previous.runtime.close()
    }

    private suspend fun download(url: HttpUrl): ByteArray =
        network.client.newCall(GET(url, cache = CacheControl.FORCE_NETWORK)).awaitSuccess().use { it.body.bytes() }

    /** Where [info]'s icon is in the repository that lists it, for extensions not installed yet. */
    fun iconUrl(info: JsExtensionInfo): String? =
        listedIn[info.pkg]?.toHttpUrlOrNull()?.let { iconUrl(info, it) }?.toString()

    /** The index's icon, else where the extension repo's pipeline puts it. */
    private fun iconUrl(info: JsExtensionInfo, base: HttpUrl): HttpUrl? =
        base.resolve(info.icon?.ifEmpty { null } ?: "icon/${info.pkg}.png")

    private fun File.writeAtomically(data: ByteArray) {
        val temporary = File(parentFile, "$name.tmp")
        temporary.writeBytes(data)
        if (!temporary.renameTo(this)) {
            temporary.delete()
            throw IllegalStateException("Couldn't write $path")
        }
    }

    companion object {
        private const val REPOSITORIES = "repositories"
        private const val SHIM_REPOSITORIES = "shim_repositories"
        private val SHIM_INDEXED = setOf("paperback", "mana", "suwatte")
        private const val SCRIPT = "extension.js"
        private const val MANIFEST = "extension.json"
        private const val ICON = "icon.png"

        fun sha256(data: ByteArray): String =
            MessageDigest.getInstance("SHA-256").digest(data).joinToString("") { "%02x".format(it) }
    }
}
