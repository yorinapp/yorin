package mihon.feature.sources.browse

import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.browse.SourceUiModel
import mihon.app.di.appGraph
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManageTabs
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.hayase.HayaseKind
import mihon.feature.media.hayase.HayaseSource
import mihon.feature.media.stremio.AnimeStremio
import mihon.feature.media.ui.MediaMode
import mihon.feature.novels.runtime.NovelLanguages
import mihon.feature.novels.ui.NovelSourcesViewModel
import mihon.feature.sources.LanguageGroups
import mihon.feature.sources.SourceChoices
import mihon.feature.sources.SourcesPageBuilder
import mihon.feature.sources.SourcesViewModel
import mihon.feature.sources.uninstallableFor
import tachiyomi.domain.source.model.Pin
import tachiyomi.domain.source.model.Source
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.source.local.isLocal
import eu.kanade.tachiyomi.ui.browse.source.SourcesViewModel as MangaSourcesViewModel

/** What a row opens. */
sealed interface BrowseTarget {
    data class Manga(val source: Source) : BrowseTarget
    data class Media(val sourceId: Long) : BrowseTarget
    data class Addon(val key: String) : BrowseTarget
    data class Novel(val sourceId: Long) : BrowseTarget

    /** An installed torrent or web-seed extension: it has settings, no pages to browse. */
    data class Torrent(val sourceId: String) : BrowseTarget
}

data class BrowseEntry(
    override val key: String,
    override val name: String,
    override val lang: String,
    val target: BrowseTarget,
    val icon: Any? = null,
    /** An add-on's kind (`STREMIO`) or the like, drawn as a tag. */
    val tag: String? = null,
    /** Served by the CloudStream add-on: drawn with its own badge in place of [tag]. */
    val cloudStream: Boolean = false,
    val subtitle: String? = null,
    override val pinned: Boolean = false,
    override val lastUsed: Boolean = false,
    val pinButton: Boolean = false,
    val latest: Boolean = false,
    /** A grouped row's visible languages in menu order, this one among them. */
    val variants: List<BrowseEntry> = emptyList(),
    /** The group's id, or the entry's [key] when it isn't grouped. */
    val groupId: String = key,
    /** Every source id of the group, hidden languages included. */
    val groupIds: List<Long> = emptyList(),
    val hiddenLanguages: Int = 0,
) : Listed

/** The installed row to uninstall for this entry, if any: its source id is one the row provides. */
fun BrowseEntry.uninstallableIn(items: List<ManagedItem>): ManagedItem? {
    val id = when (val t = target) {
        is BrowseTarget.Manga -> t.source.id
        is BrowseTarget.Media -> t.sourceId
        is BrowseTarget.Novel -> t.sourceId
        is BrowseTarget.Addon -> return null
        is BrowseTarget.Torrent -> return items.firstOrNull { it.ref == ManagedRef.HayaseSource(t.sourceId) }
    }
    return uninstallableFor(items, id)
}

/** The ids Pin and Hide act on: every language of the group. */
val BrowseEntry.choiceIds: List<Long>
    get() = groupIds.ifEmpty { listOfNotNull(choiceId) }

/** The id Pin and Hide use for this entry in the shared stores. */
val BrowseEntry.choiceId: Long?
    get() = when (val t = target) {
        is BrowseTarget.Manga -> t.source.id
        is BrowseTarget.Media -> t.sourceId
        is BrowseTarget.Novel -> t.sourceId
        is BrowseTarget.Addon -> SourceChoices.addonId(t.key)
        is BrowseTarget.Torrent -> null
    }

/** The installed sources of one mode; [addons] are the Stremio add-ons that serve it. */
data class BrowseEntries(
    val loaded: Boolean,
    val sources: List<BrowseEntry>,
    val addons: List<BrowseEntry>,
)

/** The language an entry is filtered and chosen by; a server's or the local source shows in any. */
private const val SERVER = "suwayomi:"

private val BrowseEntry.language: String
    get() = when (val t = target) {
        is BrowseTarget.Manga ->
            if (lang.startsWith(SERVER) || t.source.isLocal()) LanguageGroups.ALL else t.source.lang
        else -> lang
    }

/** One row per source: a group's languages fold into the one it opens in; a group with none shown is left out. */
fun groupEntries(
    entries: List<BrowseEntry>,
    items: List<ManagedItem>,
    languages: List<String>,
    showEvery: Boolean,
    lastUsed: Map<String, String>,
): List<BrowseEntry> {
    val owners = HashMap<Long, ManagedItem>()
    items.filterNot { it.ref.isRepository }.forEach { item -> item.sourceIds.forEach { owners.putIfAbsent(it, item) } }
    fun owner(entry: BrowseEntry) = entry.choiceId?.let(owners::get)
    val groups = LanguageGroups.group(
        entries,
        name = { it.name },
        lang = { it.language },
        repository = { entry -> owner(entry)?.repo?.let { SourcesPageBuilder.repoUrl(it) ?: it.key } },
        pkg = { entry ->
            val own = entry.lang.startsWith(SERVER) || (entry.target as? BrowseTarget.Manga)?.source?.isLocal() == true
            val ref = owner(entry)?.ref
            when {
                own -> entry.key
                ref is ManagedRef.MangaExtension -> ref.pkgName
                ref is ManagedRef.AniyomiExtension -> ref.pkgName
                else -> null
            }
        },
    )
    val perOwner = groups.groupingBy { owner(it.members.first())?.ref?.key }.eachCount()
    return groups.mapNotNull { group ->
        val chosen = LanguageGroups.choose(group.members, { it.language }, languages, showEvery, lastUsed[group.id])
        val opens = chosen.opens ?: return@mapNotNull null
        // The list leaves hidden languages out, so an extension's own ids stand for the whole group
        val extension = owner(opens)?.takeIf {
            group.id.startsWith("pkg:") && perOwner[it.ref.key] == 1
        }
        val ids = (group.members.mapNotNull { it.choiceId } + extension?.sourceIds.orEmpty()).distinct()
        opens.copy(
            name = group.name,
            pinned = group.members.any { it.pinned },
            lastUsed = group.members.any { it.lastUsed },
            pinButton = group.members.any { it.pinButton },
            variants = chosen.visible,
            groupId = group.id,
            groupIds = ids,
            hiddenLanguages = ids.size - chosen.visible.size,
        )
    }
}

/** [rememberBrowseEntries] with one row per source. */
@Composable
fun rememberGroupedEntries(mode: MediaMode): BrowseEntries {
    val entries = rememberBrowseEntries(mode)
    val managed by metroViewModel<ManageSourcesViewModel>().state.collectAsStateWithLifecycle()
    val choices = LocalContext.current.appGraph.sourcePreferences
    val languages by metroViewModel<SourcesViewModel>().languages.collectAsStateWithLifecycle()
    val showEvery by choices.showEveryLanguage.collectAsState()
    val lastUsed by remember { choices.languageChoices() }.collectAsStateWithLifecycle(emptyMap())
    return remember(entries, managed.items, languages, showEvery, lastUsed) {
        entries.copy(sources = groupEntries(entries.sources, managed.items, languages, showEvery, lastUsed))
    }
}

/** Manga sources as Mihon lists them: Last used and Pinned repeat a source, so one row per source id is kept. */
fun mangaEntries(items: List<SourceUiModel>): List<BrowseEntry> {
    val byId = LinkedHashMap<Long, BrowseEntry>()
    var lang = ""
    var inLanguageGroup = false
    for (model in items) {
        when (model) {
            is SourceUiModel.Header -> {
                lang = model.server?.let { "suwayomi:$it" } ?: model.language
                inLanguageGroup = model.language != MangaSourcesViewModel.LAST_USED_KEY &&
                    model.language != MangaSourcesViewModel.PINNED_KEY
            }
            is SourceUiModel.Item -> {
                val source = model.source
                val previous = byId[source.id]
                val own = if (inLanguageGroup) lang else previous?.lang ?: source.lang
                byId[source.id] = BrowseEntry(
                    key = "manga-${source.id}",
                    name = source.name,
                    lang = if (inLanguageGroup || previous == null) own else previous.lang,
                    target = BrowseTarget.Manga(source),
                    pinned = Pin.Actual in source.pin || previous?.pinned == true,
                    lastUsed = source.isUsedLast || previous?.lastUsed == true,
                    pinButton = Pin.Pinned in source.pin,
                    latest = source.supportsLatest,
                )
            }
        }
    }
    return byId.values.toList()
}

@Composable
fun rememberBrowseEntries(mode: MediaMode): BrowseEntries = when (mode) {
    MediaMode.MANGA -> {
        val state by metroViewModel<MangaSourcesViewModel>().state.collectAsStateWithLifecycle()
        remember(state) { BrowseEntries(!state.isLoading, mangaEntries(state.items), emptyList()) }
    }
    MediaMode.NOVELS -> {
        val viewModel = metroViewModel<NovelSourcesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val choices = LocalContext.current.appGraph.sourcePreferences
        val hidden by choices.disabledSources.collectAsState()
        val pinned by choices.pinnedSources.collectAsState()
        LifecycleResumeEffect(Unit) {
            viewModel.reload()
            onPauseOrDispose {}
        }
        remember(state, hidden, pinned) {
            val shown = state.installed.filter { it.sourceId.toString() !in hidden }
            BrowseEntries(
                loaded = state.loaded,
                sources = shown.map {
                    BrowseEntry(
                        key = "novel-${it.sourceId}",
                        name = it.name,
                        // LNReader names languages in words; rows and the language button need the code
                        lang = NovelLanguages.code(it.lang),
                        target = BrowseTarget.Novel(it.sourceId),
                        icon = it.iconUrl,
                        subtitle = it.version.ifBlank { null },
                        pinned = it.sourceId.toString() in pinned,
                    )
                },
                addons = emptyList(),
            )
        }
    }
    else -> {
        val graph = LocalContext.current.appGraph
        val installed by graph.mediaSourceManager.installed.collectAsStateWithLifecycle()
        val addons by graph.stremioAddonManager.addons.collectAsStateWithLifecycle()
        val addonTypes by graph.cloudStreamAddonTypes.types.collectAsStateWithLifecycle()
        val hayase by graph.hayaseSourceManager.installed.collectAsStateWithLifecycle()
        val choices = graph.sourcePreferences
        val hidden by choices.disabledSources.collectAsState()
        val pinned by choices.pinnedSources.collectAsState()
        val tab = if (mode == MediaMode.ANIME) ManageTab.ANIME else ManageTab.MOVIES_TV
        remember(installed, addons, addonTypes, hayase, mode, hidden, pinned) {
            val sources = installed?.values.orEmpty()
                .filter { tab in ManageTabs.forMediaTypes(it.entry.type) && it.id.toString() !in hidden }
                .map {
                    BrowseEntry(
                        key = "media-${it.id}",
                        name = it.entry.name,
                        lang = it.entry.lang,
                        target = BrowseTarget.Media(it.id),
                        icon = it.icon ?: it.entry.iconUrl,
                        subtitle = it.entry.version.ifBlank { null },
                        pinned = it.id.toString() in pinned,
                    )
                }
            // A CloudStream extension lists by its types (CloudStreamModes): anime-only ones only in Anime
            val serving = addons.orEmpty().filter {
                SourceChoices.addonId(it.key).toString() !in hidden && tab in ManageTabs.forAddon(
                    servesAnime = AnimeStremio.support(it.manifest) != AnimeStremio.Support.NONE,
                    cloudStream = CloudStreamAddonTypes.modes(addonTypes, it.key),
                )
            }
            BrowseEntries(
                loaded = installed != null && addons != null,
                sources = sources,
                addons = serving.map {
                    BrowseEntry(
                        key = "addon-${it.key}",
                        name = it.name,
                        lang = "",
                        target = BrowseTarget.Addon(it.key),
                        icon = it.manifest.logo,
                        tag = "STREMIO",
                        cloudStream = it.managed,
                        subtitle = if (it.enabled) null else "off",
                        pinned = SourceChoices.addonId(it.key).toString() in pinned,
                    )
                } + torrentEntries(if (tab == ManageTab.ANIME) hayase.orEmpty() else emptyList()),
            )
        }
    }
}

private fun torrentEntries(installed: List<HayaseSource>): List<BrowseEntry> =
    installed.filter { it.kind != HayaseKind.SUBTITLE }.map {
        BrowseEntry(
            key = "torrent-${it.sourceId}",
            name = it.name,
            lang = "",
            target = BrowseTarget.Torrent(it.sourceId),
            icon = it.extension.icon,
            tag = if (it.sourceId.startsWith("seanime.")) "SEANIME" else "HAYASE",
            subtitle = it.extension.version,
        )
    }
