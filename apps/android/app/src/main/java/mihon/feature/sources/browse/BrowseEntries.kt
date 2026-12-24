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
import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManageTabs
import mihon.feature.managesources.ManagedItem
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.stremio.AnimeStremio
import mihon.feature.media.ui.MediaMode
import mihon.feature.novels.ui.NovelSourcesViewModel
import mihon.feature.sources.SourceChoices
import mihon.feature.sources.uninstallableFor
import tachiyomi.domain.source.model.Pin
import tachiyomi.domain.source.model.Source
import tachiyomi.presentation.core.util.collectAsState
import eu.kanade.tachiyomi.ui.browse.source.SourcesViewModel as MangaSourcesViewModel

/** What a row opens. */
sealed interface BrowseTarget {
    data class Manga(val source: Source) : BrowseTarget
    data class Media(val sourceId: Long) : BrowseTarget
    data class Addon(val key: String) : BrowseTarget
    data class Novel(val sourceId: Long) : BrowseTarget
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
) : Listed

/** The installed row to uninstall for this entry, if any: its source id is one the row provides. */
fun BrowseEntry.uninstallableIn(items: List<ManagedItem>): ManagedItem? {
    val id = when (val t = target) {
        is BrowseTarget.Manga -> t.source.id
        is BrowseTarget.Media -> t.sourceId
        is BrowseTarget.Novel -> t.sourceId
        is BrowseTarget.Addon -> return null
    }
    return uninstallableFor(items, id)
}

/** The id Pin and Hide use for this entry in the shared stores. */
val BrowseEntry.choiceId: Long?
    get() = when (val t = target) {
        is BrowseTarget.Manga -> t.source.id
        is BrowseTarget.Media -> t.sourceId
        is BrowseTarget.Novel -> t.sourceId
        is BrowseTarget.Addon -> SourceChoices.addonId(t.key)
    }

/** The installed sources of one mode; [addons] are the Stremio add-ons that serve it. */
data class BrowseEntries(
    val loaded: Boolean,
    val sources: List<BrowseEntry>,
    val addons: List<BrowseEntry>,
)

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
                        lang = it.lang,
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
        val choices = graph.sourcePreferences
        val hidden by choices.disabledSources.collectAsState()
        val pinned by choices.pinnedSources.collectAsState()
        val tab = if (mode == MediaMode.ANIME) ManageTab.ANIME else ManageTab.MOVIES_TV
        remember(installed, addons, addonTypes, mode, hidden, pinned) {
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
                },
            )
        }
    }
}
