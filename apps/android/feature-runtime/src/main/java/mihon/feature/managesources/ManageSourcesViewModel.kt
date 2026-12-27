package mihon.feature.managesources

import android.content.Context
import androidx.compose.material3.SnackbarHostState
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.domain.source.interactor.GetSourcesWithFavoriteCount
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.data.track.suwayomi.SuwayomiApi
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.Extension
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.onStart
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mihon.domain.extension.interactor.GetExtensionStores
import mihon.domain.extension.interactor.RemoveExtensionStore
import mihon.domain.extension.model.ExtensionStore
import mihon.feature.aidoku.AidokuManager
import mihon.feature.hosts.HostedNovelSources
import mihon.feature.hosts.IReaderManager
import mihon.feature.hosts.KotatsuManager
import mihon.feature.hosts.ShosetsuManager
import mihon.feature.jssources.JsExtensionManager
import mihon.feature.media.aniyomi.AniyomiExtension
import mihon.feature.media.aniyomi.AniyomiExtensionManager
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.cloudstream.CloudStreamCompanion
import mihon.feature.media.cloudstream.CloudStreamRepo
import mihon.feature.media.hayase.HayaseSource
import mihon.feature.media.hayase.HayaseSourceManager
import mihon.feature.media.jellyfin.JellyfinServers
import mihon.feature.media.jellyfin.ServerRecord
import mihon.feature.media.nuvio.NuvioPlugins
import mihon.feature.media.nuvio.PluginRepoView
import mihon.feature.media.runtime.InstalledMediaSource
import mihon.feature.media.runtime.MediaRepoEntry
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.MediaSourceManager
import mihon.feature.media.seanime.SeanimeListing
import mihon.feature.media.shares.ShareRecord
import mihon.feature.media.shares.Shares
import mihon.feature.media.stremio.AnimeStremio
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.ui.extensions.MediaSourceGroups
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.novels.opds.OpdsServerRecord
import mihon.feature.novels.opds.OpdsServers
import mihon.feature.novels.runtime.InstalledNovelPlugin
import mihon.feature.novels.runtime.NovelSourceManager
import mihon.feature.sources.SourceKind
import mihon.feature.suwayomi.SuwayomiServerRecord
import mihon.feature.suwayomi.SuwayomiServers
import mihon.feature.suwayomi.SuwayomiSource
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerRecord
import mihon.feature.yorinserver.YorinServerRules
import shiori.domain.media.model.MediaSourceRepo
import shiori.domain.media.repository.MediaRepository
import shiori.domain.novel.model.NovelSourceRepo
import shiori.domain.novel.repository.NovelSourceRepoRepository
import tachiyomi.core.common.i18n.pluralStringResource
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR

/** Manage sources: every repository, installed source and server of the three modes, with removal. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class ManageSourcesViewModel(
    private val context: Context,
    private val extensionManager: ExtensionManager,
    getExtensionStores: GetExtensionStores,
    private val removeExtensionStore: RemoveExtensionStore,
    private val jsManager: JsExtensionManager,
    private val aidokuManager: AidokuManager,
    private val kotatsuManager: KotatsuManager,
    private val shosetsuManager: ShosetsuManager,
    private val ireaderManager: IReaderManager,
    private val hostedNovels: HostedNovelSources,
    private val mediaManager: MediaSourceManager,
    private val stremioManager: StremioAddonManager,
    private val aniyomi: AniyomiExtensionManager,
    private val plugins: NuvioPlugins,
    private val cloudStream: CloudStreamCompanion,
    private val cloudStreamTypes: CloudStreamAddonTypes,
    private val mediaServers: JellyfinServers,
    private val shares: Shares,
    private val suwayomiServers: SuwayomiServers,
    private val yorinServers: YorinServerConnections,
    private val novels: NovelSourceManager,
    private val hayase: HayaseSourceManager,
    private val novelRepos: NovelSourceRepoRepository,
    private val opds: OpdsServers,
    getSourcesWithFavoriteCount: GetSourcesWithFavoriteCount,
    mediaRepository: MediaRepository,
) : ViewModel() {

    val snackbar = SnackbarHostState()

    data class State(
        val loaded: Boolean = false,
        val items: List<ManagedItem> = emptyList(),
        val query: String = "",
        val expanded: Set<ManageSection> = emptySet(),
        /** Installed groups opened or closed against their default. */
        val toggledGroups: Set<String> = emptySet(),
        /** Keys of the selected rows; null when not selecting. */
        val selection: Set<String>? = null,
        val busy: Boolean = false,
    ) {
        fun sections(tab: ManageTab) = ManageSourcesGrouping.build(items, tab, query, expanded, toggledGroups)

        val selected: List<ManagedItem>
            get() = selection.orEmpty().let { keys -> items.filter { it.ref.key in keys } }
    }

    private val ui = MutableStateFlow(State())

    private val mangaItems = combine(
        extensionManager.installedExtensionsFlow(),
        getExtensionStores.subscribe(),
        combine(jsManager.repositories, jsManager.shimRepositories, jsManager.marketplaces) { repos, shim, market ->
            (repos + shim.map { it.url }.filter { it !in repos }) to market
        },
        jsManager.installed,
        combine(
            jsManager.broken,
            combine(aidokuManager.repositories, aidokuManager.installed, aidokuManager.broken, ::Triple),
            ::Pair,
        ),
    ) { extensions, stores, (jsRepos, marketplaces), jsInstalled, (jsBroken, aidoku) ->
        mangaRows(extensions, stores, jsRepos, marketplaces, jsInstalled, jsBroken, aidoku)
    }

    private val mediaItems = combine(
        mediaManager.repositories,
        mediaManager.installed,
        mediaManager.broken,
        mediaManager.available.onStart { emit(emptyList()) },
        combine(stremioManager.addons, cloudStreamTypes.types, jsManager.marketplaces, ::Triple),
    ) { repos, installed, broken, available, (addons, types, marketplaces) ->
        mediaRows(repos, installed, broken, available, addons, types, marketplaces)
    }

    private val animeItems = combine(
        mediaManager.repositories,
        aniyomi.installed,
        aniyomi.untrusted,
        aniyomi.available,
        combine(plugins.repos, hayase.installed, jsManager.marketplaces, ::Triple),
    ) { repos, installed, untrusted, available, (pluginRepos, hayaseInstalled, marketplaces) ->
        aniyomiRows(repos, installed, untrusted, available) + pluginRows(pluginRepos.orEmpty()) +
            hayaseRows(hayaseInstalled.orEmpty(), marketplaces)
    }

    private val serverItems = combine(
        mediaServers.servers,
        shares.shares,
        suwayomiServers.servers,
        suwayomiServers.sources,
        yorinServers.servers,
    ) { media, folders, suwayomi, suwayomiSources, yorin ->
        serverRows(media, folders, suwayomi, suwayomiSources, yorin)
    }

    private class NovelScan(val plugins: List<InstalledNovelPlugin>, val repos: List<NovelSourceRepo>)

    private val novelScan = MutableStateFlow<NovelScan?>(null)

    private val novelItems = combine(novelScan, opds.servers) { scan, books -> novelRows(scan, books) }

    /** Kotatsu parser files, and the Shosetsu and IReader repositories (their extensions are the novel rows). */
    private val hostItems = combine(
        kotatsuManager.installed,
        kotatsuManager.broken,
        shosetsuManager.repositories,
        ireaderManager.repositories,
    ) { files, broken, shosetsu, ireader -> hostRows(files.orEmpty(), broken, shosetsu, ireader) }

    /** Source id → library titles using it, manga and media together (their ids never collide). */
    val libraryTitles: StateFlow<Map<Long, Long>> = combine(
        getSourcesWithFavoriteCount.subscribe().onStart { emit(emptyList()) },
        mediaRepository.getFavoritesAsFlow().onStart { emit(emptyList()) },
    ) { manga, media ->
        manga.associate { (source, count) -> source.id to count } +
            media.groupingBy { it.sourceId }.eachCount().mapValues { it.value.toLong() }
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyMap())

    val state: StateFlow<State> = combine(
        mangaItems,
        mediaItems,
        animeItems,
        combine(serverItems, novelItems, cloudStream.state, hostItems) { servers, novel, cloud, hosts ->
            servers + novel + cloudStreamRows(cloud.repos) + hosts
        },
        ui,
    ) { manga, media, anime, servers, ui ->
        val items = manga.orEmpty() + media.orEmpty() + anime + servers
        val keys = items.mapTo(HashSet()) { it.ref.key }
        ui.copy(
            loaded = manga != null && media != null,
            items = items,
            selection = ui.selection?.filterTo(HashSet()) { it in keys },
        )
    }.stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), State())

    init {
        reloadNovels()
        viewModelScope.launch {
            runAction {
                mediaManager.start()
                stremioManager.start()
                plugins.start()
            }
        }
    }

    /** Re-reads the installed novel plugins and repositories (they live on disk and in the database). */
    fun reloadNovels() {
        viewModelScope.launch {
            val scan = withContext(Dispatchers.IO) { NovelScan(novels.installed().valid, novelRepos.getAll()) }
            novelScan.value = scan
        }
    }

    fun search(query: String) = ui.update { it.copy(query = query) }

    fun toggleExpanded(section: ManageSection) = ui.update {
        it.copy(expanded = if (section in it.expanded) it.expanded - section else it.expanded + section)
    }

    fun toggleGroup(key: String) = ui.update {
        // A search opens every group: a flip now would only show once it ends.
        if (it.query.isNotBlank()) return@update it
        it.copy(toggledGroups = if (key in it.toggledGroups) it.toggledGroups - key else it.toggledGroups + key)
    }

    fun startSelection(item: ManagedItem? = null) = ui.update { it.copy(selection = setOfNotNull(item?.ref?.key)) }

    fun endSelection() = ui.update { it.copy(selection = null) }

    fun toggleSelected(item: ManagedItem) = ui.update { state ->
        val current = state.selection ?: emptySet()
        val key = item.ref.key
        state.copy(selection = if (key in current) current - key else current + key)
    }

    fun selectAll(items: List<ManagedItem>) = ui.update { state ->
        state.copy(selection = state.selection.orEmpty() + items.map { it.ref.key })
    }

    fun plan(selected: Collection<ManagedItem>): RemovalPlan = RemovalPlan.of(selected, state.value.items)

    /** Runs [plan]: installed rows first, then repositories. APK extensions go through Android's uninstall. */
    fun remove(plan: RemovalPlan, includeCascade: Boolean) {
        viewModelScope.launch {
            ui.update { it.copy(busy = true, selection = null) }
            plan.steps(includeCascade).forEach { item -> runAction { remove(item.ref) } }
            ui.update { it.copy(busy = false) }
        }
    }

    private suspend fun remove(ref: ManagedRef) {
        when (ref) {
            is ManagedRef.MangaRepo -> removeExtensionStore(ref.indexUrl)
            is ManagedRef.JsRepo -> jsManager.removeRepository(ref.url)
            is ManagedRef.AidokuRepo -> aidokuManager.removeRepository(ref.url)
            is ManagedRef.MediaRepo -> mediaManager.removeRepository(ref.url)
            is ManagedRef.NovelRepo -> {
                novels.removeRepository(ref.url)
                reloadNovels()
            }
            is ManagedRef.NovelPlugin -> {
                val plugin = novelScan.value?.plugins?.firstOrNull { it.pluginId == ref.pluginId }
                val hosted = plugin?.ownSourceId?.let(hostedNovels::entry)
                when (hosted?.format) {
                    "shosetsu" -> shosetsuManager.uninstall(hosted.key)
                    "ireader" -> ireaderManager.uninstall(hosted.key)
                    else -> plugin?.let { novels.uninstall(it) }
                }
                reloadNovels()
            }
            is ManagedRef.ShosetsuRepo -> shosetsuManager.removeRepository(ref.url)
            is ManagedRef.IReaderRepo -> ireaderManager.removeRepository(ref.url)
            is ManagedRef.KotatsuFile -> kotatsuManager.remove(ref.file)
            is ManagedRef.ShosetsuExtension -> shosetsuManager.uninstall(ref.id)
            is ManagedRef.IReaderExtension -> ireaderManager.uninstall(ref.pkg)
            is ManagedRef.OpdsServer -> opds.remove(ref.sourceId)
            is ManagedRef.MangaExtension -> {
                val extension = (extensionManager.getLoadedExtensions() + extensionManager.getNotLoadedExtensions())
                    .firstOrNull { it.pkgName == ref.pkgName }
                if (extension != null) extensionManager.uninstallExtension(extension)
            }
            is ManagedRef.JsExtension -> jsManager.uninstall(ref.pkg)
            is ManagedRef.AidokuExtension -> aidokuManager.uninstall(ref.id)
            is ManagedRef.MediaSource -> mediaManager.uninstall(ref.sourceId)
            is ManagedRef.HayaseSource -> hayase.uninstall(ref.sourceId)
            is ManagedRef.PluginRepo -> plugins.remove(ref.url)
            is ManagedRef.CloudStreamRepo -> cloudStream.removeRepository(ref.url)
            is ManagedRef.AniyomiExtension -> aniyomi.uninstall(ref.pkgName)
            is ManagedRef.MediaServer -> mediaServers.remove(ref.sourceId)
            is ManagedRef.Share -> shares.remove(ref.sourceId)
            is ManagedRef.SuwayomiServer -> suwayomiServers.remove(ref.serverId)
            is ManagedRef.YorinServer -> yorinServers.disconnect(ref.serverId)
            is ManagedRef.StremioAddon ->
                stremioManager.addons.value
                    ?.firstOrNull { it.key == ref.addonKey }
                    ?.let { stremioManager.remove(it) }
        }
    }

    private suspend fun runAction(block: suspend () -> Unit) {
        try {
            block()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            snackbar.showSnackbar(mediaErrorMessage(context, e))
        }
    }

    private fun ExtensionManager.installedExtensionsFlow() =
        combine(loadedExtensionsFlow, notLoadedExtensionsFlow) { loaded, notLoaded -> loaded + notLoaded }

    private fun mangaRows(
        extensions: List<Extension.Installed>,
        stores: List<ExtensionStore>,
        jsRepos: List<String>,
        marketplaces: Map<String, List<SeanimeListing>>,
        jsInstalled: Map<String, JsExtensionManager.Installed>?,
        jsBroken: Map<String, JsExtensionManager.Broken>,
        aidoku: Triple<List<String>, Map<String, AidokuManager.Installed>?, Map<String, AidokuManager.Broken>>,
    ): List<ManagedItem>? {
        val (aidokuLists, aidokuInstalled, aidokuBroken) = aidoku
        if (jsInstalled == null || aidokuInstalled == null) return null
        val manga = setOf(ManageTab.MANGA)
        val repoRows = stores.map { store ->
            ManagedItem(
                ref = ManagedRef.MangaRepo(store.indexUrl),
                title = store.name,
                section = ManageSection.REPOSITORIES,
                tabs = manga,
                subtitle = label(MR.strings.manage_kind_apk_repo, store.indexUrl),
            )
        } + aidokuLists.map { url ->
            ManagedItem(
                ref = ManagedRef.AidokuRepo(url),
                title = MediaSourceGroups.repoLabel(url),
                section = ManageSection.REPOSITORIES,
                tabs = manga,
                subtitle = label(MR.strings.manage_kind_aidoku_repo, url),
            )
        } + jsRepos.map { url ->
            ManagedItem(
                ref = ManagedRef.JsRepo(url),
                title = MediaSourceGroups.repoLabel(url),
                section = ManageSection.REPOSITORIES,
                // A marketplace also lists anime providers
                tabs = if (url in marketplaces) setOf(ManageTab.MANGA, ManageTab.ANIME) else manga,
                subtitle = label(
                    if (url in marketplaces) MR.strings.src_seanime_marketplace else MR.strings.manage_kind_js_repo,
                    url,
                ),
            )
        }
        val apkRows = extensions.map { extension ->
            val sourceIds = (extension as? Extension.Loaded)?.sources?.mapTo(HashSet()) { it.id }.orEmpty()
            val server = SuwayomiApi.SOURCE_ID in sourceIds
            val repo = extension.store?.let { ManagedRef.MangaRepo(it.indexUrl) }
            val others = stores
                .filter { it.signingKey in extension.signatures && it.indexUrl != extension.store?.indexUrl }
                .mapTo(HashSet<ManagedRef>()) { ManagedRef.MangaRepo(it.indexUrl) }
            ManagedItem(
                ref = ManagedRef.MangaExtension(extension.pkgName),
                title = extension.name,
                section = if (server) ManageSection.SERVERS else ManageSection.INSTALLED,
                tabs = manga,
                subtitle = listOfNotNull(
                    context.stringResource(
                        if (server) MR.strings.manage_kind_suwayomi else MR.strings.manage_kind_extension,
                    ),
                    extension.versionName,
                    extension.lang?.uppercase()?.ifBlank { null },
                    extension.store?.name,
                ).joinToString(" · "),
                repo = repo,
                otherRepos = others,
                sourceIds = sourceIds,
                icon = extension,
                siteUrl = (extension as? Extension.Loaded)?.sources
                    ?.firstNotNullOfOrNull { (it as? eu.kanade.tachiyomi.source.online.HttpSource)?.baseUrl },
                problem = (extension as? Extension.NotLoaded)?.reason?.let { reason ->
                    when (reason) {
                        is Extension.NotLoaded.Reason.Untrusted -> context.stringResource(MR.strings.ext_untrusted)
                        Extension.NotLoaded.Reason.UnsupportedLibVersion -> "Made for an older extension version"
                        Extension.NotLoaded.Reason.Unsigned -> "Not signed"
                        Extension.NotLoaded.Reason.Malformed -> "Package is incomplete"
                        is Extension.NotLoaded.Reason.Failed -> reason.message.ifBlank { "Failed to load" }
                        Extension.NotLoaded.Reason.Filtered -> null
                    }
                },
                untrusted = (extension as? Extension.NotLoaded)?.reason is Extension.NotLoaded.Reason.Untrusted,
            )
        }
        val jsRows = jsInstalled.values.map { installed ->
            ManagedItem(
                ref = ManagedRef.JsExtension(installed.info.pkg),
                title = installed.info.name,
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = listOfNotNull(
                    mihon.feature.jssources.ShimFormat.ofPkg(installed.info.pkg)?.label
                        ?: context.stringResource(MR.strings.manage_kind_js),
                    installed.info.versionName,
                    installed.info.lang.uppercase().ifBlank { null },
                ).joinToString(" · "),
                repo = marketplaces.repoOf(installed.repository) ?: ManagedRef.JsRepo(installed.repository),
                sourceIds = installed.sources.mapTo(HashSet()) { it.id },
                icon = installed.icon,
                siteUrl = installed.info.sources.firstOrNull()?.baseUrl,
            )
        } + jsBroken.values.filter { it.pkg !in jsInstalled }.map { broken ->
            ManagedItem(
                ref = ManagedRef.JsExtension(broken.pkg),
                title = broken.pkg,
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = context.stringResource(MR.strings.manage_kind_js),
                problem = broken.reason,
            )
        }
        val aidokuRows = aidokuInstalled.values.map { installed ->
            ManagedItem(
                ref = ManagedRef.AidokuExtension(installed.entry.id),
                title = installed.entry.name,
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = listOfNotNull(
                    context.stringResource(MR.strings.src_kind_aidoku),
                    installed.entry.version.toString(),
                    installed.entry.lang.uppercase().ifBlank { null },
                ).joinToString(" · "),
                repo = ManagedRef.AidokuRepo(installed.listUrl),
                sourceIds = setOf(installed.source.id),
                icon = installed.icon,
                siteUrl = installed.source.baseUrl.ifBlank { null },
            )
        } + aidokuBroken.values.filter { it.id !in aidokuInstalled }.map { broken ->
            ManagedItem(
                ref = ManagedRef.AidokuExtension(broken.id),
                title = broken.id,
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = context.stringResource(MR.strings.src_kind_aidoku),
                problem = broken.reason,
            )
        }
        return repoRows + apkRows + jsRows + aidokuRows
    }

    private fun mediaRows(
        repos: List<MediaSourceRepo>,
        installed: Map<Long, InstalledMediaSource>?,
        broken: Map<Long, MediaSourceManager.Broken>,
        available: List<MediaRepoEntry>,
        addons: List<InstalledAddon>?,
        addonTypes: Map<String, List<String>>,
        marketplaces: Map<String, List<SeanimeListing>>,
    ): List<ManagedItem>? {
        if (installed == null || addons == null) return null
        val own = installed.values.filter { it.entry.format != MediaRepoFormat.ANIYOMI }
        val entries = own.map { it.entry } + available
        val repoRows = repos.map { repo ->
            val types = entries.filter { it.repoUrl == repo.url }.flatMap { it.type }
            ManagedItem(
                ref = ManagedRef.MediaRepo(repo.url),
                title = repo.name.ifBlank { MediaSourceGroups.repoLabel(repo.url) },
                section = ManageSection.REPOSITORIES,
                // A repository not read yet could serve either mode
                tabs = if (repo.kind == MediaRepoFormat.ANIYOMI.kind) {
                    setOf(ManageTab.ANIME)
                } else if (entries.none { it.repoUrl == repo.url }) {
                    setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
                } else {
                    ManageTabs.forMediaTypes(types)
                },
                subtitle = label(MR.strings.manage_kind_media_repo, repo.url),
            )
        }
        val names = repos.associate { it.url to it.name.ifBlank { MediaSourceGroups.repoLabel(it.url) } }
        val sourceRows = own.map { source ->
            ManagedItem(
                ref = ManagedRef.MediaSource(source.id),
                title = source.entry.name,
                section = ManageSection.INSTALLED,
                tabs = ManageTabs.forMediaTypes(source.entry.type),
                subtitle = listOfNotNull(
                    context.stringResource(MR.strings.manage_kind_media),
                    source.entry.version,
                    source.entry.lang.uppercase().ifBlank { null },
                    names[source.entry.repoUrl],
                ).joinToString(" · "),
                repo = when (source.entry.format) {
                    MediaRepoFormat.SEANIME -> marketplaces.repoOf(source.entry.repoUrl)
                    MediaRepoFormat.SORA -> null
                    else -> ManagedRef.MediaRepo(source.entry.repoUrl)
                },
                sourceIds = setOf(source.id),
                icon = source.icon ?: source.entry.iconUrl,
                unverified = !source.entry.verified,
            )
        } + broken.values.filter { it.sourceId !in installed }.map { source ->
            ManagedItem(
                ref = ManagedRef.MediaSource(source.sourceId),
                title = source.name,
                section = ManageSection.INSTALLED,
                tabs = setOf(ManageTab.ANIME, ManageTab.MOVIES_TV),
                subtitle = context.stringResource(MR.strings.manage_kind_media),
                sourceIds = setOf(source.sourceId),
                problem = source.reason,
            )
        }
        val addonRows = addons.map { addon ->
            ManagedItem(
                ref = ManagedRef.StremioAddon(addon.key),
                title = addon.name,
                section = ManageSection.INSTALLED,
                tabs = ManageTabs.forAddon(
                    servesAnime = AnimeStremio.support(addon.manifest) != AnimeStremio.Support.NONE,
                    cloudStream = CloudStreamAddonTypes.modes(addonTypes, addon.key),
                ),
                subtitle = listOfNotNull(
                    context.stringResource(MR.strings.manage_kind_addon),
                    "v${addon.manifest.version}",
                    context.stringResource(MR.strings.manage_off).takeUnless { addon.enabled },
                ).joinToString(" · "),
                icon = addon.manifest.logo,
            )
        }
        return repoRows + sourceRows + addonRows
    }

    private fun aniyomiRows(
        repos: List<MediaSourceRepo>,
        installed: Map<String, AniyomiExtension.Installed>,
        untrusted: Map<String, AniyomiExtension.Untrusted>,
        available: Map<String, List<AniyomiExtension.Available>>,
    ): List<ManagedItem> {
        val animeRepos = repos.filter { it.kind == MediaRepoFormat.ANIYOMI.kind }
            .map { ManagedRef.MediaRepo(it.url) to it.signingKey }
        val listings = available.values.flatten()
        fun row(extension: AniyomiExtension, signatures: List<String>, sourceIds: Set<Long>, problem: String?) =
            run {
                val listing = listings.firstOrNull { it.pkgName == extension.pkgName }
                val listedBy = listings.filter { it.pkgName == extension.pkgName }
                    .mapNotNullTo(HashSet<ManagedRef>()) { l ->
                        animeRepos.firstOrNull { it.second == l.signingKey }?.first
                    }
                val (repo, others) = RepoMembership.bySigningKey(signatures, animeRepos, listedBy)
                ManagedItem(
                    ref = ManagedRef.AniyomiExtension(
                        extension.pkgName,
                        (extension as? AniyomiExtension.Installed)?.sources
                            ?.firstOrNull { it is ConfigurableAnimeSource }?.id,
                    ),
                    title = extension.name.substringAfter("Aniyomi: "),
                    section = ManageSection.INSTALLED,
                    tabs = setOf(ManageTab.ANIME),
                    subtitle = listOfNotNull(
                        context.stringResource(MR.strings.manage_kind_aniyomi),
                        extension.versionName,
                        (extension as? AniyomiExtension.Installed)?.lang?.uppercase()?.ifBlank { null },
                        listing?.storeName,
                    ).joinToString(" · "),
                    repo = repo,
                    otherRepos = others,
                    sourceIds = sourceIds,
                    icon = listing?.iconUrl,
                    problem = problem,
                    untrusted = extension is AniyomiExtension.Untrusted,
                )
            }
        return installed.values.map { row(it, it.signatures, it.sources.mapTo(HashSet()) { s -> s.id }, null) } +
            untrusted.values.filter { it.pkgName !in installed }.map {
                row(it, listOf(it.signatureHash), emptySet(), context.stringResource(MR.strings.ext_untrusted))
            }
    }

    private fun cloudStreamRows(repos: List<CloudStreamRepo>): List<ManagedItem> = repos.map { repo ->
        ManagedItem(
            ref = ManagedRef.CloudStreamRepo(repo.url),
            title = repo.name.ifBlank { repo.url },
            section = ManageSection.REPOSITORIES,
            tabs = ManageTabs.forCloudStreamRepo(repo.extensions.map { it.tvTypes }),
            subtitle = listOf(
                context.stringResource(MR.strings.cs_badge),
                context.pluralStringResource(MR.plurals.cs_extensions, repo.extensions.size, repo.extensions.size),
                repo.url,
            ).joinToString(" · "),
        )
    }

    private fun pluginRows(repos: List<PluginRepoView>): List<ManagedItem> = repos.map { repo ->
        ManagedItem(
            ref = ManagedRef.PluginRepo(repo.url),
            title = repo.manifest.name.ifBlank { repo.host },
            section = ManageSection.REPOSITORIES,
            tabs = setOf(ManageTab.MOVIES_TV),
            subtitle = listOf(
                context.stringResource(MR.strings.manage_kind_plugin_repo),
                context.pluralStringResource(MR.plurals.hub_providers, repo.providers.size, repo.providers.size),
                repo.url,
            ).joinToString(" · "),
        )
    }

    private fun serverRows(
        media: List<ServerRecord>,
        folders: List<ShareRecord>,
        suwayomi: List<SuwayomiServerRecord>,
        suwayomiSources: List<SuwayomiSource>,
        yorin: List<YorinServerRecord>,
    ): List<ManagedItem> {
        val video = setOf(ManageTab.ANIME, ManageTab.MOVIES_TV)
        return media.map {
            ManagedItem(
                ref = ManagedRef.MediaServer(it.sourceId),
                title = it.name,
                section = ManageSection.SERVERS,
                tabs = video,
                subtitle = listOf(it.serverKind.displayName, it.host, it.userName).filter(String::isNotEmpty)
                    .joinToString(" · "),
                sourceIds = setOf(it.sourceId),
            )
        } + folders.map {
            ManagedItem(
                ref = ManagedRef.Share(it.sourceId),
                title = it.name,
                section = ManageSection.SERVERS,
                tabs = video,
                subtitle = it.subtitle,
                sourceIds = setOf(it.sourceId),
            )
        } + suwayomi.map { record ->
            ManagedItem(
                ref = ManagedRef.SuwayomiServer(record.serverId),
                title = record.name,
                section = ManageSection.SERVERS,
                tabs = setOf(ManageTab.MANGA),
                subtitle = record.subtitle,
                sourceIds = suwayomiSources.filter { it.serverId == record.serverId }.mapTo(HashSet()) { it.id },
            )
        } + yorin.map { record ->
            val suwayomiId = YorinServerRules.Urls(record.baseUrl, "").suwayomiServerId
            ManagedItem(
                ref = ManagedRef.YorinServer(record.serverId),
                title = record.name,
                section = ManageSection.SERVERS,
                tabs = buildSet {
                    if (record.engines.isEmpty() || record.engines.any { it != YorinServerRules.CLOUDSTREAM }) {
                        add(ManageTab.MANGA)
                    }
                    if (record.engines.isEmpty() || YorinServerRules.CLOUDSTREAM in record.engines) {
                        add(ManageTab.ANIME)
                        add(ManageTab.MOVIES_TV)
                    }
                },
                subtitle = record.subtitle,
                sourceIds = record.mihonSources.mapNotNullTo(HashSet()) { it.id.toLongOrNull() } +
                    suwayomiSources.filter { it.serverId == suwayomiId }.map { it.id },
            )
        }
    }

    /** The marketplace that lists the manifest at [address], as the repository its extension came from. */
    private fun Map<String, List<SeanimeListing>>.repoOf(address: String): ManagedRef? =
        entries.firstOrNull { (_, rows) -> rows.any { it.manifestUrl == address } }?.let { ManagedRef.JsRepo(it.key) }

    private fun hayaseRows(
        installed: List<HayaseSource>,
        marketplaces: Map<String, List<SeanimeListing>>,
    ): List<ManagedItem> = installed.map { source ->
        ManagedItem(
            ref = ManagedRef.HayaseSource(source.sourceId),
            title = source.name,
            section = ManageSection.INSTALLED,
            tabs = setOf(ManageTab.ANIME),
            subtitle = listOf(
                if (source.sourceId.startsWith("seanime.")) {
                    context.stringResource(MR.strings.src_shim_seanime)
                } else {
                    context.stringResource(MR.strings.src_kind_hayase)
                },
                source.extension.version,
            ).joinToString(" · "),
            repo = marketplaces.repoOf(source.manifestUrl),
            icon = source.extension.icon,
            unverified = true,
        )
    }

    private fun novelRows(scan: NovelScan?, books: List<OpdsServerRecord>): List<ManagedItem> {
        val novel = setOf(SourceKind.NOVELS)
        val repoRows = scan?.repos.orEmpty().map { repo ->
            ManagedItem(
                ref = ManagedRef.NovelRepo(repo.url),
                title = repo.name.ifBlank { MediaSourceGroups.repoLabel(repo.url) },
                section = ManageSection.REPOSITORIES,
                tabs = emptySet(),
                subtitle = label(MR.strings.manage_kind_novel_repo, repo.url),
                extraKinds = novel,
            )
        }
        val pluginRows = scan?.plugins.orEmpty().map { plugin ->
            ManagedItem(
                ref = ManagedRef.NovelPlugin(plugin.pluginId),
                title = plugin.name,
                section = ManageSection.INSTALLED,
                tabs = emptySet(),
                subtitle = listOfNotNull(
                    context.stringResource(
                        when {
                            plugin.pluginId.startsWith("shosetsu.") -> MR.strings.manage_kind_shosetsu
                            plugin.pluginId.startsWith("ireader.") -> MR.strings.manage_kind_ireader
                            else -> MR.strings.manage_kind_novel
                        },
                    ),
                    plugin.version,
                    plugin.lang.uppercase().ifBlank { null },
                ).joinToString(" · "),
                repo = when {
                    plugin.ownSourceId == null -> ManagedRef.NovelRepo(plugin.repository)
                    plugin.pluginId.startsWith("shosetsu.") -> ManagedRef.ShosetsuRepo(plugin.repository)
                    plugin.pluginId.startsWith("ireader.") -> ManagedRef.IReaderRepo(plugin.repository)
                    else -> null
                },
                sourceIds = setOf(plugin.sourceId),
                icon = plugin.iconUrl,
                extraKinds = novel,
            )
        }
        val serverRows = books.map { server ->
            ManagedItem(
                ref = ManagedRef.OpdsServer(server.sourceId),
                title = server.name,
                section = ManageSection.SERVERS,
                tabs = emptySet(),
                subtitle = listOf(context.stringResource(MR.strings.manage_kind_opds), server.subtitle)
                    .joinToString(" · "),
                sourceIds = setOf(server.sourceId),
                extraKinds = setOf(SourceKind.BOOKS),
            )
        }
        return repoRows + pluginRows + serverRows
    }

    private fun hostRows(
        files: Map<String, KotatsuManager.Installed>,
        broken: Map<String, KotatsuManager.Broken>,
        shosetsu: List<String>,
        ireader: List<String>,
    ): List<ManagedItem> {
        val manga = setOf(ManageTab.MANGA)
        val novel = setOf(SourceKind.NOVELS)
        val repos = shosetsu.map { url ->
            ManagedItem(
                ref = ManagedRef.ShosetsuRepo(url),
                title = MediaSourceGroups.repoLabel(url),
                section = ManageSection.REPOSITORIES,
                tabs = emptySet(),
                subtitle = label(MR.strings.manage_kind_shosetsu_repo, url),
                extraKinds = novel,
            )
        } + ireader.map { url ->
            ManagedItem(
                ref = ManagedRef.IReaderRepo(url),
                title = MediaSourceGroups.repoLabel(url),
                section = ManageSection.REPOSITORIES,
                tabs = emptySet(),
                subtitle = label(MR.strings.manage_kind_ireader_repo, url),
                extraKinds = novel,
            )
        }
        val parsers = files.values.map { installed ->
            ManagedItem(
                ref = ManagedRef.KotatsuFile(installed.stored.file),
                title = installed.sources.joinToString(", ") { it.name },
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = label(MR.strings.manage_kind_kotatsu, installed.stored.url),
                sourceIds = installed.sources.mapTo(HashSet()) { it.id },
                problem = installed.notLoaded.firstOrNull()?.let { "${it.name}: ${it.reason}" },
                siteUrl = installed.sources.firstNotNullOfOrNull { it.baseUrl.ifBlank { null } },
            )
        } + broken.values.filter { it.stored.file !in files }.map { problem ->
            ManagedItem(
                ref = ManagedRef.KotatsuFile(problem.stored.file),
                title = problem.stored.url,
                section = ManageSection.INSTALLED,
                tabs = manga,
                subtitle = context.stringResource(MR.strings.manage_kind_kotatsu_short),
                problem = problem.reason,
            )
        }
        return repos + parsers
    }

    private fun label(kind: dev.icerock.moko.resources.StringResource, url: String) =
        "${context.stringResource(kind)} · $url"
}
