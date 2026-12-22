package mihon.feature.sources

import android.content.Context
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.domain.base.BasePreferences
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.Extension
import eu.kanade.tachiyomi.extension.model.awaitFinished
import eu.kanade.tachiyomi.network.NetworkHelper
import eu.kanade.tachiyomi.network.await
import eu.kanade.tachiyomi.network.awaitSuccess
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.firstOrNull
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import logcat.LogPriority
import mihon.core.common.extensions.readAtMost
import mihon.data.extension.host.RepoRedirects
import mihon.domain.extension.interactor.AddExtensionStore
import mihon.domain.extension.interactor.GetExtensionStores
import mihon.feature.browse.repos.RepositoryLinkError
import mihon.feature.jssources.JS_HOST_API_LEVEL
import mihon.feature.jssources.JsExtensionInfo
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.media.cloudstream.CloudStreamLinks
import mihon.feature.media.cloudstream.CompanionInstall
import mihon.feature.media.nuvio.NuvioPlugins
import mihon.feature.media.runtime.MEDIA_API_LEVEL
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.MediaRepoParser
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioPreferences
import mihon.feature.media.stremio.StremioSelection
import mihon.feature.media.stremio.ui.discoverRowId
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.feature.novels.runtime.NovelRepoParser
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerRules
import okhttp3.Request
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.i18n.MR
import java.util.Locale
import eu.kanade.tachiyomi.extension.model.InstallStep as ApkStep

/**
 * What the Sources page needs beyond the installed rows: what the repositories offer, updates, installs, and the Add
 * sheet's reading of a pasted link.
 */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class SourcesViewModel(
    private val context: Context,
    private val extensionManager: ExtensionManager,
    private val getExtensionStores: GetExtensionStores,
    private val addExtensionStore: AddExtensionStore,
    private val jsManager: JsExtensionManager,
    private val mediaManager: MediaSourceManager,
    private val aniyomi: AniyomiExtensionManager,
    private val novels: NovelSourceManager,
    private val plugins: NuvioPlugins,
    private val cloudStream: CloudStreamCompanion,
    private val stremio: StremioAddonManager,
    private val sourcePreferences: SourcePreferences,
    private val basePreferences: BasePreferences,
    private val stremioPreferences: StremioPreferences,
    private val network: NetworkHelper,
    private val yorinServers: YorinServerConnections,
) : ViewModel() {

    private val novelCatalog = MutableStateFlow<List<NovelRepoEntry>>(emptyList())
    private val novelUpdates = MutableStateFlow<Map<String, NovelRepoEntry>>(emptyMap())
    private val novelInstalled = MutableStateFlow<Set<String>>(emptySet())
    private val loadingCatalog = MutableStateFlow(true)
    private val installSteps = MutableStateFlow<Map<String, InstallStep>>(emptyMap())
    private val askInstallPermission = MutableStateFlow(false)
    private val add = MutableStateFlow<AddState>(AddState.Closed)
    private var installJob: Job? = null

    val addState: StateFlow<AddState> = add

    /** Where each queued or running install is, by [AvailableSource.id]. */
    val installs: StateFlow<Map<String, InstallStep>> = installSteps

    /** True when installs were held back because Yorin isn't allowed to "Install unknown apps" yet. */
    val askingInstallPermission: StateFlow<Boolean> = askInstallPermission

    /** Your languages, the device's first. */
    val languages: StateFlow<List<String>> = sourcePreferences.enabledLanguages.changes()
        .map { set ->
            val own = Locale.getDefault().language
            set.sortedWith(compareBy({ it != own }, { it == "all" }, { it }))
        }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val installer: StateFlow<BasePreferences.ExtensionInstaller> = basePreferences.extensionInstaller.changes()
        .stateIn(viewModelScope, SharingStarted.Eagerly, basePreferences.extensionInstaller.get())

    private val apk = combine(
        extensionManager.availableExtensionsFlow,
        extensionManager.loadedExtensionsFlow,
        extensionManager.notLoadedExtensionsFlow,
    ) { available, loaded, notLoaded ->
        val installedBy = (loaded + notLoaded).groupBy({ it.pkgName }, { it.signatures })
        val offered = available.map { ext ->
            AvailableSource(
                id = "apk:${ext.pkgName}:${ext.store.signingKey}",
                name = ext.name.removePrefix("Tachiyomi: "),
                lang = ext.lang,
                runnable = ext.libVersion in APK_LIB_VERSIONS,
                installed = installedBy[ext.pkgName].orEmpty().any { ext.store.signingKey in it },
                kind = SourceKind.MANGA,
                repoUrl = ext.store.indexUrl,
                version = ext.versionName,
                icon = ext.iconUrl,
                nsfw = ext.contentWarning != mihon.domain.extension.model.ContentWarning.SAFE,
                origin = SourceOrigin.Apk(ext),
            )
        }
        val updates = (loaded + notLoaded).filter { it.hasUpdate }
            .map { SourceUpdate(ManagedRef.MangaExtension(it.pkgName).key, it.name) }
        offered to updates
    }

    private val js = combine(jsManager.available, jsManager.installed) { available, installed ->
        val current = installed.orEmpty()
        val offered = available.map { info ->
            AvailableSource(
                id = "js:${info.pkg}",
                name = info.name,
                lang = info.lang,
                runnable = true,
                installed = info.pkg in current,
                kind = SourceKind.MANGA,
                repoUrl = jsManager.repositories.value.firstOrNull() ?: "",
                version = info.versionName,
                icon = jsManager.iconUrl(info),
                nsfw = info.nsfw,
                origin = SourceOrigin.Js(info),
            )
        }
        val updates = current.values.filter { jsManager.hasUpdate(it) }
            .map { SourceUpdate(ManagedRef.JsExtension(it.info.pkg).key, it.info.name) }
        offered to updates
    }

    private val media = combine(
        mediaManager.available.onStart { emit(emptyList()) },
        mediaManager.installed,
    ) { available, installed ->
        val current = installed.orEmpty()
        val newest = available.groupBy { it.sourceId }.mapValues { (_, entries) ->
            entries.reduce { a, b -> if (b.isNewerThan(a)) b else a }
        }
        val offered = available.map { entry ->
            val types = entry.type.map { it.lowercase() }
            AvailableSource(
                id = "media:${entry.sourceId}",
                name = entry.name,
                lang = entry.lang,
                runnable = entry.mediaApi <= MEDIA_API_LEVEL,
                installed = entry.sourceId in current,
                kind = if (types.isEmpty() || "anime" in types) SourceKind.ANIME else SourceKind.MOVIES_TV,
                repoUrl = entry.repoUrl,
                version = entry.version,
                icon = entry.iconUrl,
                unverified = !entry.verified,
                nsfw = entry.nsfw,
                origin = SourceOrigin.Media(entry),
            )
        }
        val updates = current.values.mapNotNull { source ->
            newest[source.entry.sourceId]?.takeIf { it.isNewerThan(source.entry) }
                ?.let { SourceUpdate(ManagedRef.MediaSource(source.id).key, it.name) }
        }
        offered to updates
    }

    private val anime =
        combine(aniyomi.available, aniyomi.installed, aniyomi.untrusted) { available, installed, untrusted ->
            AniyomiSources.offered(available.values.flatten(), installed.keys + untrusted.keys) to
                AniyomiSources.updates(available.values.flatten(), installed.values)
        }

    private val novel = combine(novelCatalog, novelInstalled, novelUpdates) { catalog, installed, updates ->
        val offered = catalog.map { entry ->
            AvailableSource(
                id = "novel:${entry.pluginId}",
                name = entry.name,
                lang = entry.languageCode,
                runnable = true,
                installed = entry.pluginId in installed,
                kind = SourceKind.NOVELS,
                repoUrl = entry.repository,
                version = entry.version,
                icon = entry.iconUrl,
                origin = SourceOrigin.Novel(entry),
            )
        }
        offered to updates.map { (id, entry) -> SourceUpdate(ManagedRef.NovelPlugin(id).key, entry.name) }
    }

    data class State(
        val available: List<AvailableSource> = emptyList(),
        val updates: List<SourceUpdate> = emptyList(),
        val loading: Boolean = true,
    )

    private val seeded = MutableStateFlow<List<AvailableSource>>(emptyList())

    /** Debug builds: a synthetic repo for screenshots, as no repo can be added from a loopback address. */
    fun seedForDebug(sources: List<AvailableSource>) {
        seeded.value = sources
    }

    val state: StateFlow<State> = combine(
        apk,
        js,
        combine(media, anime, ::Pair),
        novel,
        combine(loadingCatalog, seeded) { l, s ->
            l to s
        },
    ) { a, j, (m, y), n, (loading, seed) ->
        State(
            available = a.first + j.first + m.first + y.first + n.first + seed,
            updates = a.second + j.second + m.second + y.second + n.second,
            loading = loading,
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), State())

    init {
        refresh()
    }

    /** Reads every repository again. */
    fun refresh() {
        viewModelScope.launch(Dispatchers.IO) {
            loadingCatalog.value = true
            coroutineScope {
                listOf(
                    async { runCatching { extensionManager.findAvailableExtensions() } },
                    async { runCatching { jsManager.refresh(reload = true) } },
                    async { runCatching { mediaManager.refresh() } },
                    async { loadNovels() },
                ).awaitAll()
            }
            loadingCatalog.value = false
        }
    }

    private suspend fun loadNovels() {
        try {
            val installed = novels.installed().valid
            novelInstalled.value = installed.mapTo(HashSet()) { it.pluginId }
            val (indexes, _) = novels.allIndexes()
            novelCatalog.value = indexes.flatMap { it.entries }.distinctBy { it.pluginId }
            novelUpdates.value = mihon.feature.novels.runtime.NovelPluginStore.updates(installed, indexes)
                .associate { (plugin, entry) -> plugin.pluginId to entry }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.WARN, e) { "Couldn't read the novel repositories" }
        }
    }

    fun setLanguages(languages: Set<String>) = sourcePreferences.enabledLanguages.set(languages)

    // Installing

    /** Queues [sources]: one after another when Android asks to confirm each, three at a time otherwise. */
    fun install(sources: List<AvailableSource>) {
        val wanted = sources.filter { it.origin != null && installSteps.value[it.id] !in ACTIVE }
        val apkBlocked by lazy { extensionManager.lacksInstallPermission(anime = false) }
        val animeBlocked by lazy { extensionManager.lacksInstallPermission(anime = true) }
        val (blocked, todo) = wanted.partition {
            when (it.origin) {
                is SourceOrigin.Apk -> apkBlocked
                is SourceOrigin.Aniyomi -> animeBlocked
                else -> false
            }
        }
        if (blocked.isNotEmpty()) askInstallPermission.value = true
        if (todo.isEmpty()) return
        installSteps.update { steps -> steps + todo.associate { it.id to InstallStep.QUEUED } }
        val parallel = installer.value.let {
            it == BasePreferences.ExtensionInstaller.PRIVATE ||
                it == BasePreferences.ExtensionInstaller.SHIZUKU
        }
        val gate = Semaphore(if (parallel) 3 else 1)
        installJob = viewModelScope.launch(Dispatchers.IO) {
            todo.map { source ->
                async {
                    gate.withPermit {
                        setStep(source.id, InstallStep.WORKING)
                        val ok = runCatching { run(source) }
                            .onFailure { if (it is CancellationException) throw it }
                            .onFailure { logcat(LogPriority.WARN, it) { "Installing ${source.name}" } }
                            .isSuccess
                        setStep(source.id, if (ok) InstallStep.DONE else InstallStep.FAILED)
                    }
                }
            }.awaitAll()
            loadNovels()
        }
    }

    private fun setStep(id: String, step: InstallStep) = installSteps.update { it + (id to step) }

    private suspend fun run(source: AvailableSource) {
        when (val origin = source.origin) {
            is SourceOrigin.Apk -> {
                check(extensionManager.installExtension(origin.extension).awaitFinished() != ApkStep.Error) {
                    "Install failed"
                }
            }
            is SourceOrigin.Js -> jsManager.install(origin.info)
            is SourceOrigin.Aniyomi -> check(aniyomi.installNow(origin.extension) != ApkStep.Error) {
                "Install failed"
            }
            is SourceOrigin.Media -> mediaManager.install(origin.entry)
            is SourceOrigin.Novel -> novels.install(origin.entry)
            null -> Unit
        }
    }

    /** Installs the newer version of each of [keys] (all of them when empty). */
    fun update(keys: Collection<String> = emptyList()) {
        viewModelScope.launch(Dispatchers.IO) {
            val wanted = state.value.updates.map { it.rowKey }.filter { keys.isEmpty() || it in keys }.toSet()
            val (blocked, allowed) = wanted.partition { key ->
                when {
                    // A privately installed extension updates in place, without Android's installer
                    key.startsWith("manga-ext:") -> installedApk(key.removePrefix("manga-ext:"))?.isShared == true &&
                        extensionManager.lacksInstallPermission(anime = false)
                    key.startsWith("aniyomi-ext:") -> extensionManager.lacksInstallPermission(anime = true)
                    else -> false
                }
            }
            if (blocked.isNotEmpty()) askInstallPermission.value = true
            runUpdates(allowed.toSet(), ::setStep, ::updateOne)
            loadNovels()
        }
    }

    private suspend fun updateOne(key: String) {
        when {
            key.startsWith("manga-ext:") -> {
                val installed = installedApk(key.removePrefix("manga-ext:")) ?: return
                check(extensionManager.updateExtension(installed).awaitFinished() != ApkStep.Error) {
                    "Update failed"
                }
            }
            key.startsWith("js-ext:") -> {
                val pkg = key.removePrefix("js-ext:")
                jsManager.available.value.firstOrNull { it.pkg == pkg }?.let { jsManager.install(it) }
            }
            key.startsWith("aniyomi-ext:") -> {
                val pkg = key.removePrefix("aniyomi-ext:")
                val newest = aniyomi.available.value.values.flatten().filter { it.pkgName == pkg && it.isSupported }
                    .maxWithOrNull(compareBy({ it.versionCode }, { it.libVersion })) ?: return
                check(aniyomi.installNow(newest) != ApkStep.Error) { "Update failed" }
            }
            key.startsWith("media-source:") -> {
                val id = key.removePrefix("media-source:").toLong()
                mediaManager.update(id, mediaManager.available.first())
            }
            key.startsWith("novel-plugin:") -> novelUpdates.value[key.removePrefix("novel-plugin:")]?.let {
                novels.install(it)
            }
        }
    }

    private suspend fun installedApk(pkg: String): Extension.Installed? =
        (extensionManager.loadedExtensionsFlow.first() + extensionManager.notLoadedExtensionsFlow.first())
            .firstOrNull { it.pkgName == pkg }

    fun clearInstall(id: String) = installSteps.update { it - id }

    fun dismissInstallPermission() {
        askInstallPermission.value = false
    }

    // The Add sheet

    fun dismissAdd() {
        add.value = AddState.Closed
    }

    /** Reads what [link] is, fetching the address when its kind needs the body. */
    fun open(link: String, onDevice: Boolean = false) {
        val text = link.trim()
        if (text.isEmpty()) {
            add.value = AddState.Start
            return
        }
        add.value = AddState.Reading(text)
        viewModelScope.launch(Dispatchers.IO) {
            val next = try {
                (if (onDevice) null else offerYorin(text)) ?: read(text)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                AddState.Failed(text, mediaErrorMessage(context, e))
            }
            if (add.value is AddState.Reading) add.value = next
        }
    }

    /** The Yorin servers that can take [link] when it is a Mihon or CloudStream repository, else null. */
    private suspend fun offerYorin(link: String): AddState? {
        if (yorinServers.servers.value.isEmpty()) return null
        val kind = yorinServers.classify(link)?.kind ?: return null
        val servers = yorinServers.serversFor(kind)
        if (servers.isEmpty()) return null
        return AddState.YorinRepo(link, servers.map { it.serverId to it.name })
    }

    /** Adds the pasted repository to the server [serverId]. */
    fun addToYorin(serverId: Long) {
        val state = add.value as? AddState.YorinRepo ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            val next = try {
                when (yorinServers.addRepository(serverId, state.link)) {
                    is YorinServerConnections.RepoResult.Added ->
                        state.copy(busy = false, addedTo = state.servers.first { it.first == serverId }.second)
                    is YorinServerConnections.RepoResult.EngineOff ->
                        state.copy(
                            busy = false,
                            error = context.stringResource(MR.strings.yorin_server_repo_engine_off),
                        )
                    YorinServerConnections.RepoResult.NotRepository ->
                        state.copy(busy = false, error = context.stringResource(MR.strings.yorin_server_repo_invalid))
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                state.copy(busy = false, error = mediaErrorMessage(context, e))
            }
            if (add.value is AddState.YorinRepo) add.value = next
        }
    }

    /** Reads [link]; a repository also gets the other kinds of index its folder serves. */
    private suspend fun read(pasted: String): AddState {
        val link = RepoSiblings.rawUrl(pasted) ?: pasted
        val candidates = RepoSiblings.candidates(link)
        if (candidates.isEmpty()) return readOne(link)
        return coroutineScope {
            val found = async { siblingRepos(candidates) }
            val first = async { readOne(link) }
            val own = first.await()
            val siblings = found.await()
            if (own is AddState.Repo) {
                own.copy(siblings = siblings.filter { it.flavor != own.flavor })
            } else if (own is AddState.Unknown && RepoSiblings.isGithubRepoPage(link) && siblings.isNotEmpty()) {
                siblings.first().copy(siblings = siblings.drop(1))
            } else {
                own
            }
        }
    }

    /** The repositories behind [candidates] that answer, one per flavor, the first listed winning. */
    private suspend fun siblingRepos(candidates: List<String>): List<AddState.Repo> = coroutineScope {
        val languages = languages.value
        candidates.map { url ->
            async {
                runCatching {
                    if (!probe(url)) return@runCatching null
                    val bytes = fetchBytes(url) ?: return@runCatching null
                    if (ApkIndexPreview.looksBinary(bytes)) {
                        val state = binaryApkPreview(url, bytes)
                        return@runCatching (state as? AddState.Repo)?.takeIf { it.picks.isNotEmpty() }
                    }
                    val body = bytes.toString(Charsets.UTF_8)
                    val kind = SourceLinks.detect(url, body)
                    val store = if (kind == SourceLinkKind.UNSUPPORTED && ApkIndexPreview.maybeStore(url, body)) {
                        binaryApkPreview(url, bytes)
                    } else {
                        null
                    }
                    val state = when (kind) {
                        SourceLinkKind.MANGA_REPO -> jsPreview(url, body, languages)
                        SourceLinkKind.MEDIA_REPO -> mediaPreview(url, body, languages)
                        SourceLinkKind.NOVEL_REPO -> novelPreview(url, body, languages)
                        SourceLinkKind.UNSUPPORTED ->
                            store ?: if (isApkRepo(body)) apkPreview(url, body, languages) else null
                        else -> null
                    }
                    (state as? AddState.Repo)?.takeIf { it.picks.isNotEmpty() }
                }.getOrNull()
            }
        }.awaitAll().filterNotNull().distinctBy { it.flavor }
    }

    /** True when [url] answers with the start of a JSON document or a protobuf index; reads a few bytes only. */
    private suspend fun probe(url: String): Boolean = withContext(Dispatchers.IO) {
        runCatching {
            val client = network.client.newBuilder()
                .callTimeout(PROBE_TIMEOUT_SECONDS, java.util.concurrent.TimeUnit.SECONDS)
                .build()
            client.newCall(Request.Builder().url(url).header("Range", "bytes=0-63").build()).awaitSuccess().use {
                val bytes = it.body.byteStream().readAtMost(PROBE_BYTES)
                val head = bytes.toString(Charsets.UTF_8).trimStart('\uFEFF').trimStart()
                head.startsWith("[") || head.startsWith("{") ||
                    (url.substringBefore('?').endsWith(".pb") && ApkIndexPreview.looksBinary(bytes))
            }
        }.getOrDefault(false)
    }

    private suspend fun readOne(link: String): AddState {
        // The body wins over the address, so every http(s) link is fetched; add-on and CloudStream schemes are not
        val bytes = if (link.startsWith("http", ignoreCase = true)) fetchBytes(link) else null
        val binary = bytes?.takeIf { ApkIndexPreview.looksBinary(it) }
        // A gzipped text reply reads like a plain one once unpacked
        val body = when {
            bytes == null -> null
            binary == null -> bytes.toString(Charsets.UTF_8)
            else -> ApkIndexPreview.asText(binary)
        }
        val kind = SourceLinks.detect(link, body)
        val languages = languages.value
        val storeCandidate = kind == SourceLinkKind.UNSUPPORTED && ApkIndexPreview.maybeStore(link, body)
        if (bytes != null && (binary != null || storeCandidate)) {
            binaryApkPreview(link, bytes)?.let { return it }
        }
        if (kind == SourceLinkKind.UNSUPPORTED && SourceLinks.apkFamily(link, body) == ApkFamily.MIHON) {
            mihonRepoPreview(link, body, languages)?.let { return it }
        }
        if (binary != null && body == null) {
            return if (kind == SourceLinkKind.UNSUPPORTED && SourceLinks.apkFamily(link) == ApkFamily.ANIYOMI) {
                AddState.AniyomiRepo(link)
            } else {
                AddState.Unknown(link)
            }
        }
        if (kind == SourceLinkKind.SKYSTREAM_REPO) readCloudStream(link)?.let { return it }
        return when {
            kind == SourceLinkKind.AIDOKU_LIST -> AddState.Aidoku(link)
            kind == SourceLinkKind.UNSUPPORTED && body != null && isApkRepo(body) -> apkPreview(link, body, languages)
            kind == SourceLinkKind.UNSUPPORTED && SourceLinks.apkFamily(link, body) == ApkFamily.ANIYOMI ->
                AddState.AniyomiRepo(link)
            kind == SourceLinkKind.UNSUPPORTED -> AddState.Unknown(link)
            body == null && (
                kind == SourceLinkKind.MANGA_REPO || kind == SourceLinkKind.MEDIA_REPO ||
                    kind == SourceLinkKind.NOVEL_REPO
                ) -> AddState.Unknown(link)
            kind == SourceLinkKind.MANGA_REPO -> jsPreview(link, body.orEmpty(), languages)
            kind == SourceLinkKind.MEDIA_REPO -> mediaPreview(link, body.orEmpty(), languages)
            kind == SourceLinkKind.NOVEL_REPO -> novelPreview(link, body.orEmpty(), languages)
            kind == SourceLinkKind.STREMIO_ADDON -> {
                val preview = stremio.preview(link)
                val manifest = preview.manifest
                AddState.Addon(
                    link = link,
                    name = manifest.name,
                    version = manifest.version,
                    provides = buildList {
                        if (manifest.resources.any { it.name == "stream" }) add(AddonPart.STREAMS)
                        if (manifest.catalogs.isNotEmpty()) add(AddonPart.CATALOGS)
                        if (manifest.resources.any { it.name == "subtitles" }) add(AddonPart.SUBTITLES)
                        if (manifest.resources.any { it.name == "meta" }) add(AddonPart.META)
                    },
                    replaces = preview.replaces(stremio.addons.value.orEmpty()) != null,
                    preview = preview,
                )
            }
            kind.isPluginRepo -> {
                val preview = plugins.preview(link)
                AddState.Plugins(
                    link,
                    preview.repos.map {
                        it.manifest.name.ifBlank { it.url } to
                            it.manifest.providers.size
                    },
                )
            }
            kind.isServer -> AddState.Server(link, kind)
            else -> AddState.Unknown(link)
        }
    }

    /**
     * A CloudStream repository (`.cs3` extensions) goes to the add-on: added at once when it is installed, otherwise
     * the install sheet. Null for anything else, which the plugin reader takes.
     */
    private suspend fun readCloudStream(link: String): AddState? {
        val info = cloudStream.readLink(link)
        if (info == null) {
            return if (CloudStreamLinks.isCloudStreamLink(link)) {
                AddState.Failed(link, context.stringResource(MR.strings.cs_add_failed))
            } else {
                null
            }
        }
        if (cloudStream.state.value.installed) {
            cloudStream.addRepository(info.url)
            return if (cloudStream.state.value.updateRequired) AddState.CloudStreamUpdate(link) else AddState.Closed
        }
        return AddState.CloudStream(link, info)
    }

    /** Installs the add-on from the sheet; the repository is added once it is there. */
    fun installCloudStream() {
        val state = add.value as? AddState.CloudStream ?: return
        add.value = state.copy(install = CompanionInstall.DOWNLOADING, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            val progress = launch {
                cloudStream.state.collect { s ->
                    (add.value as? AddState.CloudStream)?.let { add.value = it.copy(install = s.companion) }
                }
            }
            val ok = try {
                cloudStream.installAndAdd(state.info.url)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                false
            }
            progress.cancel()
            add.value = if (ok) AddState.Closed else state.copy(install = CompanionInstall.FAILED)
        }
    }

    private fun isApkRepo(body: String): Boolean = runCatching {
        Json.parseToJsonElement(body).jsonArray.any { (it as? JsonObject)?.containsKey("apk") == true }
    }.getOrDefault(false)

    private suspend fun fetch(url: String): String? = fetchBytes(url)?.toString(Charsets.UTF_8)

    // Repository links follow RepoRedirects (at most 5, never https to http), so OkHttp's own are off
    private val repoClient by lazy {
        network.client.newBuilder().followRedirects(false).followSslRedirects(false).build()
    }

    private suspend fun fetchBytes(url: String): ByteArray? = withContext(Dispatchers.IO) {
        runCatching {
            RepoRedirects.fetch(url) { address ->
                repoClient.newCall(Request.Builder().url(address).build()).await().use { response ->
                    val body = if (response.isSuccessful) response.body.byteStream().readAtMost(MAX_BODY) else null
                    RepoRedirects.Answer(response.code, response.header("Location"), body ?: ByteArray(0))
                }
            }
        }.getOrNull()
    }

    /**
     * A Mihon `repo.json`, or an `index.min.json` next to one: the store its `index_v2` names (which wins over the
     * list, as the list may be a stub asking for a newer app), or the legacy list when it has none. Null when [link]
     * is neither.
     */
    private suspend fun mihonRepoPreview(link: String, body: String?, languages: List<String>): AddState? {
        val path = link.substringBefore('?').trimEnd('/')
        val repoJson = when {
            body?.trimStart()?.startsWith("{") == true -> body
            path.endsWith("/index.min.json") -> fetch(path.removeSuffix("/index.min.json") + "/repo.json")
            else -> null
        } ?: return null
        val repo = runCatching { Json.parseToJsonElement(repoJson).jsonObject }.getOrNull() ?: return null
        if ("meta" !in repo) return null
        val indexV2 = repo["index_v2"]?.jsonPrimitive?.contentOrNull
        if (indexV2 != null) {
            val bytes = fetchBytes(indexV2) ?: return null
            return binaryApkPreview(link, bytes)
        }
        if (path.endsWith("/index.min.json")) return null
        val list = fetch(path.substringBeforeLast('/') + "/index.min.json") ?: return null
        return if (isApkRepo(list)) apkPreview(link, list, languages) else null
    }

    /** A Mihon store index in protobuf (`index.pb`), an Aniyomi one for Aniyomi, or null when [data] isn't one. */
    private suspend fun binaryApkPreview(link: String, data: ByteArray): AddState? {
        val entries = ApkIndexPreview.read(data) { fetchBytes(it) } ?: return null
        if (entries.any { "animeextension" in it.pkg }) return AddState.AniyomiRepo(link)
        return apkState(link, entries)
    }

    private suspend fun apkPreview(link: String, body: String, languages: List<String>): AddState {
        val anime = body.contains("animeextension")
        if (anime) return AddState.AniyomiRepo(link)
        val array = Json.parseToJsonElement(body).jsonArray.mapNotNull { it as? JsonObject }
        val entries = array.mapNotNull { o ->
            val pkg = o["pkg"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
            val version = o["version"]?.jsonPrimitive?.contentOrNull.orEmpty()
            ApkIndexEntry(
                pkg = pkg,
                name = o["name"]?.jsonPrimitive?.contentOrNull ?: pkg,
                lang = o["lang"]?.jsonPrimitive?.contentOrNull.orEmpty(),
                version = version,
                lib = version.split('.').take(2).joinToString(".").toDoubleOrNull(),
                nsfw = (o["nsfw"] as? JsonPrimitive)?.let { it.booleanOrNull ?: (it.contentOrNull == "1") } ?: false,
            )
        }
        return apkState(link, entries)
    }

    private suspend fun apkState(link: String, entries: List<ApkIndexEntry>): AddState.Repo {
        val stores = getExtensionStores.get()
        val list = entries.map { e ->
            AvailableSource(
                id = "apk:${e.pkg}",
                name = e.name.removePrefix("Tachiyomi: "),
                lang = e.lang,
                runnable = e.lib != null && e.lib in APK_LIB_VERSIONS,
                installed = false,
                kind = SourceKind.MANGA,
                repoUrl = link,
                version = e.version,
                icon = null,
                nsfw = e.nsfw,
            )
        }
        val installed = extensionManager.loadedExtensionsFlow.first().map { it.pkgName }.toSet()
        return AddState.Repo(
            link = link,
            flavor = RepoFlavor.APK,
            name = hostOf(link),
            signed = false,
            picks = list.map { it.copy(installed = it.id.removePrefix("apk:") in installed) },
            alreadyAdded = stores.any { it.indexUrl == link },
        )
    }

    private fun jsPreview(link: String, body: String, languages: List<String>): AddState {
        val infos = Json { ignoreUnknownKeys = true }.decodeFromString(
            kotlinx.serialization.builtins.ListSerializer(JsExtensionInfo.serializer()),
            body,
        )
        val installed = jsManager.installed.value.orEmpty()
        val list = infos.map { info ->
            AvailableSource(
                id = "js:${info.pkg}",
                name = info.name,
                lang = info.lang,
                runnable = info.api <= JS_HOST_API_LEVEL,
                installed = info.pkg in installed,
                kind = SourceKind.MANGA,
                repoUrl = link,
                version = info.versionName,
                icon = null,
                nsfw = info.nsfw,
            )
        }
        return AddState.Repo(link, RepoFlavor.JS, hostOf(link), true, list, link in jsManager.repositories.value)
    }

    private fun mediaPreview(link: String, body: String, languages: List<String>): AddState {
        val index = MediaRepoParser.parse(link, body)
        val installed = mediaManager.installed.value.orEmpty()
        val list = index.entries.map { entry ->
            val types = entry.type.map { it.lowercase() }
            AvailableSource(
                id = "media:${entry.sourceId}",
                name = entry.name,
                lang = entry.lang,
                runnable = entry.mediaApi <= MEDIA_API_LEVEL,
                installed = entry.sourceId in installed,
                kind = if (types.isEmpty() || "anime" in types) SourceKind.ANIME else SourceKind.MOVIES_TV,
                repoUrl = link,
                version = entry.version,
                icon = entry.iconUrl,
                unverified = !entry.verified,
                nsfw = entry.nsfw,
            )
        }
        val added = mediaManager.repositories.value.any { it.url == link }
        return AddState.Repo(link, RepoFlavor.MEDIA, index.name, index.format != MediaRepoFormat.ZANGETSU, list, added)
    }

    private fun novelPreview(link: String, body: String, languages: List<String>): AddState {
        val index = NovelRepoParser.parse(link, body)
        val installed = novelInstalled.value
        val list = index.entries.map { entry ->
            AvailableSource(
                id = "novel:${entry.pluginId}",
                name = entry.name,
                lang = entry.languageCode,
                runnable = true,
                installed = entry.pluginId in installed,
                kind = SourceKind.NOVELS,
                repoUrl = link,
                version = entry.version,
                icon = entry.iconUrl,
            )
        }
        return AddState.Repo(link, RepoFlavor.NOVEL, index.name, true, list, false)
    }

    private fun hostOf(link: String): String = runCatching { java.net.URI(link).host }.getOrNull() ?: link

    private fun updateRepo(block: (AddState.Repo) -> AddState.Repo) = add.update {
        if (it is AddState.Repo) block(it) else it
    }

    /** Adds the repository and installs the sources of [picked] ([picked] empty: only the repository). */
    fun addRepo(picked: List<AvailableSource>) {
        val state = add.value as? AddState.Repo ?: return
        updateRepo { it.copy(busy = true, error = null) }
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val toInstall = addRepository(state, picked) + addSiblings(state, picked.isEmpty())
                add.value = AddState.Closed
                if (toInstall.isNotEmpty()) install(toInstall)
                refresh()
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                val message = when (state.flavor) {
                    RepoFlavor.APK -> RepositoryLinkError.message(context, e, MR.strings.repo_link_hint_extensions)
                    else -> mediaErrorMessage(context, e)
                }
                updateRepo { it.copy(busy = false, error = message) }
            }
        }
    }

    /** Adds the repositories next to the main one, and returns their sources your languages tick (none: [onlyRepos]). */
    private suspend fun addSiblings(state: AddState.Repo, onlyRepos: Boolean): List<AvailableSource> {
        val languages = languages.value
        return state.siblings.flatMap { sibling ->
            try {
                val ids = if (onlyRepos) emptySet() else SourceGrouping.group(sibling.picks, languages).ticked.toSet()
                addRepository(sibling, sibling.picks.filter { it.id in ids })
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Could not add the sibling repository ${sibling.link}" }
                emptyList()
            }
        }
    }

    /** Adds the repository and finds [picked] again in what it now lists, as installable sources. */
    private suspend fun addRepository(state: AddState.Repo, picked: List<AvailableSource>): List<AvailableSource> {
        val ids = picked.map { it.id }.toSet()
        return when (state.flavor) {
            RepoFlavor.APK -> {
                addExtensionStore(state.link).getOrThrow()
                extensionManager.findAvailableExtensions()
                val store = getExtensionStores.get().firstOrNull {
                    it.indexUrl == state.link ||
                        it.extensionListUrl == state.link
                }
                extensionManager.availableExtensionsFlow.value
                    .filter { "apk:${it.pkgName}" in ids && (store == null || it.store.indexUrl == store.indexUrl) }
                    .map { ext -> picked.first { it.id == "apk:${ext.pkgName}" }.copy(origin = SourceOrigin.Apk(ext)) }
            }
            RepoFlavor.JS -> {
                jsManager.addRepository(state.link)
                jsManager.available.value.filter { "js:${it.pkg}" in ids }
                    .map { info -> picked.first { it.id == "js:${info.pkg}" }.copy(origin = SourceOrigin.Js(info)) }
            }
            RepoFlavor.MEDIA -> {
                val index = mediaManager.addRepository(state.link)
                index.entries.filter { "media:${it.sourceId}" in ids }
                    .map { entry ->
                        picked.first { it.id == "media:${entry.sourceId}" }.copy(origin = SourceOrigin.Media(entry))
                    }
            }
            RepoFlavor.NOVEL -> {
                val index = novels.addRepository(state.link)
                index.entries.filter { "novel:${it.pluginId}" in ids }
                    .map { entry ->
                        picked.first { it.id == "novel:${entry.pluginId}" }.copy(origin = SourceOrigin.Novel(entry))
                    }
            }
        }
    }

    fun addAniyomi() {
        val state = add.value as? AddState.AniyomiRepo ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                mediaManager.addRepository(state.link)
                add.value = AddState.Closed
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = mediaErrorMessage(context, e))
            }
        }
    }

    fun addAddon(showCatalogs: Boolean) {
        val state = add.value as? AddState.Addon ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                stremio.install(state.preview)
                if (!showCatalogs) hideCatalogs(state.preview.manifest.id)
                add.value = AddState.Closed
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = mediaErrorMessage(context, e))
            }
        }
    }

    private fun hideCatalogs(manifestId: String) {
        val addon = stremio.addons.value.orEmpty().firstOrNull { it.manifest.id == manifestId } ?: return
        val ids = StremioSelection.discoverCatalogs(addon).map { discoverRowId(addon, it) }
        stremioPreferences.discoverHidden.set(stremioPreferences.discoverHidden.get() + ids)
    }

    fun addPlugins() {
        val state = add.value as? AddState.Plugins ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                plugins.add(state.link)
                add.value = AddState.Closed
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = mediaErrorMessage(context, e))
            }
        }
    }

    private companion object {
        val APK_LIB_VERSIONS = setOf(1.4, 1.6)
        const val PROBE_TIMEOUT_SECONDS = 5L
        const val PROBE_BYTES = 64
        const val MAX_BODY = 24 * 1024 * 1024
        val ACTIVE = setOf(InstallStep.QUEUED, InstallStep.WORKING)
    }
}

/**
 * Runs [update] for every key in turn: all rows show as waiting at once, and a failure marks its row without
 * stopping the rest.
 */
internal suspend fun runUpdates(
    keys: Collection<String>,
    setStep: (String, InstallStep) -> Unit,
    update: suspend (String) -> Unit,
) {
    keys.forEach { setStep(it, InstallStep.QUEUED) }
    for (key in keys) {
        setStep(key, InstallStep.WORKING)
        val ok = runCatching { update(key) }
            .onFailure { if (it is CancellationException) throw it }
            .isSuccess
        setStep(key, if (ok) InstallStep.DONE else InstallStep.FAILED)
    }
}
