package mihon.feature.tv

import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Icon
import androidx.tv.material3.IconButton
import androidx.tv.material3.IconButtonDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.formattedMessage
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SearchItemResult
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SourceFilter
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.discover.Loadable
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.media.ui.search.MediaSearchRanking
import mihon.feature.media.ui.search.MediaSearchViewModel
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopes
import mihon.feature.media.ui.search.SearchSection
import mihon.feature.media.ui.search.label
import mihon.feature.media.ui.search.popularLabel
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.Mic
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.rememberTvFocusMemory
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen

@Composable
fun TvSearchPage(initialScope: SearchScope = SearchScope.ALL, initialQuery: String? = null) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val items = rememberTvItems()
    val viewModel = metroViewModel<MediaSearchViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()
    val popular by viewModel.popular.collectAsStateWithLifecycle()
    val prefs = context.appGraph.mediaPreferences
    val storedHidden by prefs.hiddenModes.collectAsState()
    val mediaEnabled by prefs.enabled.collectAsState()
    val novelsEnabled by prefs.novelsEnabled.collectAsState()
    val hidden = SearchScopes.hiddenWith(storedHidden, mediaEnabled, novelsEnabled)
    val scopes = SearchScopes.available(hidden)
    var chosen by rememberSaveable(initialScope) {
        val from = SearchScopes.mode(initialScope)
        mutableStateOf(SearchScopes.initial(from, null, hidden))
    }
    val scope = chosen.takeIf { it in scopes }
        ?: SearchScopes.initial(null, null, hidden)
    LaunchedEffect(scope) { prefs.searchScope.set(scope) }
    val shown = SearchScopes.sections(scope, hidden)
    val manga = if (SearchSection.MANGA in shown) {
        assistedMetroViewModel<GlobalSearchViewModel, GlobalSearchViewModel.Factory> {
            create(initialQuery = "", initialExtensionFilter = null)
        }
    } else {
        null
    }
    val mangaState = manga?.state?.collectAsStateWithLifecycle()?.value
    val hasPinned = remember { context.appGraph.sourcePreferences.pinnedSources.get().isNotEmpty() }
    // Pinned only, as on the phone, unless nothing is pinned: then it would search no source at all.
    LaunchedEffect(manga) {
        if (manga != null && !hasPinned && manga.state.value.sourceFilter != SourceFilter.All) {
            manga.setSourceFilter(SourceFilter.All)
        }
    }
    viewModel.includeMovies = SearchSection.MOVIES in shown
    viewModel.includeAnimeAddons = SearchSection.ANIME in shown
    viewModel.includeNovels = SearchSection.NOVELS in shown
    val coroutines = rememberCoroutineScope()
    var query by rememberSaveable { mutableStateOf(initialQuery ?: state.query) }
    val latestQuery by rememberUpdatedState(state.query.takeIf { state.searched })
    DisposableEffect(viewModel) { onDispose { latestQuery?.let(viewModel::record) } }
    val search: (String) -> Unit = {
        query = it
        viewModel.setQuery(it)
        manga?.updateSearchQuery(it)
    }
    var mangaSearched by rememberSaveable { mutableStateOf<String?>(null) }
    val submit: (String) -> Unit = {
        search(it)
        viewModel.record(it)
        viewModel.search(it)
        manga?.search()
        mangaSearched = it
    }
    val searching = query.isNotBlank()
    // Back from a title the page is composed again: searching anew would reload the rows under the focused card.
    var searchedScope by rememberSaveable { mutableStateOf<SearchScope?>(null) }
    LaunchedEffect(scope, shown) {
        if (searching) viewModel.search(query)
        if (searching && searchedScope != scope) {
            manga?.updateSearchQuery(query)
            manga?.search()
            mangaSearched = query
        }
        searchedScope = scope
    }
    if (manga != null) {
        LaunchedEffect(query) {
            if (query.isBlank() || query == mangaSearched) return@LaunchedEffect
            delay(MediaSearchRanking.SEARCH_DEBOUNCE_MS)
            manga.search()
            mangaSearched = query
        }
    }
    // Back from Browse sources, focus returns to its button rather than to the field.
    var browsed by rememberSaveable { mutableStateOf(false) }
    val browseFocus = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (!browsed) return@LaunchedEffect
        browsed = false
        withFrameNanos {}
        runCatching { browseFocus.requestFocus() }
    }
    val popularSections = SearchScopes.popular(scope, hidden)
    LaunchedEffect(popularSections) { viewModel.loadPopular(popularSections) }
    val popularTitles = popularSections.associateWith { popularLabel(it) }
    val rows = buildList {
        if (!searching) {
            popularSections.forEach { section ->
                val title = popularTitles.getValue(section)
                val key = "popular:${section.name}"
                if (section == SearchSection.ANIME) {
                    add(popular.anime.row(key, title, retry = null) { items.catalog(it) })
                } else {
                    when (val row = popular.rows[section]) {
                        null, Loadable.Loading -> add(TvRowData(key, title, emptyList(), loading = true))
                        is Loadable.Ready -> add(TvRowData(key, title, row.value.items.map { items.stremio(it) }))
                        // No add-on has such a catalog: nothing failed, there is just no row.
                        is Loadable.Failed -> if (row.error !is NoSuchElementException) {
                            val message = with(context) { row.error.formattedMessage }
                            add(TvRowData(key, title, emptyList(), error = TvRowError(message)))
                        }
                    }
                }
            }
            return@buildList
        }
        val library = state.library.filter { it.section in shown }.mapNotNull { hit ->
            hit.novel?.let { novel ->
                return@mapNotNull TvItem(
                    key = hit.key,
                    title = novel.title,
                    image = hit.novelCover,
                    accent = TvAccents.Books,
                    onClick = { navigator.push(TvUtilityHostScreen(NovelDetailScreen(novel.id))) },
                )
            }
            val media = hit.media ?: return@mapNotNull hit.manga?.let(items::manga)
            TvItem(
                key = "lib:${media.id}",
                title = media.title,
                image = media.thumbnailUrl,
                backdrop = media.backgroundUrl,
                meta = hit.section.label(),
                accent = if (hit.section == SearchSection.ANIME) TvAccents.Anime else TvAccents.Movies,
                onClick = {
                    navigator.push(TvMediaDetailScreen(media.sourceId, media.url, media.title, media.thumbnailUrl))
                },
            )
        }
        if (library.isNotEmpty()) add(TvRowData("library", SearchSection.LIBRARY.label(), library))
        if (state.stremio == null && SearchSection.MOVIES in shown) {
            val label = stringResource(MR.strings.media_mode_movies_tv)
            add(TvRowData("stremio-loading", label, emptyList(), loading = true))
        }
        if (SearchSection.MOVIES in shown || SearchSection.ANIME in shown) {
            state.stremioByType.filter { it.first in shown }.forEach { (section, results) ->
                add(TvRowData("type:${section.name}", section.label(), results.map { items.stremio(it) }))
            }
        }
        if (SearchSection.ANIME in shown) {
            // AniList's matches: they open the AniList-backed title page, which finds a source to play.
            val catalog = state.catalog
            add(
                TvRowData(
                    "catalog",
                    SearchSection.ANIME.label(),
                    catalog.orEmpty().map { items.catalog(it) },
                    loading = catalog == null,
                ),
            )
            state.results.forEach { result ->
                add(
                    TvRowData(
                        key = "source:${result.sourceId}",
                        title = result.name,
                        items = result.items.map { items.source(result.sourceId, it) },
                        loading = result.loading,
                        error = result.error?.let { TvRowError(mediaErrorMessage(context, it)) },
                    ),
                )
            }
        }
        if (SearchSection.NOVELS in shown && state.novels.isNotEmpty()) {
            val novels = state.novels.map { result ->
                TvItem(
                    key = "novel:${result.sourceId}:${result.item.path}",
                    title = result.item.name,
                    image = result.item.cover,
                    accent = TvAccents.Books,
                    onClick = {
                        coroutines.launch {
                            val id = try {
                                viewModel.openNovel(result)
                            } catch (e: CancellationException) {
                                throw e
                            } catch (e: Exception) {
                                with(context) { toast(e.formattedMessage) }
                                return@launch
                            }
                            navigator.push(TvUtilityHostScreen(NovelDetailScreen(id)))
                        }
                    },
                )
            }
            add(TvRowData("novels", SearchSection.NOVELS.label(), novels))
        }
        if (mangaState != null) {
            addAll(
                tvMangaSearchRows(mangaState, items) { source ->
                    navigator.push(TvMangaBrowseScreen(initialSourceId = source.id, initialQuery = query.trim()))
                },
            )
        }
    }
    val speak = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        result.data?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            ?.firstOrNull { it.isNotBlank() }?.let(submit)
    }
    val voice = remember(context) { speechIntent().resolveActivity(context.packageManager) != null }
    var numeric by rememberSaveable { mutableStateOf(false) }
    TvSearchShowcase(
        query = query,
        rows = rows,
        history = history,
        scopes = scopes,
        scope = scope,
        numeric = numeric,
        onQuery = search,
        onSubmit = submit,
        onScope = { chosen = it },
        onToggle = { numeric = !numeric },
        onClearHistory = viewModel::clearHistory,
        onSpeak = if (voice) ({ speak.launch(speechIntent()) }) else null,
        extra = {
            if (searching && manga != null && mangaState != null && hasPinned) {
                TvMangaSourceFilter(mangaState.sourceFilter, manga::setSourceFilter)
            }
            if (!searching && scope == SearchScope.MANGA) {
                TvPillButton(
                    label = stringResource(MR.strings.tvui_browse_sources),
                    icon = MaterialSymbols.Rounded.Explore,
                    onClick = {
                        browsed = true
                        navigator.push(TvMangaBrowseScreen())
                    },
                    modifier = Modifier.focusRequester(browseFocus),
                )
            }
        },
    )
}

@Composable
internal fun TvSearchShowcase(
    query: String,
    rows: List<TvRowData>,
    history: List<String> = emptyList(),
    scopes: List<SearchScope> = emptyList(),
    scope: SearchScope = SearchScope.ALL,
    numeric: Boolean = false,
    onQuery: (String) -> Unit = {},
    onSubmit: (String) -> Unit = onQuery,
    onScope: (SearchScope) -> Unit = {},
    onToggle: () -> Unit = {},
    onClearHistory: () -> Unit = {},
    onSpeak: (() -> Unit)? = null,
    extra: @Composable () -> Unit = {},
) {
    val focusManager = LocalFocusManager.current
    val memory = rememberTvFocusMemory()
    val target = remember { memory.last }
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) {
        if (target == null || !memory.restore()) first.requestFocus()
    }
    val searching = query.isNotBlank()
    val visible = rows.filter { it.loading || it.items.isNotEmpty() || it.error != null }
    val anime = stringResource(MR.strings.media_mode_anime)
    val movies = stringResource(MR.strings.media_mode_movies_tv)
    val manga = stringResource(MR.strings.media_mode_manga)
    val books = stringResource(MR.strings.media_mode_novels)
    val top = if (searching) {
        (0 until 5).asSequence()
            .flatMap { index -> visible.mapNotNull { it.items.getOrNull(index) } }
            .filterNot { it.key == "more" }
            .distinctBy { it.title.lowercase() }
            .take(5)
            .map { card ->
                TvItem(
                    key = card.key,
                    title = card.title,
                    image = card.image,
                    badge = when (card.accent) {
                        TvAccents.Manga -> manga
                        TvAccents.Books -> books
                        TvAccents.Movies -> movies
                        else -> anime
                    },
                    onClick = card.onClick,
                    onLongClick = card.onLongClick,
                )
            }.toList()
    } else {
        emptyList()
    }
    Row(
        Modifier.fillMaxSize().padding(start = LocalTvContentStart.current),
        horizontalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Column(
            Modifier.width(360.dp).verticalScroll(rememberScrollState())
                .padding(vertical = YorinFocusTokens.SafeVertical),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            TvQueryDisplay(query, onQuery)
            val letters = "abcdefghijklmnopqrstuvwxyz-'"
            val symbols = "1234567890-+.,!?:;@#%&()/"
            val keys = if (numeric) symbols else letters
            keys.chunked(7).forEachIndexed { index, line ->
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    line.forEachIndexed { column, key ->
                        val modifier = if (index == 0 && column == 0) Modifier.focusRequester(first) else Modifier
                        TvKeyboardKey(key.toString(), modifier.weight(1f)) { onQuery(query + key) }
                    }
                    repeat(7 - line.length) { Spacer(Modifier.weight(1f)) }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                TvKeyboardKey(stringResource(MR.strings.tvui_search_keyboard_space), Modifier.weight(1f)) {
                    onQuery("$query ")
                }
                TvKeyboardKey(stringResource(MR.strings.tvui_search_keyboard_delete), Modifier.weight(1f)) {
                    if (query.isNotEmpty()) {
                        val end = Character.offsetByCodePoints(query, query.length, -1)
                        onQuery(query.substring(0, end))
                    }
                }
                val toggle = if (numeric) letters.take(3) else symbols.take(3)
                TvKeyboardKey(toggle, Modifier.weight(1f), onToggle)
                if (onSpeak != null) {
                    TvCircleIconButton(
                        MaterialSymbols.Rounded.Mic,
                        stringResource(MR.strings.tvui_voice_search),
                        onSpeak,
                        size = 44.dp,
                    )
                }
            }
            Text(
                stringResource(MR.strings.tvui_search_keyboard_mic_hint),
                style = TvType.Caption,
                color = TvPalette.TextSecondary,
            )
            if (history.isNotEmpty()) {
                Text(stringResource(MR.strings.search_recent), style = TvType.Label, color = TvPalette.TextSecondary)
                FlowRow(
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                    modifier = Modifier.padding(top = 4.dp),
                ) {
                    history.forEach { text -> TvFilterPill(text, false, { onSubmit(text) }) }
                    TvFilterPill(stringResource(MR.strings.search_clear_recent), false, onClearHistory)
                }
            }
        }
        CompositionLocalProvider(LocalTvContentStart provides 12.dp) {
            LazyColumn(
                modifier = Modifier.weight(1f).onKeyEvent { event ->
                    if (event.key != Key.DirectionLeft || event.type != KeyEventType.KeyDown) {
                        return@onKeyEvent false
                    }
                    if (!focusManager.moveFocus(FocusDirection.Left)) first.requestFocus()
                    true
                },
                contentPadding = PaddingValues(vertical = YorinFocusTokens.SafeVertical),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                if (scopes.size > 2) {
                    item("scope") {
                        LazyRow(
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 8.dp),
                        ) {
                            items(scopes) { option ->
                                TvFilterPill(option.label(), option == scope, { onScope(option) })
                            }
                        }
                    }
                }
                item("extra") { extra() }
                if (!searching || visible.isEmpty()) {
                    item("prompt") {
                        Text(
                            stringResource(
                                if (searching) MR.strings.no_results_found else MR.strings.tvui_search_type_to_search,
                            ),
                            style = TvType.Body,
                            color = TvPalette.TextSecondary,
                            modifier = Modifier.padding(start = 12.dp),
                        )
                    }
                }
                if (top.isNotEmpty()) {
                    item("top") {
                        TvRow(
                            TvRowData("top", stringResource(MR.strings.tvui_search_top_results), top),
                            onFocus = { memory.last = "top/${it.key}" },
                            cardWidth = 136.dp,
                            cardGap = 14.dp,
                            restore = target?.removePrefix("top/"),
                            restoreFocus = memory.requester,
                        )
                    }
                    item("sources") {
                        Text(
                            stringResource(MR.strings.tvui_search_in_sources),
                            style = TvType.RowHeader,
                            color = TvPalette.TextPrimary,
                            modifier = Modifier.padding(start = 12.dp),
                        )
                    }
                }
                items(visible, key = { it.key }) { row ->
                    if (searching && row.items.isNotEmpty() && row.error == null) {
                        TvSearchShelf(row) { card -> memory.modifier("${row.key}/${card.key}", target) }
                    } else {
                        TvRow(
                            row,
                            onFocus = { memory.last = "${row.key}/${it.key}" },
                            restore = target?.takeIf { it.startsWith("${row.key}/") }?.substringAfter('/'),
                            restoreFocus = memory.requester,
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun TvSearchShelf(row: TvRowData, cardModifier: (TvItem) -> Modifier) {
    Row(Modifier.padding(start = 12.dp), verticalAlignment = Alignment.CenterVertically) {
        Column(Modifier.width(162.dp)) {
            Text(row.title, style = TvType.Label, color = TvPalette.TextPrimary, maxLines = 2)
            val mode = when (row.items.first().accent) {
                TvAccents.Manga -> MR.strings.media_mode_manga
                TvAccents.Books -> MR.strings.media_mode_novels
                TvAccents.Movies -> MR.strings.media_mode_movies_tv
                else -> MR.strings.media_mode_anime
            }
            val count = row.items.count { it.key != "more" }
            Text(
                stringResource(MR.strings.tvui_library_titles_count, stringResource(mode), count),
                style = TvType.Caption,
                color = TvPalette.TextSecondary,
            )
        }
        LazyRow(
            contentPadding = PaddingValues(horizontal = 12.dp, vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            items(row.items, key = { it.key }) { card ->
                TvCard(
                    card,
                    width = 68.dp,
                    wide = false,
                    onFocus = {},
                    modifier = cardModifier(card).height(100.dp),
                    showCaption = false,
                )
            }
        }
    }
}

@Composable
private fun TvQueryDisplay(query: String, onQuery: (String) -> Unit) {
    Row(
        Modifier.fillMaxWidth().height(56.dp).background(TvPalette.Panel, RoundedCornerShape(12.dp))
            .padding(horizontal = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Icon(MaterialSymbols.Rounded.Search, contentDescription = null, tint = TvPalette.TextSecondary)
        Row(
            Modifier.weight(1f).horizontalScroll(rememberScrollState(), reverseScrolling = true),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(query, style = TvType.RowHeader, color = TvPalette.TextPrimary, maxLines = 1)
            val reduce = LocalTvReduceMotion.current
            var cursor by remember(query) { mutableStateOf(true) }
            LaunchedEffect(query, reduce) {
                cursor = true
                while (!reduce) {
                    delay(550)
                    cursor = !cursor
                }
            }
            Spacer(
                Modifier.padding(start = 4.dp).size(2.dp, 24.dp)
                    .background(LocalTvAccent.current.copy(alpha = if (cursor) 1f else 0f)),
            )
        }
        TvCircleIconButton(
            MaterialSymbols.Rounded.Close,
            stringResource(MR.strings.tvui_search_keyboard_clear),
            { onQuery("") },
            size = 32.dp,
            iconSize = 18.dp,
        )
    }
}

@Composable
private fun TvKeyboardKey(label: String, modifier: Modifier, onClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    Box(
        modifier.height(44.dp)
            .tvFocusGapRing(focused, cornerRadius = 10.dp)
            .clip(RoundedCornerShape(10.dp))
            .background(if (focused) TvPalette.FocusWhite else TvPalette.Panel)
            .clickable(interactionSource = interaction, indication = null, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            label,
            style = if (label.length == 1) TvType.RowHeader else TvType.Label,
            color = if (focused) TvPalette.FocusDarkText else TvPalette.TextPrimary,
            maxLines = 1,
        )
    }
}

@Composable
internal fun tvMangaSearchRows(
    state: SearchViewModel.State,
    items: TvItems,
    onSelect: ((Manga) -> Unit)? = null,
    onBrowse: (Source) -> Unit,
): List<TvRowData> {
    val context = LocalContext.current
    val duplicateNames = state.filteredItems.keys
        .groupingBy { it.name }
        .eachCount()
        .filterValues { it > 1 }
        .keys
    val seeAll = stringResource(MR.strings.media_see_all)
    return state.filteredItems.map { (source, result) ->
        val found = (result as? SearchItemResult.Success)?.result.orEmpty()
            .map { items.manga(it, fromSource = true, onSelect = onSelect) }
        val browse = { onBrowse(source) }
        val more = TvItem(key = "more", title = seeAll, image = null, onClick = browse)
        TvRowData(
            key = "manga-source:${source.id}",
            title = if (source.name in duplicateNames) {
                "${source.name} (${source.lang.uppercase()})"
            } else {
                source.name
            },
            items = if (found.isEmpty()) found else found + more,
            loading = result is SearchItemResult.Loading,
            // Retried in the source's own search, which also offers WebView for a Cloudflare check.
            error = (result as? SearchItemResult.Error)?.let {
                TvRowError(with(context) { it.throwable.formattedMessage }, onRetry = browse)
            },
        )
    }
}

@Composable
internal fun TvMangaSourceFilter(selected: SourceFilter, onSelect: (SourceFilter) -> Unit) {
    TvChips(
        options = listOf(
            SourceFilter.PinnedOnly to stringResource(MR.strings.browse_pinned_sources),
            SourceFilter.All to stringResource(MR.strings.browse_all_sources),
        ),
        selected = selected,
        onSelect = onSelect,
    )
}

@Composable
internal fun TvSearchField(
    query: String,
    onQuery: (String) -> Unit,
    onSubmit: (String) -> Unit,
    hint: String? = null,
    focusOnOpen: Boolean = true,
    /** A mic button after the field, when a speech recogniser is installed. */
    voice: Boolean = true,
    padding: PaddingValues = PaddingValues(
        start = LocalTvContentStart.current,
        end = YorinFocusTokens.SafeHorizontal,
        bottom = 18.dp,
    ),
) {
    val keyboard = LocalSoftwareKeyboardController.current
    val focusManager = LocalFocusManager.current
    // The D-pad focuses the field's shell, never the text field: some TV keyboards open on any focused text field,
    // which would cover the screen whenever focus passes by or comes back (after a voice search). OK starts typing.
    var editing by remember { mutableStateOf(false) }
    val shell = remember { MutableInteractionSource() }
    val shellFocused by shell.collectIsFocusedAsState()
    val interaction = remember { MutableInteractionSource() }
    val fieldFocused by interaction.collectIsFocusedAsState()
    val focused = shellFocused || fieldFocused
    val requester = remember { FocusRequester() }
    val fieldRequester = remember { FocusRequester() }
    var pressed by remember { mutableStateOf(false) }
    // Only when Search opens: back from a title, focus returns to the card instead (TvBrowse).
    var opened by rememberSaveable { mutableStateOf(false) }
    LaunchedEffect(Unit) {
        if (opened || !focusOnOpen) return@LaunchedEffect
        opened = true
        withFrameNanos {}
        runCatching { requester.requestFocus() }
    }
    LaunchedEffect(editing) {
        if (!editing) return@LaunchedEffect
        withFrameNanos {}
        runCatching { fieldRequester.requestFocus() }
        keyboard?.show()
    }
    /** Back to the shell, then on in [direction] if any. */
    fun stopEditing(direction: FocusDirection? = null) {
        keyboard?.hide()
        editing = false
        runCatching { requester.requestFocus() }
        direction?.let(focusManager::moveFocus)
    }
    val colors = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(12.dp)
    val context = LocalContext.current
    val canSpeak = voice && remember(context) { speechIntent().resolveActivity(context.packageManager) != null }
    val speak = rememberLauncherForActivityResult(ActivityResultContracts.StartActivityForResult()) { result ->
        val spoken = result.data
            ?.getStringArrayListExtra(RecognizerIntent.EXTRA_RESULTS)
            ?.firstOrNull()
            ?.takeIf { it.isNotBlank() }
            ?: return@rememberLauncherForActivityResult
        onQuery(spoken)
        onSubmit(spoken)
        focusManager.moveFocus(FocusDirection.Down)
    }
    Row(
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(20.dp),
        modifier = Modifier
            .padding(padding)
            .fillMaxWidth(),
    ) {
        Box(
            Modifier
                .weight(1f)
                .focusRequester(requester)
                .focusProperties { canFocus = !editing }
                .onPreviewKeyEvent { event ->
                    val wasPressed = pressed
                    if (event.type == KeyEventType.KeyUp) pressed = false
                    if (editing) return@onPreviewKeyEvent false
                    val ok = event.key == Key.DirectionCenter || event.key == Key.Enter || event.key == Key.NumPadEnter
                    // Only an OK pressed here: the one that picked Search in the menu lands its key-up on the field.
                    if (ok && event.type == KeyEventType.KeyDown && event.nativeKeyEvent.repeatCount == 0) {
                        pressed = true
                    }
                    if (ok && event.type == KeyEventType.KeyUp && wasPressed && !event.nativeKeyEvent.isCanceled) {
                        editing = true
                    }
                    ok
                }
                .focusable(interactionSource = shell),
        ) {
            BasicTextField(
                value = query,
                onValueChange = onQuery,
                singleLine = true,
                interactionSource = interaction,
                textStyle = MaterialTheme.typography.titleLarge.copy(color = colors.onSurface),
                cursorBrush = SolidColor(colors.primary),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Search, showKeyboardOnFocus = false),
                keyboardActions = KeyboardActions(
                    onSearch = {
                        onSubmit(query)
                        stopEditing(FocusDirection.Down)
                    },
                ),
                modifier = Modifier
                    .fillMaxWidth()
                    .focusRequester(fieldRequester)
                    .focusProperties { canFocus = editing }
                    .onFocusChanged { if (!it.isFocused && editing) editing = false }
                    .onPreviewKeyEvent { event ->
                        val direction = when (event.key) {
                            Key.DirectionDown -> FocusDirection.Down
                            Key.DirectionRight -> if (canSpeak) FocusDirection.Right else null
                            else -> null
                        }
                        val back = event.key == Key.Back
                        if (direction == null && !back) {
                            // OK with the keyboard closed (Back hid it): open it again.
                            val ok = event.key == Key.DirectionCenter || event.key == Key.Enter
                            if (ok && event.type == KeyEventType.KeyUp) keyboard?.show()
                            return@onPreviewKeyEvent false
                        }
                        if (event.type == KeyEventType.KeyDown) stopEditing(direction)
                        true
                    },
                decorationBox = { field ->
                    Row(
                        verticalAlignment = Alignment.CenterVertically,
                        modifier = Modifier
                            .background(
                                if (focused) colors.surfaceVariant else colors.surfaceVariant.copy(alpha = 0.6f),
                                shape,
                            )
                            .border(
                                width = 2.5.dp,
                                color = if (focused) colors.onSurface else colors.surfaceVariant,
                                shape = shape,
                            )
                            .padding(horizontal = 22.dp, vertical = 14.dp),
                    ) {
                        Icon(
                            MaterialSymbols.Rounded.Search,
                            contentDescription = null,
                            tint = colors.onSurfaceVariant,
                            modifier = Modifier.size(26.dp),
                        )
                        Spacer(Modifier.width(14.dp))
                        Box {
                            if (query.isEmpty()) {
                                Text(
                                    hint ?: stringResource(MR.strings.tvui_search_hint),
                                    style = MaterialTheme.typography.titleLarge,
                                    color = colors.onSurfaceVariant,
                                )
                            }
                            field()
                        }
                    }
                },
            )
        }
        if (canSpeak) {
            IconButton(
                onClick = { runCatching { speak.launch(speechIntent()) } },
                modifier = Modifier.size(MicSize),
                scale = IconButtonDefaults.scale(focusedScale = 1.06f),
            ) {
                Icon(MaterialSymbols.Rounded.Mic, contentDescription = stringResource(MR.strings.tvui_voice_search))
            }
        }
    }
}

/** As tall as the field. */
private val MicSize = 56.dp

private fun speechIntent() = Intent(RecognizerIntent.ACTION_RECOGNIZE_SPEECH)
    .putExtra(RecognizerIntent.EXTRA_LANGUAGE_MODEL, RecognizerIntent.LANGUAGE_MODEL_FREE_FORM)
