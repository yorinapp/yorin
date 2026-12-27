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
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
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
import mihon.feature.aidoku.AidokuList
import mihon.feature.aidoku.AidokuManager
import mihon.feature.aidoku.AidokuNative
import mihon.feature.aidoku.aidokuJson
import mihon.feature.browse.repos.RepositoryLinkError
import mihon.feature.hosts.IReaderIndex
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.KotatsuManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.jssources.JS_HOST_API_LEVEL
import mihon.feature.jssources.JsExtensionInfo
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.jssources.ShimFormat
import mihon.feature.jssources.ShimRepoEntry
import mihon.feature.jssources.ShimRepoReader
import mihon.feature.jssources.ShimVersions
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.media.cloudstream.CloudStreamLinks
import mihon.feature.media.cloudstream.CompanionInstall
import mihon.feature.media.hayase.HayaseKind
import mihon.feature.media.hayase.HayaseSourceManager
import mihon.feature.media.nuvio.NuvioPlugins
import mihon.feature.media.runtime.MEDIA_API_LEVEL
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.MediaRepoParser
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.runtime.SoraModule
import mihon.feature.media.runtime.mediaSourceId
import mihon.feature.media.seanime.SeanimeKind
import mihon.feature.media.seanime.SeanimeListing
import mihon.feature.media.seanime.SeanimeManifest
import mihon.feature.media.seanime.SeanimeMarketplace
import mihon.feature.media.seanime.SeanimeRows
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioPreferences
import mihon.feature.media.stremio.StremioSelection
import mihon.feature.media.stremio.ui.discoverRowId
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.novels.ireader.IReaderEntry
import mihon.feature.novels.mana.ManaBooks
import mihon.feature.novels.runtime.NovelRepoEntry
import mihon.feature.novels.runtime.NovelRepoParser
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerRules
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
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
    private val aidokuManager: AidokuManager,
    private val kotatsuManager: KotatsuManager,
    private val shosetsuManager: ShosetsuManager,
    private val ireaderManager: IReaderManager,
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
    private val hayase: HayaseSourceManager,
) : ViewModel() {

    private val novelCatalog = MutableStateFlow<List<NovelRepoEntry>>(emptyList())
    private val novelUpdates = MutableStateFlow<Map<String, NovelRepoEntry>>(emptyMap())
    private class SeanimeOffer(val manifest: SeanimeManifest, val code: ByteArray)

    private val seanimeOffers = MutableStateFlow<Map<String, SeanimeOffer>>(emptyMap())
    private val ireaderUpdates = MutableStateFlow<Map<String, IReaderEntry>>(emptyMap())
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
    val languages: StateFlow<List<String>> = combine(
        sourcePreferences.enabledLanguages.changes(),
        sourcePreferences.languageOrder.changes(),
    ) { set, order -> LanguageGroups.ordered(set, order, Locale.getDefault().language) }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    val showEvery: StateFlow<Boolean> = sourcePreferences.showEveryLanguage.changes()
        .stateIn(viewModelScope, SharingStarted.Eagerly, sourcePreferences.showEveryLanguage.get())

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
                langs = ext.sources.map { it.lang }.distinct(),
                nsfw = ext.contentWarning != mihon.domain.extension.model.ContentWarning.SAFE,
                origin = SourceOrigin.Apk(ext),
            )
        }
        val updates = (loaded + notLoaded).filter { it.hasUpdate }
            .map { SourceUpdate(ManagedRef.MangaExtension(it.pkgName).key, it.name) }
        offered to updates
    }

    private val js =
        combine(jsManager.available, jsManager.installed, jsManager.shimUpdates) { available, installed, _ ->
            val current = installed.orEmpty()
            val offered = available.map { info ->
                AvailableSource(
                    id = "js:${info.pkg}",
                    name = info.name,
                    lang = info.lang,
                    runnable = true,
                    installed = info.pkg in current,
                    kind = SourceKind.MANGA,
                    repoUrl = jsManager.listUrlOf(info.pkg) ?: jsManager.repositories.value.firstOrNull() ?: "",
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

    private val aidoku = combine(aidokuManager.available, aidokuManager.installed) { available, installed ->
        val current = installed.orEmpty()
        val offered = available.entries.map { entry ->
            val lists = available.listedIn[entry.id].orEmpty()
            AvailableSource(
                id = "aidoku:${entry.id}",
                name = entry.name,
                lang = entry.lang,
                runnable = aidokuManager.isAvailable,
                installed = entry.id in current,
                kind = SourceKind.MANGA,
                repoUrl = lists.firstOrNull() ?: "",
                alsoIn = lists.drop(1),
                version = entry.version.toString(),
                icon = entry.iconUrl,
                unverified = true,
                nsfw = entry.nsfw,
                origin = SourceOrigin.Aidoku(entry),
            )
        }
        val updates = current.values.filter { aidokuManager.hasUpdate(it) }
            .map { SourceUpdate(ManagedRef.AidokuExtension(it.entry.id).key, it.entry.name) }
        offered to updates
    }

    private val shosetsu = combine(shosetsuManager.available, shosetsuManager.installed) { available, installed ->
        val current = installed.orEmpty()
        val offered = available.map { shosetsuPick(it, installed = it.entry.id.toString() in current) }
        val updates = current.values.filter { shosetsuManager.hasUpdate(it) }.map {
            SourceUpdate(ManagedRef.ShosetsuExtension(it.meta.entry.id.toString()).key, it.meta.entry.name)
        }
        offered to updates
    }

    private val ireader = combine(ireaderManager.available, ireaderManager.installed) { available, installed ->
        val current = installed.orEmpty()
        val offered = available.map { ireaderPick(it, installed = it.entry.pkg in current) }
        val updates = current.values.filter { ireaderManager.hasUpdate(it) }.map {
            SourceUpdate(ManagedRef.IReaderExtension(it.meta.entry.pkg).key, it.meta.entry.name)
        }
        offered to updates
    }

    private fun shosetsuPick(offer: ShosetsuManager.Offered, installed: Boolean) = AvailableSource(
        id = "shosetsu:${offer.entry.id}",
        name = offer.entry.name,
        lang = offer.entry.lang,
        runnable = true,
        installed = installed,
        kind = SourceKind.NOVELS,
        repoUrl = offer.repo.url,
        version = offer.entry.version,
        icon = offer.entry.imageUrl?.ifBlank { null },
        unverified = true,
        origin = SourceOrigin.Shosetsu(offer),
    )

    private fun ireaderPick(offer: IReaderManager.Offered, installed: Boolean) = AvailableSource(
        id = "ireader:${offer.entry.pkg}",
        name = offer.entry.name,
        lang = offer.entry.lang,
        runnable = true,
        installed = installed,
        kind = SourceKind.NOVELS,
        repoUrl = offer.repoUrl,
        version = offer.entry.version,
        icon = null,
        unverified = true,
        nsfw = offer.entry.nsfw,
        origin = SourceOrigin.IReader(offer),
    )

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

    private val seanime = combine(
        jsManager.marketplaces,
        jsManager.installed,
        mediaManager.installed,
        hayase.installed,
    ) { marketplaces, js, media, torrents ->
        val installed = buildSet {
            js.orEmpty().keys.forEach { add(ManagedRef.JsExtension(it).key) }
            media.orEmpty().keys.forEach { add(ManagedRef.MediaSource(it).key) }
            torrents.orEmpty().forEach { add(ManagedRef.HayaseSource(it.sourceId).key) }
        }
        seanimeOffered(marketplaces.values.flatten(), installed)
    }

    private val novel =
        combine(novelCatalog, novelInstalled, novelUpdates, seanimeOffers) { catalog, installed, updates, offers ->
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
            offered to (
                updates.map { (id, entry) -> SourceUpdate(ManagedRef.NovelPlugin(id).key, entry.name) } +
                    offers.map { (link, offer) -> SourceUpdate("seanime-source:$link", offer.manifest.name) }
                )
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
        combine(js, aidoku, ::Pair),
        combine(media, anime, ::Pair),
        combine(novel, shosetsu, ireader, ::Triple),
        combine(loadingCatalog, seeded, seanime, ::Triple),
    ) { a, (j, d), (m, y), (n, h, r), (loading, seed, market) ->
        State(
            available = a.first + j.first + d.first + m.first + y.first + n.first + h.first + r.first + market +
                seed,
            updates = a.second + j.second + d.second + m.second + y.second + n.second + h.second + r.second,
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
                    async { runCatching { aidokuManager.refresh(reload = true) } },
                    async { runCatching { shosetsuManager.refresh() } },
                    async { runCatching { ireaderManager.refresh() } },
                    async { runCatching { mediaManager.refresh() } },
                    async { loadNovels() },
                    async { loadSeanimeUpdates() },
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
            val ireader = novels.ireaderUpdates()
            ireaderUpdates.value = ireader.associate { (plugin, entry) -> plugin.pluginId to entry }
            novelUpdates.value = mihon.feature.novels.runtime.NovelPluginStore.updates(installed, indexes)
                .associate { (plugin, entry) -> plugin.pluginId to entry } +
                ireader.associate { (plugin, entry) -> plugin.pluginId to entry.novelEntry() }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.WARN, e) { "Couldn't read the novel repositories" }
        }
    }

    /** A Seanime manga source updates from its manifest address: offers the manifest's version when it is newer. */
    private suspend fun loadSeanimeUpdates() {
        // (manifest address, installed version, what it is installed as)
        val installed = buildList {
            for (have in jsManager.installed.value.orEmpty().values) {
                if (ShimFormat.ofPkg(have.info.pkg) == ShimFormat.SEANIME) {
                    add(Triple(have.repository, have.info.versionName, SeanimeKind.MANGA))
                }
            }
            for (have in mediaManager.installed.value.orEmpty().values) {
                if (have.entry.format == MediaRepoFormat.SEANIME) {
                    add(Triple(have.entry.repoUrl, have.entry.version, SeanimeKind.STREAM))
                }
            }
            for (have in hayase.installed.value.orEmpty()) {
                if (have.sourceId.startsWith("seanime") && have.kind == HayaseKind.TORRENT) {
                    add(Triple(have.manifestUrl, have.extension.version, SeanimeKind.TORRENT))
                }
            }
        }
        val offers = mutableMapOf<String, SeanimeOffer>()
        for ((link, version, kind) in installed) {
            try {
                val manifest = hayase.readSeanimeManifest(link, fetch(link) ?: continue)
                if (manifest.kind != kind || !ShimVersions.isNewer(manifest.version, version)) continue
                val code =
                    manifest.inlinePayload?.toByteArray() ?: manifest.payloadUrl?.let { fetchBytes(it) } ?: continue
                if (kind == SeanimeKind.MANGA) {
                    jsManager.offerShimUpdate(
                        ShimRepoEntry(
                            format = ShimFormat.SEANIME,
                            repoUrl = link,
                            id = manifest.id,
                            name = manifest.name,
                            version = manifest.version,
                            lang = manifest.lang,
                            nsfw = manifest.nsfw,
                            iconUrl = manifest.icon,
                            websiteUrl = manifest.website,
                            raw = manifest.entry(link),
                            codeUrl = null,
                            inlineCode = code,
                        ),
                    )
                } else {
                    offers[link] = SeanimeOffer(manifest, code)
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Couldn't check a Seanime source for updates" }
            }
        }
        seanimeOffers.value = offers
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
            is SourceOrigin.Aidoku -> aidokuManager.install(origin.entry)
            is SourceOrigin.Aniyomi -> check(aniyomi.installNow(origin.extension) != ApkStep.Error) {
                "Install failed"
            }
            is SourceOrigin.Media -> mediaManager.install(origin.entry)
            is SourceOrigin.Novel -> novels.install(origin.entry)
            is SourceOrigin.Shosetsu -> shosetsuManager.install(origin.offer)
            is SourceOrigin.IReader -> ireaderManager.install(origin.offer)
            is SourceOrigin.Seanime -> installListing(origin.listing)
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
                if (pkg in jsManager.shimUpdates.value) {
                    jsManager.updateShim(pkg)
                } else {
                    jsManager.available.value.firstOrNull { it.pkg == pkg }?.let { jsManager.install(it) }
                }
            }
            key.startsWith("aidoku-ext:") -> {
                val id = key.removePrefix("aidoku-ext:")
                aidokuManager.available.value.entries.firstOrNull { it.id == id }?.let { aidokuManager.install(it) }
            }
            key.startsWith("shosetsu-ext:") -> {
                val id = key.removePrefix("shosetsu-ext:")
                shosetsuManager.available.value.firstOrNull { it.entry.id.toString() == id }
                    ?.let { shosetsuManager.install(it) }
            }
            key.startsWith("ireader-ext:") -> {
                val pkg = key.removePrefix("ireader-ext:")
                ireaderManager.available.value.firstOrNull { it.entry.pkg == pkg }?.let { ireaderManager.install(it) }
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
            key.startsWith("seanime-source:") -> {
                val link = key.removePrefix("seanime-source:")
                seanimeOffers.value[link]?.let { installSeanime(link, it.manifest, it.code) }
                seanimeOffers.update { it - link }
            }
            key.startsWith("novel-plugin:") -> {
                val id = key.removePrefix("novel-plugin:")
                val ireader = ireaderUpdates.value[id]
                if (ireader != null) {
                    novels.updateIReader(ireader)
                    ireaderUpdates.update { it - id }
                } else {
                    novelUpdates.value[id]?.let { novels.install(it) }
                }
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
        val text = SourceLinks.normalize(link)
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
        // A parser file is only fetched when the user adds it: it can be large and is not a list to read
        if (SourceLinks.detectFormat(link).format == "kotatsu") return AddState.Kotatsu(link)
        // The body wins over the address, so every http(s) link is fetched; add-on and CloudStream schemes are not
        val bytes = if (link.startsWith("http", ignoreCase = true)) fetchBytes(link) else null
        val binary = bytes?.takeIf { ApkIndexPreview.looksBinary(it) }
        // A gzipped text reply reads like a plain one once unpacked
        val body = when {
            bytes == null -> null
            binary == null -> bytes.toString(Charsets.UTF_8)
            else -> ApkIndexPreview.asText(binary)
        }
        formatState(link, body)?.let { return it }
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
            kind == SourceLinkKind.AIDOKU_LIST && !aidokuManager.isAvailable -> AddState.Aidoku(link)
            kind == SourceLinkKind.AIDOKU_LIST -> aidokuPreview(link, body.orEmpty())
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
     * The formats the shims carry (Sora, Hayase) and the ones this device doesn't run (their words, nothing is added);
     * null for every other link, which the older kinds read. `contracts/fixtures/sources/format-links.json`.
     */
    private suspend fun formatState(link: String, body: String?): AddState? {
        val format = SourceLinks.detectFormat(link, body).format
        SourceNotices.forBody(body)?.let { return AddState.Failed(link, it) }
        // A repository given as its folder or its page (which may answer HTML or 404) has its index file inside it,
        // found by its JSON shape (RepoPageResolver), then read like a pasted link.
        if (format == null && link.startsWith("http", true)) {
            when (val hit = RepoPageResolver.resolve(link, body) { fetch(it) }) {
                is PageHit.Notice -> return AddState.Failed(link, hit.message)
                is PageHit.Index -> {
                    if (hit.format == "kotatsu") return AddState.Kotatsu(hit.url)
                    // A published APK repository is read like its pasted link
                    if (hit.format == "mihon" || hit.format == "aniyomi") return readOne(hit.url)
                    return formatState(hit.url, hit.body) ?: readOne(hit.url)
                }
                null -> Unit
            }
        }
        return when (format) {
            "paperback", "mana", "suwatte" -> {
                val text = body ?: return null
                val repoUrl = SourceLinks.detectFormat(link, body).repoUrl ?: link
                AddState.Shim(
                    link,
                    ShimRepoReader.read(ShimFormat.of(format)!!, repoUrl, text),
                )
            }
            "seanime" -> {
                val text = body ?: return null
                if (text.trimStart().startsWith("[")) return marketplaceState(link, text)
                AddState.Seanime(link, hayase.readSeanimeManifest(link, text))
            }
            "sora" -> {
                val text = body ?: return null
                AddState.Sora(link, SoraModule.parse(link, text), text, added = isSoraAdded(link))
            }
            "hayase" -> {
                val manifest = hayase.readManifest(link, body)
                AddState.Hayase(link, manifest.name ?: link, manifest.extensions)
            }
            "shosetsu" -> {
                val text =
                    body ?: return AddState.Failed(link, context.stringResource(MR.strings.src_hosted_unreadable))
                try {
                    shosetsuPreview(link, text)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    AddState.Failed(link, e.message ?: context.stringResource(MR.strings.src_hosted_unreadable))
                }
            }
            "ireader" -> {
                val text =
                    body ?: return AddState.Failed(link, context.stringResource(MR.strings.src_hosted_unreadable))
                // One IReader index lists JS bundles and APK/JAR extensions; one with JS sources installs those
                // through the shim (sources step 3), one without through the JVM host (step 4).
                val js = runCatching { IReaderEntry.parse(link, text) }.getOrNull()
                if (js != null && js.any { it.supported }) return AddState.IReader(link, js)
                try {
                    ireaderPreview(link, text)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    AddState.Failed(link, e.message ?: context.stringResource(MR.strings.src_hosted_unreadable))
                }
            }
            else -> SourceFormats.refusal(format)?.let { AddState.Failed(link, it) }
        }
    }

    private fun shosetsuPreview(link: String, body: String): AddState {
        val repo = app.yorin.sourcehosts.shosetsu.ShosetsuRepoParser.parse(link, body)
        val installed = shosetsuManager.installed.value.orEmpty()
        val picks = repo.scripts.map { shosetsuPick(ShosetsuManager.Offered(it, repo), it.id.toString() in installed) }
            .map { it.copy(origin = null) }
        return AddState.Repo(
            link,
            RepoFlavor.SHOSETSU,
            hostOf(link),
            false,
            picks,
            link in shosetsuManager.repositories.value,
        )
    }

    private fun ireaderPreview(link: String, body: String): AddState {
        val entries = IReaderIndex.parse(link, body)
        val installed = ireaderManager.installed.value.orEmpty()
        val picks = entries.map {
            ireaderPick(IReaderManager.Offered(it, link), it.pkg in installed).copy(origin = null)
        }
        return AddState.Repo(
            link,
            RepoFlavor.IREADER,
            hostOf(link),
            false,
            picks,
            link in ireaderManager.repositories.value,
        )
    }

    /** Downloads the Kotatsu parser file and loads it; the sources it adds, and the parsers that could not run. */
    fun addKotatsu() {
        val state = add.value as? AddState.Kotatsu ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val installed = kotatsuManager.add(state.link)
                add.value = state.copy(
                    busy = false,
                    added = installed.sources.map { it.name },
                    notLoaded = installed.notLoaded.map { "${it.name}: ${it.reason}" },
                )
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = e.message ?: mediaErrorMessage(context, e))
            }
        }
    }

    /** Installs every source of the repository that can run here; the first failure is shown. */
    fun addShim(ids: Set<String>) {
        val state = add.value as? AddState.Shim ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            var added = 0
            var error: String? = null
            for (entry in state.repo.entries.filter { it.id in ids && it.unsupported == null }) {
                try {
                    installShimSource(entry)
                    added++
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = error ?: "${entry.name}: ${e.message ?: e}"
                }
            }
            add.value = state.copy(busy = false, error = error, added = added.takeIf { it > 0 })
        }
    }

    /**
     * Installs a manga shim source. A Mana source whose chapters are documents (a book source, [ManaBooks]'s rule on
     * its code) is installed in Novels instead, where it reads as text.
     */
    private suspend fun installShimSource(entry: ShimRepoEntry) {
        val codeUrl = entry.codeUrl
        if (entry.format != ShimFormat.MANA || entry.inlineCode != null || codeUrl == null) {
            jsManager.installShim(entry)
            return
        }
        val code = fetchBytes(codeUrl) ?: error("Couldn't read $codeUrl")
        if (ManaBooks.isDocumentSource(code.toString(Charsets.UTF_8))) {
            novels.installMana(ManaBooks.novelEntry(entry.raw, codeUrl, entry.iconUrl), entry.raw.toString(), code)
        } else {
            jsManager.installShim(entry, code)
        }
    }

    /**
     * A marketplace row names the extension's own manifest, which is where its code is: that one is read in place of
     * the summary. Answers its address too, or null when [manifest] already had its code.
     */
    private suspend fun completeSeanime(link: String, manifest: SeanimeManifest): Pair<String?, SeanimeManifest> {
        val row = Json.parseToJsonElement(manifest.text) as? JsonObject ?: return null to manifest
        val address = SeanimeRows.ownManifest(row, link) ?: return null to manifest
        val text = fetch(address) ?: error("Couldn't read the manifest of ${manifest.name}")
        return address to hayase.readSeanimeManifest(address, text)
    }

    /** Installs the Seanime extension by what it is; the same manifest again replaces it in place. */
    private suspend fun installSeanime(link: String, manifest: SeanimeManifest, code: ByteArray) {
        val entry = manifest.entry(link)
        when (manifest.kind) {
            SeanimeKind.MANGA -> jsManager.installShim(
                ShimRepoEntry(
                    format = ShimFormat.SEANIME,
                    repoUrl = link,
                    id = manifest.id,
                    name = manifest.name,
                    version = manifest.version,
                    lang = manifest.lang,
                    nsfw = manifest.nsfw,
                    iconUrl = manifest.icon,
                    websiteUrl = manifest.website,
                    raw = entry,
                    codeUrl = null,
                ),
                code,
            )
            SeanimeKind.STREAM -> mediaManager.installSeanime(
                manifestUrl = link,
                name = manifest.name,
                version = manifest.version,
                iconUrl = manifest.icon,
                baseUrl = manifest.website,
                lang = manifest.lang,
                entryJson = entry.toString(),
                code = code,
            )
            SeanimeKind.TORRENT -> hayase.installSeanimeTorrent(link, manifest.torrentExtension(), entry, code)
            else -> error(manifest.reason ?: "${manifest.name} cannot run here")
        }
    }

    private fun marketplaceState(link: String, text: String): AddState =
        AddState.SeanimeMarketplace(link, SeanimeMarketplace.read(link, text).orEmpty())

    /** Reads the listed manifest with the shim, fetches its code, then installs it by kind. */
    private suspend fun installListing(listing: SeanimeListing) {
        val (address, manifest) = completeSeanime(
            listing.marketplace,
            hayase.readSeanimeManifest(listing.manifestUrl, listing.json),
        )
        val code = manifest.inlinePayload?.toByteArray()
            ?: manifest.payloadUrl?.let { fetchBytes(it) }
            ?: error("${manifest.name} has no code")
        installSeanime(address ?: listing.manifestUrl, manifest, code)
    }

    /** Keeps the marketplace as a repository and installs the picked extensions one by one. */
    fun addMarketplace(keys: Set<String>) {
        val state = add.value as? AddState.SeanimeMarketplace ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            jsManager.addMarketplace(state.link, state.items)
            var added = 0
            val failures = mutableListOf<String>()
            for (listing in state.items.filter { it.key in keys && it.unsupported == null }) {
                try {
                    installListing(listing)
                    added++
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failures += "${listing.name}: ${e.message ?: e}"
                }
            }
            add.value = state.copy(
                busy = false,
                error = failures.takeIf { it.isNotEmpty() }?.joinToString("\n"),
                added = added.takeIf { it > 0 },
            )
        }
    }

    /** Installs the Seanime extension by what it is: a manga source, an anime stream or a torrent provider. */
    fun addSeanime() {
        val state = add.value as? AddState.Seanime ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val (address, manifest) = completeSeanime(state.link, state.manifest)
                val code = manifest.inlinePayload?.toByteArray()
                    ?: manifest.payloadUrl?.let { fetchBytes(it) }
                    ?: error("${manifest.name} has no code")
                installSeanime(address ?: state.link, manifest, code)
                add.value = state.copy(busy = false, added = true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = e.message ?: e.toString())
            }
        }
    }

    /** Installs the sources of [ids] that have a JavaScript bundle. */
    fun addIReader(ids: Set<String>) {
        val state = add.value as? AddState.IReader ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            var added = 0
            var failure: String? = null
            var runtimeText: String? = null
            for (entry in state.entries.filter { it.id in ids && it.supported }) {
                try {
                    val runtimeUrl = entry.runtimeUrl
                    val runtime = runtimeUrl?.let { runtimeText ?: fetch(it).also { text -> runtimeText = text } }
                    val code = fetchBytes(entry.jsUrl!!) ?: error("Couldn't read ${entry.jsUrl}")
                    novels.installIReader(entry.novelEntry(), entry.raw.toString(), runtime, code)
                    jsManager.addShimRepository(ShimFormat.IREADER, state.link)
                    added++
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    failure = failure ?: "${entry.name}: ${e.message ?: e}"
                }
            }
            add.value = state.copy(busy = false, error = failure, added = added.takeIf { it > 0 })
        }
    }

    private fun isSoraAdded(link: String) =
        mediaManager.installed.value.orEmpty().containsKey(mediaSourceId(link, SoraModule.KEY))

    fun addSora() {
        val state = add.value as? AddState.Sora ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                mediaManager.installSora(state.link, state.text)
                add.value = state.copy(busy = false, added = true)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                add.value = state.copy(busy = false, error = mediaErrorMessage(context, e))
            }
        }
    }

    /** Installs every extension of the manifest that can run here; the first failure is shown. */
    fun addHayase() {
        val state = add.value as? AddState.Hayase ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            var added = 0
            var error: String? = null
            for (extension in state.extensions.filter { it.supported }) {
                try {
                    hayase.install(state.link, extension)
                    added++
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    error = error ?: "${extension.name}: ${mediaErrorMessage(context, e)}"
                }
            }
            add.value = state.copy(busy = false, error = error, added = added.takeIf { it > 0 })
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
        if (entries.any { "animeextension" in it.pkg }) return aniyomiState(link, entries)
        return apkState(link, entries)
    }

    private suspend fun apkPreview(link: String, body: String, languages: List<String>): AddState {
        val anime = body.contains("animeextension")
        val base = link.substringBefore('?').substringBeforeLast('/')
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
                langs = (o["sources"] as? JsonArray).orEmpty()
                    .mapNotNull { ((it as? JsonObject)?.get("lang") as? JsonPrimitive)?.contentOrNull }
                    .distinct(),
                icon = "$base/icon/$pkg.png",
            )
        }
        return if (anime) aniyomiState(link, entries) else apkState(link, entries)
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
                icon = e.icon,
                nsfw = e.nsfw,
                langs = e.langs,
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

    private suspend fun aniyomiState(link: String, entries: List<ApkIndexEntry>): AddState.AniyomiRepo {
        val installed = aniyomi.installed.value.keys
        return AddState.AniyomiRepo(
            link,
            entries.map { e ->
                AvailableSource(
                    id = "aniyomi:${e.pkg}",
                    name = e.name.substringAfter("Aniyomi: "),
                    lang = e.lang,
                    runnable = true,
                    installed = e.pkg in installed,
                    kind = SourceKind.ANIME,
                    repoUrl = link,
                    version = e.version,
                    icon = e.icon,
                    nsfw = e.nsfw,
                    langs = e.langs,
                )
            },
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

    private fun aidokuPreview(link: String, body: String): AddState {
        val list = aidokuJson.decodeFromString(
            AidokuList.serializer(),
            AidokuNative.parseList(body.toByteArray(), link),
        )
        val installed = aidokuManager.installed.value.orEmpty()
        val picks = list.sources.map { entry ->
            AvailableSource(
                id = "aidoku:${entry.id}",
                name = entry.name,
                lang = entry.lang,
                runnable = true,
                installed = entry.id in installed,
                kind = SourceKind.MANGA,
                repoUrl = link,
                version = entry.version.toString(),
                icon = entry.iconUrl,
                unverified = true,
                nsfw = entry.nsfw,
            )
        }
        return AddState.Repo(
            link,
            RepoFlavor.AIDOKU,
            list.name?.ifBlank { null } ?: hostOf(link),
            false,
            picks,
            link in aidokuManager.repositories.value,
        )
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
                val ids = if (onlyRepos) {
                    emptySet()
                } else {
                    SourceGrouping.group(sibling.picks, languages, showEvery = showEvery.value).ticked.toSet()
                }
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
            RepoFlavor.AIDOKU -> {
                aidokuManager.addRepository(state.link)
                aidokuManager.available.value.entries.filter { "aidoku:${it.id}" in ids }
                    .map { entry ->
                        picked.first { it.id == "aidoku:${entry.id}" }.copy(origin = SourceOrigin.Aidoku(entry))
                    }
            }
            RepoFlavor.SHOSETSU -> {
                shosetsuManager.addRepository(state.link)
                shosetsuManager.available.value.filter { "shosetsu:${it.entry.id}" in ids }
                    .map { offer ->
                        picked.first {
                            it.id == "shosetsu:${offer.entry.id}"
                        }.copy(origin = SourceOrigin.Shosetsu(offer))
                    }
            }
            RepoFlavor.IREADER -> {
                ireaderManager.addRepository(state.link)
                ireaderManager.available.value.filter { "ireader:${it.entry.pkg}" in ids }
                    .map { offer ->
                        picked.first {
                            it.id == "ireader:${offer.entry.pkg}"
                        }.copy(origin = SourceOrigin.IReader(offer))
                    }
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

    /** Adds the repository, then installs the extensions of [ids] once it has been read. */
    fun addAniyomi(ids: Set<String>) {
        val state = add.value as? AddState.AniyomiRepo ?: return
        add.value = state.copy(busy = true, error = null)
        viewModelScope.launch(Dispatchers.IO) {
            try {
                val index = mediaManager.addRepository(state.link)
                val wanted = state.picks.filter { it.id in ids }
                if (wanted.isNotEmpty()) {
                    val listed = withTimeout(ANIYOMI_TIMEOUT_MS) {
                        aniyomi.available.first { it[index.url] != null }.getValue(index.url)
                    }
                    install(
                        wanted.mapNotNull { pick ->
                            listed.firstOrNull { "aniyomi:${it.pkgName}" == pick.id }
                                ?.let { pick.copy(origin = SourceOrigin.Aniyomi(it)) }
                        },
                    )
                }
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
        const val ANIYOMI_TIMEOUT_MS = 30_000L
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
