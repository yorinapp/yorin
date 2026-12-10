package mihon.feature.tv

import android.content.Intent
import android.speech.RecognizerIntent
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.runtime.Composable
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.platform.LocalSoftwareKeyboardController
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.FilterChip
import androidx.tv.material3.FilterChipDefaults
import androidx.tv.material3.Icon
import androidx.tv.material3.IconButton
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.media.discover.Loadable
import mihon.feature.media.ui.detail.MediaDetailScreen
import mihon.feature.media.ui.search.MediaSearchRanking
import mihon.feature.media.ui.search.MediaSearchViewModel
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopes
import mihon.feature.media.ui.search.SearchSection
import mihon.feature.media.ui.search.label
import mihon.feature.media.ui.search.popularLabel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.History
import mihon.icons.materialsymbols.rounded.Mic
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState

/**
 * Search on TV: one field (the system keyboard, with its voice input, opens on OK), scope chips (Everything and the
 * sections that are on), the recent searches and the scope's popular rows, then the results split by type (In your
 * library, Movies, TV shows, Anime) and each anime source's row. Manga on TV searches the library only.
 *
 * It opens on the current mode's scope ([initialScope]: the section you came from, else the app's mode), never on
 * Everything, which stays the first chip for a manual pick.
 */
@Composable
fun TvSearchPage(initialScope: SearchScope = SearchScope.ALL) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val items = rememberTvItems()
    val viewModel = metroViewModel<MediaSearchViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    val history by viewModel.history.collectAsStateWithLifecycle()
    val popular by viewModel.popular.collectAsStateWithLifecycle()
    val prefs = context.appGraph.mediaPreferences
    val hidden by prefs.hiddenModes.collectAsState()
    val scopes = SearchScopes.available(hidden)
    var chosen by rememberSaveable(initialScope) {
        val from = SearchScopes.mode(initialScope)
        mutableStateOf(SearchScopes.initial(from, null, prefs.hiddenModes.get()))
    }
    val scope = chosen.takeIf { it in scopes }
        ?: SearchScopes.initial(null, null, hidden)
    LaunchedEffect(scope) { prefs.searchScope.set(scope) }
    val shown = SearchScopes.sections(scope, hidden)
    viewModel.includeMovies = SearchSection.MOVIES in shown
    var query by rememberSaveable { mutableStateOf(state.query) }
    val latestQuery by rememberUpdatedState(state.query.takeIf { state.searched })
    DisposableEffect(viewModel) { onDispose { latestQuery?.let(viewModel::record) } }
    val search: (String) -> Unit = {
        query = it
        viewModel.setQuery(it)
    }
    val searching = query.isNotBlank()
    val popularSections = SearchScopes.popular(scope, hidden)
    LaunchedEffect(popularSections) { viewModel.loadPopular(popularSections) }
    val popularTitles = popularSections.associateWith { popularLabel(it) }
    val rows = buildList {
        if (!searching) {
            popularSections.forEach { section ->
                val title = popularTitles.getValue(section)
                val key = "popular:${section.name}"
                if (section == SearchSection.ANIME) {
                    when (val anime = popular.anime) {
                        null, Loadable.Loading -> add(TvRowData(key, title, emptyList(), loading = true))
                        is Loadable.Ready -> add(TvRowData(key, title, anime.value.map { items.catalog(it) }))
                        is Loadable.Failed -> Unit
                    }
                } else {
                    when (val row = popular.rows[section]) {
                        null, Loadable.Loading -> add(TvRowData(key, title, emptyList(), loading = true))
                        is Loadable.Ready -> add(TvRowData(key, title, row.value.items.map { items.stremio(it) }))
                        is Loadable.Failed -> Unit
                    }
                }
            }
            return@buildList
        }
        val library = state.library.filter { it.section in shown }.mapNotNull { hit ->
            val media = hit.media ?: return@mapNotNull hit.manga?.let(items::manga)
            TvItem(
                key = "lib:${media.id}",
                title = media.title,
                image = media.thumbnailUrl,
                backdrop = media.backgroundUrl,
                meta = hit.section.label(),
                onClick = {
                    navigator.push(MediaDetailScreen(media.sourceId, media.url, media.title, media.thumbnailUrl))
                },
            )
        }
        if (library.isNotEmpty()) add(TvRowData("library", SearchSection.LIBRARY.label(), library))
        if (SearchSection.MOVIES in shown) {
            if (state.stremio == null) {
                val label = stringResource(MR.strings.media_mode_movies_tv)
                add(TvRowData("stremio-loading", label, emptyList(), loading = true))
            } else {
                state.stremioByType.filter { it.first in shown }.forEach { (section, results) ->
                    add(TvRowData("type:${section.name}", section.label(), results.map { items.stremio(it) }))
                }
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
                    ),
                )
            }
        }
    }
    TvBrowse(
        hero = emptyList(),
        rows = rows,
        requestFocus = false,
        header = {
            Column {
                TvSearchField(
                    query = query,
                    onQuery = search,
                    onSubmit = viewModel::record,
                )
                if (scopes.size > 2) TvScopeChips(scopes, scope) { chosen = it }
                if (!searching && history.isNotEmpty()) {
                    TvRecentSearches(history, onPick = search, onClear = viewModel::clearHistory)
                }
            }
        },
    )
}

/** Everything first, then the sections; Down from the field lands on the chosen one, Left reaches Everything. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvScopeChips(scopes: List<SearchScope>, selected: SearchScope, onSelect: (SearchScope) -> Unit) {
    val selectedRequester = remember { FocusRequester() }
    LazyRow(
        modifier = Modifier.padding(bottom = 16.dp).focusRestorer(selectedRequester),
        contentPadding = PaddingValues(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        items(scopes, key = { it.name }) { scope ->
            FilterChip(
                selected = scope == selected,
                onClick = { onSelect(scope) },
                modifier = if (scope == selected) Modifier.focusRequester(selectedRequester) else Modifier,
                colors = FilterChipDefaults.colors(
                    selectedContainerColor = MaterialTheme.colorScheme.primary.copy(alpha = 0.35f),
                    selectedContentColor = MaterialTheme.colorScheme.onSurface,
                    focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                    focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
                    focusedSelectedContainerColor = MaterialTheme.colorScheme.onSurface,
                    focusedSelectedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
                ),
            ) {
                Text(scope.label(), style = MaterialTheme.typography.labelLarge)
            }
        }
    }
}

/** The recent searches as chips: OK searches one again; the last chip clears them. */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
private fun TvRecentSearches(history: List<String>, onPick: (String) -> Unit, onClear: () -> Unit) {
    Column(Modifier.padding(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal, bottom = 16.dp)) {
        Text(
            stringResource(MR.strings.search_recent),
            style = MaterialTheme.typography.titleMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(bottom = 8.dp),
        )
        LazyRow(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            items(history, key = { it }) { text ->
                FilterChip(
                    selected = false,
                    onClick = { onPick(text) },
                    leadingIcon = { Icon(MaterialSymbols.Rounded.History, null, Modifier.size(18.dp)) },
                    colors = FilterChipDefaults.colors(
                        focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                        focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
                    ),
                ) {
                    Text(text, style = MaterialTheme.typography.labelLarge, maxLines = 1)
                }
            }
            item(key = "clear") {
                FilterChip(
                    selected = false,
                    onClick = onClear,
                    colors = FilterChipDefaults.colors(
                        focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                        focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
                    ),
                ) {
                    Text(stringResource(MR.strings.search_clear_recent), style = MaterialTheme.typography.labelLarge)
                }
            }
        }
    }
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
    val context = LocalContext.current
    val canSpeak = voice && remember(context) { speechIntent().resolveActivity(context.packageManager) != null }
    // The recogniser's text goes straight to the search: no keyboard, and focus moves on to the results.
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
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        modifier = Modifier
            .padding(start = LocalTvContentStart.current, end = TvDimens.SafeHorizontal, bottom = 12.dp)
            .fillMaxWidth(),
    ) {
        Box(
            Modifier
                .weight(1f)
                .focusRequester(requester)
                .focusProperties { canFocus = !editing }
                .onPreviewKeyEvent { event ->
                    if (editing) return@onPreviewKeyEvent false
                    val ok = event.key == Key.DirectionCenter || event.key == Key.Enter || event.key == Key.NumPadEnter
                    // Only an OK pressed here: the one that picked Search in the menu lands its key-up on the field.
                    if (ok && event.type == KeyEventType.KeyDown) pressed = true
                    if (ok && event.type == KeyEventType.KeyUp && pressed) {
                        pressed = false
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
                        // The text field keeps these for its cursor: on the remote Down goes on to the chips and rows,
                        // Right to the mic (the keyboard has its own cursor keys), Back out of typing.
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
                                RoundedCornerShape(28.dp),
                            )
                            .border(
                                width = 2.dp,
                                color = if (focused) colors.onSurface else colors.surfaceVariant,
                                shape = RoundedCornerShape(28.dp),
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
