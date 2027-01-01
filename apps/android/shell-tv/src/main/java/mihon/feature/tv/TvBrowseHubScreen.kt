package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.grid.GridCells
import androidx.compose.foundation.lazy.grid.LazyVerticalGrid
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.formattedMessage
import eu.kanade.tachiyomi.source.ConfigurableSource
import eu.kanade.tachiyomi.ui.browse.extension.details.SourcePreferencesScreen
import eu.kanade.tachiyomi.util.system.LocaleHelper
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.browse.modern.ModernMangaViewModel
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.media.aniyomi.AniyomiSourceHost
import mihon.feature.media.aniyomi.AniyomiSourcePreferencesScreen
import mihon.feature.media.discover.Loadable
import mihon.feature.media.hayase.HayaseSourceScreen
import mihon.feature.media.stremio.StremioSelection
import mihon.feature.media.stremio.ui.StremioAddonScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.browse.MediaSourceScreen
import mihon.feature.media.ui.extensions.MediaSourceSettingsScreen
import mihon.feature.media.ui.label
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.feature.novels.ui.NovelPluginSettingsScreen
import mihon.feature.novels.ui.NovelSourceScreen
import mihon.feature.novels.ui.NovelSourcesViewModel
import mihon.feature.sources.SourceChoices
import mihon.feature.sources.SourcesScreen
import mihon.feature.sources.UninstallDialog
import mihon.feature.sources.browse.BrowseEntry
import mihon.feature.sources.browse.BrowseTarget
import mihon.feature.sources.browse.choiceIds
import mihon.feature.sources.browse.rememberBrowseEntries
import mihon.feature.sources.browse.uninstallableIn
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.roundedfilled.VisibilityOff
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen
import mihon.icons.materialsymbols.rounded.Keep as PushPin

@Composable
fun TvBrowsePage(mode: MediaMode) {
    val navigator = LocalNavigator.currentOrThrow
    val preferences = LocalContext.current.appGraph.sourcePreferences
    val entries = rememberBrowseEntries(mode)
    val sources = remember(entries) {
        (entries.sources + entries.addons).sortedWith(
            compareByDescending<BrowseEntry> { it.pinned }.thenByDescending { it.lastUsed },
        )
    }
    var focusedKey by rememberSaveable(mode) { mutableStateOf<String?>(null) }
    var menuKey by remember(mode) { mutableStateOf<String?>(null) }
    var removing by remember { mutableStateOf<ManagedItem?>(null) }
    val focused = sources.firstOrNull { it.key == focusedKey } ?: sources.firstOrNull()
    val preview = key(mode, focused?.key) { focused?.let { rememberPopularPreview(it.target) } }
    TvBrowseHubContent(
        mode = mode,
        sources = sources,
        loaded = entries.loaded,
        focused = focused,
        preview = preview,
        onFocus = { focusedKey = it.key },
        onOpen = { entry ->
            val screen = when (val target = entry.target) {
                is BrowseTarget.Manga -> TvMangaBrowseScreen(initialSourceId = target.source.id)
                is BrowseTarget.Media -> TvUtilityHostScreen(MediaSourceScreen(target.sourceId))
                is BrowseTarget.Novel -> TvUtilityHostScreen(NovelSourceScreen(target.sourceId))
                is BrowseTarget.Addon -> TvUtilityHostScreen(StremioAddonScreen(target.key))
                is BrowseTarget.Torrent -> TvUtilityHostScreen(HayaseSourceScreen(target.sourceId))
            }
            navigator.push(screen)
        },
        onOptions = { menuKey = it.key },
        onGetMore = { navigator.push(TvUtilityHostScreen(SourcesScreen())) },
    )

    val manage = metroViewModel<ManageSourcesViewModel>()
    val managed by manage.state.collectAsStateWithLifecycle()
    if (mode == MediaMode.NOVELS) {
        val novels = metroViewModel<NovelSourcesViewModel>()
        LaunchedEffect(managed.items) { if (managed.loaded) novels.reload() }
    }
    sources.firstOrNull { it.key == menuKey }?.let { entry ->
        val ids = entry.choiceIds
        val settings = sourceSettings(entry.target)
        val removable = entry.uninstallableIn(managed.items)
        TvSourceOptionsPanel(
            sourceName = entry.name,
            mode = mode,
            pinned = entry.pinned,
            onTogglePin = if (ids.isEmpty()) {
                null
            } else {
                {
                    val pins = preferences.pinnedSources
                    pins.set(SourceChoices.pinned(pins.get(), ids, !entry.pinned))
                }
            },
            onHide = if (ids.isEmpty()) {
                null
            } else {
                {
                    val hidden = preferences.disabledSources
                    hidden.set(SourceChoices.hidden(hidden.get(), ids, hide = true))
                }
            },
            onSettings = settings?.let { { navigator.push(TvUtilityHostScreen(it)) } },
            onRemove = removable?.let { { removing = it } },
            onDismissRequest = { menuKey = null },
        )
    }
    removing?.let { item -> UninstallDialog(item, manage) { removing = null } }
}

@Composable
private fun sourceSettings(target: BrowseTarget): Screen? {
    val graph = LocalContext.current.appGraph
    return when (target) {
        is BrowseTarget.Manga -> {
            val id = target.source.id
            val configurable by produceState(false, id) { value = graph.sourceManager.get(id) is ConfigurableSource }
            if (configurable) SourcePreferencesScreen(id) else null
        }
        is BrowseTarget.Media -> {
            val installed by graph.mediaSourceManager.installed.collectAsStateWithLifecycle()
            val source = installed?.get(target.sourceId)
            when {
                source == null -> null
                !source.entry.hasSettings && source.host.description.settings.isEmpty() -> null
                source.host is AniyomiSourceHost -> AniyomiSourcePreferencesScreen(target.sourceId)
                else -> MediaSourceSettingsScreen(target.sourceId)
            }
        }
        is BrowseTarget.Novel -> {
            val state by metroViewModel<NovelSourcesViewModel>().state.collectAsStateWithLifecycle()
            if (target.sourceId in state.withSettings) NovelPluginSettingsScreen(target.sourceId) else null
        }
        is BrowseTarget.Addon -> StremioAddonScreen(target.key)
        is BrowseTarget.Torrent -> HayaseSourceScreen(target.sourceId)
    }
}

@Composable
private fun rememberPopularPreview(target: BrowseTarget): Loadable<List<TvItem>> {
    val context = LocalContext.current
    val graph = context.appGraph
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val items = rememberTvItems()
    val shelves = if (target is BrowseTarget.Manga) metroViewModel<ModernMangaViewModel>().shelves else null
    val inLibrary = stringResource(MR.strings.in_library)
    val preview by produceState<Loadable<List<TvItem>>>(Loadable.Loading) {
        // Do not dispatch a request for every tile crossed while holding a direction.
        delay(200)
        value = try {
            val posters = when (target) {
                is BrowseTarget.Manga -> {
                    val id = target.source.id
                    val store = checkNotNull(shelves)
                    store.load(id, latest = false)
                    when (val page = store.shelf(id, latest = false).first { it !is Loadable.Loading }) {
                        is Loadable.Ready -> page.value.map { manga ->
                            TvItem(
                                key = manga.id,
                                title = manga.title,
                                image = manga.cover,
                                badge = inLibrary.takeIf { manga.inLibrary },
                                onClick = { navigator.push(TvMangaDetailScreen(manga.id.toLong(), fromSource = true)) },
                            )
                        }
                        is Loadable.Failed -> throw page.error
                        Loadable.Loading -> return@produceState
                    }
                }
                is BrowseTarget.Media -> {
                    val host = graph.mediaSourceManager.source(target.sourceId)
                    val titles = if (host is AniyomiSourceHost) {
                        host.getHomePage(AniyomiSourceHost.ROW_POPULAR, 1)
                    } else {
                        val rows = host?.getHome().orEmpty().filter { it.items.isNotEmpty() }
                        val popular = rows.firstOrNull {
                            it.id.equals(AniyomiSourceHost.ROW_POPULAR, ignoreCase = true)
                        }
                        (popular ?: rows.firstOrNull())?.items.orEmpty()
                    }
                    titles.map { items.source(target.sourceId, it) }
                }
                is BrowseTarget.Novel -> {
                    val plugin = graph.novelSourceManager.plugin(target.sourceId)
                    plugin.popularNovels(1).map { book ->
                        TvItem(key = book.path, title = book.name, image = book.cover) {
                            scope.launch {
                                try {
                                    val novel = graph.novelSync.open(target.sourceId, book)
                                    navigator.push(TvUtilityHostScreen(NovelDetailScreen(novel.id)))
                                } catch (e: CancellationException) {
                                    throw e
                                } catch (e: Exception) {
                                    context.toast(with(context) { e.formattedMessage })
                                }
                            }
                        }
                    }
                }
                is BrowseTarget.Addon -> {
                    val addon = graph.stremioAddonManager.enabled().firstOrNull { it.key == target.key }
                    val catalog = addon?.let { StremioSelection.discoverCatalogs(it).firstOrNull() }
                    if (addon != null && catalog != null) {
                        graph.stremioProvider.catalog(addon, catalog).map { items.stremio(it) }
                    } else {
                        emptyList()
                    }
                }
                is BrowseTarget.Torrent -> emptyList()
            }
            Loadable.Ready(posters.distinctBy { it.key }.take(20))
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            Loadable.Failed(e)
        }
    }
    return preview
}

@Composable
internal fun TvBrowseHubContent(
    mode: MediaMode,
    sources: List<BrowseEntry>,
    loaded: Boolean,
    focused: BrowseEntry?,
    preview: Loadable<List<TvItem>>?,
    onFocus: (BrowseEntry) -> Unit,
    onOpen: (BrowseEntry) -> Unit,
    onOptions: (BrowseEntry) -> Unit,
    onGetMore: () -> Unit,
) {
    val start = LocalTvContentStart.current
    val end = YorinFocusTokens.SafeHorizontal
    val grid = remember { FocusRequester() }
    val more = remember { FocusRequester() }
    LaunchedEffect(mode, loaded, sources.isEmpty()) {
        if (!loaded) return@LaunchedEffect
        withFrameNanos {}
        if (sources.isEmpty()) more.requestFocus() else grid.requestFocus()
    }
    BoxWithConstraints(Modifier.fillMaxSize().background(TvPalette.Ground)) {
        val tileHeight = (maxHeight * 0.15f).coerceIn(72.dp, 108.dp)
        val posterWidth = 92.dp
        Column(Modifier.fillMaxSize().padding(top = YorinFocusTokens.SafeVertical)) {
            Row(
                Modifier.fillMaxWidth().padding(start = start, end = end),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(stringResource(MR.strings.tvui_browse_title), style = TvType.Title, color = TvPalette.TextPrimary)
                Text(
                    stringResource(MR.strings.tvui_browse_sources_count, mode.label(), sources.size),
                    modifier = Modifier.weight(1f),
                    style = TvType.Body,
                    color = TvPalette.TextSecondary,
                )
                TvPillButton(
                    label = stringResource(MR.strings.tvui_browse_get_more),
                    onClick = onGetMore,
                    modifier = Modifier.focusRequester(more),
                )
            }
            if (loaded && sources.isEmpty()) {
                TvEmptyState(
                    title = stringResource(MR.strings.source_empty_screen),
                    icon = MaterialSymbols.Rounded.Public,
                    modifier = Modifier.padding(start = start, end = end),
                )
                return@Column
            }
            Row(
                Modifier.padding(start = start, end = end, top = 12.dp, bottom = 8.dp),
                horizontalArrangement = Arrangement.spacedBy(12.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    stringResource(MR.strings.browse_your_sources),
                    style = TvType.RowHeader,
                    color = TvPalette.TextPrimary,
                )
                Text(
                    stringResource(MR.strings.tvui_browse_your_sources_hint),
                    style = TvType.Caption,
                    color = TvPalette.TextSecondary,
                )
            }
            val height = if (loaded && sources.size <= 3) tileHeight + 16.dp else tileHeight * 2 + 32.dp
            TvFocusPadding(8.dp) {
                LazyVerticalGrid(
                    columns = GridCells.Fixed(3),
                    modifier = Modifier.fillMaxWidth().height(height).focusRequester(grid),
                    contentPadding = PaddingValues(start = start + 6.dp, end = end + 6.dp, top = 8.dp, bottom = 8.dp),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    if (!loaded) {
                        items(6) { TvSkeletonBox(Modifier.height(tileHeight), cornerRadius = 14.dp) }
                    } else {
                        items(sources, key = { it.key }) { entry ->
                            SourceTile(
                                entry = entry,
                                mode = mode,
                                modifier = Modifier.height(tileHeight),
                                onFocus = { onFocus(entry) },
                                onClick = { onOpen(entry) },
                                onOptions = { onOptions(entry) },
                            )
                        }
                    }
                }
            }
            if (focused == null || focused.target is BrowseTarget.Torrent) return@Column
            Text(
                text = stringResource(MR.strings.browse_popular_on, focused.name),
                style = TvType.RowHeader,
                color = TvPalette.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(start = start, top = 10.dp, end = end),
            )
            key(focused.key) {
                when {
                    preview is Loadable.Failed -> Text(
                        with(LocalContext.current) { preview.error.formattedMessage },
                        color = TvPalette.TextSecondary,
                        style = TvType.Body,
                        modifier = Modifier.padding(start = start, top = 16.dp, end = end),
                    )
                    preview is Loadable.Ready && preview.value.isEmpty() -> Text(
                        stringResource(MR.strings.no_results_found),
                        color = TvPalette.TextSecondary,
                        style = TvType.Body,
                        modifier = Modifier.padding(start = start, top = 16.dp),
                    )
                    else -> LazyRow(
                        modifier = Modifier.fillMaxWidth(),
                        contentPadding = PaddingValues(start = start, end = end, top = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        if (preview is Loadable.Ready) {
                            items(preview.value, key = { it.key }) {
                                TvCard(
                                    item = it,
                                    width = posterWidth,
                                    wide = false,
                                    onFocus = {},
                                    showCaption = false,
                                )
                            }
                        } else {
                            items(8) { TvPlaceholderCard(posterWidth, wide = false) }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun SourceTile(
    entry: BrowseEntry,
    mode: MediaMode,
    modifier: Modifier,
    onFocus: () -> Unit,
    onClick: () -> Unit,
    onOptions: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val language = when {
        entry.lang.startsWith("suwayomi:") -> entry.lang.substringAfter(':')
        entry.lang.isNotBlank() -> LocaleHelper.getSourceDisplayName(entry.lang, LocalContext.current)
        else -> null
    }
    val status = when {
        entry.lastUsed -> stringResource(MR.strings.last_used_source)
        entry.cloudStream -> stringResource(MR.strings.media_source_kind_cloudstream)
        entry.tag != null -> entry.tag
        else -> entry.subtitle
    }
    val subtitle = listOfNotNull(language, status).joinToString(" · ")
    val label = if (subtitle.isBlank()) mode.label() else subtitle
    Row(
        modifier = modifier
            .tvFocusGapRing(focused, cornerRadius = 14.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(if (focused) TvPalette.FocusWhite else TvPalette.Panel)
            .onFocusChanged { if (it.isFocused) onFocus() }
            .tvMenuKey(onOptions)
            .combinedClickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                onLongClick = onOptions,
                onClick = onClick,
            )
            .padding(horizontal = 16.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        TvSourceBadge(entry.name, 52.dp, entry.icon)
        Column(Modifier.weight(1f)) {
            Text(
                entry.name,
                style = TvType.CardTitle,
                fontWeight = FontWeight.Bold,
                color = if (focused) TvPalette.FocusDarkText else TvPalette.TextPrimary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                label,
                style = TvType.Caption,
                color = if (focused) TvPalette.FocusDarkSecondary else TvPalette.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (entry.pinned) {
            Icon(
                MaterialSymbols.Rounded.PushPin,
                contentDescription = stringResource(MR.strings.pinned_sources),
                tint = if (focused) TvPalette.FocusDarkText else TvModeAccents.forMode(mode),
                modifier = Modifier.size(16.dp),
            )
        }
    }
}

@Composable
internal fun TvSourceBadge(name: String, size: Dp, icon: Any? = null) {
    val gradient = remember(name) {
        val hue = (name.hashCode() and Int.MAX_VALUE) % 360
        Brush.linearGradient(listOf(Color.hsv(hue.toFloat(), 0.64f, 0.55f), Color.hsv((hue + 48f) % 360, 0.5f, 0.88f)))
    }
    Box(
        Modifier.size(size).clip(RoundedCornerShape(10.dp)).background(gradient),
        contentAlignment = Alignment.Center,
    ) {
        if (icon != null) {
            AsyncImage(model = icon, contentDescription = null, modifier = Modifier.fillMaxSize())
        } else {
            Text(name.take(1).uppercase(), color = TvPalette.FocusWhite, style = TvType.RowHeader)
        }
    }
}

@Composable
internal fun TvSourceOptionsPanel(
    sourceName: String,
    mode: MediaMode,
    pinned: Boolean,
    onTogglePin: (() -> Unit)?,
    onHide: (() -> Unit)?,
    onSettings: (() -> Unit)?,
    onRemove: (() -> Unit)?,
    onDismissRequest: () -> Unit,
) {
    TvSidePanel(
        eyebrow = "$sourceName · ${mode.label()}",
        title = stringResource(MR.strings.tvui_source_options),
        footerHint = stringResource(MR.strings.tvui_source_options_hint),
        onDismissRequest = onDismissRequest,
    ) { first ->
        if (onTogglePin != null) {
            item {
                TvPanelRow(
                    label = stringResource(if (pinned) MR.strings.tvui_source_unpin else MR.strings.tvui_source_pin),
                    supporting = stringResource(
                        if (pinned) MR.strings.tvui_source_unpin_desc else MR.strings.tvui_source_pin_desc,
                    ),
                    leadingIcon = MaterialSymbols.Rounded.PushPin,
                    selected = false,
                    modifier = Modifier.focusRequester(first),
                    onClick = {
                        onDismissRequest()
                        onTogglePin()
                    },
                )
            }
        }
        if (onHide != null) {
            item {
                TvPanelRow(
                    label = stringResource(MR.strings.tvui_source_hide),
                    supporting = stringResource(MR.strings.tvui_source_hide_desc),
                    leadingIcon = MaterialSymbols.RoundedFilled.VisibilityOff,
                    selected = false,
                    onClick = {
                        onDismissRequest()
                        onHide()
                    },
                )
            }
        }
        if (onSettings != null) {
            item {
                TvPanelRow(
                    label = stringResource(MR.strings.tvui_source_settings),
                    supporting = stringResource(MR.strings.tvui_source_settings_desc),
                    leadingIcon = MaterialSymbols.Rounded.Settings,
                    selected = false,
                    modifier = if (onTogglePin == null) Modifier.focusRequester(first) else Modifier,
                    onClick = {
                        onDismissRequest()
                        onSettings()
                    },
                )
            }
        }
        if (onRemove != null) {
            item {
                TvPanelRow(
                    label = stringResource(MR.strings.tvui_source_remove),
                    leadingIcon = MaterialSymbols.Rounded.Delete,
                    selected = false,
                    destructive = true,
                    onClick = {
                        onDismissRequest()
                        onRemove()
                    },
                )
            }
        }
    }
}
