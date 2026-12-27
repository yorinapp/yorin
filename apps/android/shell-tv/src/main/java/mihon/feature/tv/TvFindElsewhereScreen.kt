package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.ui.browse.migration.search.MigrateSearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SearchViewModel
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SourceFilter
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.media.ui.search.MediaSearchRanking
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.YorinFocusTokens
import tachiyomi.domain.source.model.Source as DomainSource

internal class TvFindElsewhereScreen(private val title: String, private val mangaId: Long?) : Screen() {
    @Composable
    override fun Content() {
        TvTheme {
            val migration = mangaId?.let { id ->
                assistedMetroViewModel<MigrateSearchViewModel, MigrateSearchViewModel.Factory> { create(id) }
            }
            val current = migration?.state?.collectAsStateWithLifecycle()?.value?.from
            // Continue on skips migration setup, so the configured list may be empty or unavailable on this TV.
            var configured by rememberSaveable { mutableStateOf<Boolean?>(null) }
            LaunchedEffect(migration) {
                if (migration != null && configured == null) {
                    configured = migration.getEnabledSources().isNotEmpty()
                }
            }
            if (migration != null && (current == null || configured == null)) {
                Box(Modifier.fillMaxSize().background(TvBackground))
                return@TvTheme
            }
            if (migration != null && configured == true) {
                FindElsewhereSearch(migration, current)
            } else {
                val global = assistedMetroViewModel<GlobalSearchViewModel, GlobalSearchViewModel.Factory> {
                    create(initialQuery = current?.title ?: title, initialExtensionFilter = null)
                }
                val preferences = LocalContext.current.appGraph.sourcePreferences
                val pinned = remember { preferences.pinnedSources.get().isNotEmpty() }
                LaunchedEffect(global) {
                    if (!pinned) global.setSourceFilter(SourceFilter.All)
                }
                FindElsewhereSearch(global, current, showFilter = pinned)
            }
        }
    }
}

@Composable
private fun FindElsewhereSearch(viewModel: SearchViewModel, current: Manga?, showFilter: Boolean = false) {
    val navigator = LocalNavigator.currentOrThrow
    val state by viewModel.state.collectAsStateWithLifecycle()
    val query = state.searchQuery.orEmpty()
    val onSelect = rememberMigrationSelection(current)
    LaunchedEffect(query) {
        if (query.isNotBlank()) {
            delay(MediaSearchRanking.SEARCH_DEBOUNCE_MS)
            viewModel.search()
        }
    }
    val rows = if (query.isBlank()) {
        emptyList()
    } else {
        tvMangaSearchRows(state, rememberTvItems(), onSelect) { source ->
            navigator.push(
                if (current == null) {
                    TvMangaBrowseScreen(initialSourceId = source.id, initialQuery = query.trim())
                } else {
                    TvMigrationSourceScreen(current, source, query.trim())
                },
            )
        }
    }
    TvBrowse(
        hero = emptyList(),
        rows = rows,
        requestFocus = false,
        header = {
            Column {
                Column(
                    Modifier.padding(
                        start = LocalTvContentStart.current,
                        end = YorinFocusTokens.SafeHorizontal,
                        bottom = 10.dp,
                    ),
                ) {
                    Text(
                        stringResource(MR.strings.continue_on_missing_find).uppercase(),
                        style = TvEyebrow,
                        color = TvAccents.Manga,
                    )
                    if (current != null) {
                        Text(
                            current.title,
                            style = MaterialTheme.typography.headlineSmall,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 6.dp),
                        )
                    }
                }
                TvSearchField(
                    query = query,
                    onQuery = viewModel::updateSearchQuery,
                    onSubmit = {
                        viewModel.updateSearchQuery(it)
                        viewModel.search()
                    },
                    hint = stringResource(MR.strings.continue_on_missing_find),
                )
                if (showFilter) TvMangaSourceFilter(state.sourceFilter, viewModel::setSourceFilter)
            }
        },
        empty = if (query.isNotBlank() && rows.none { it.error != null }) {
            { TvEmpty(stringResource(MR.strings.no_results_found)) }
        } else {
            null
        },
    )
}

// A migration source need not be in the enabled list used by the regular TV browser.
private class TvMigrationSourceScreen(
    private val current: Manga,
    source: Source,
    private val query: String,
) : Screen() {
    private val id = source.id
    private val name = source.name
    private val lang = source.lang
    private val supportsLatest = source.supportsLatest

    @Composable
    override fun Content() {
        TvTheme {
            val source = remember { DomainSource(id, lang, name, supportsLatest, isStub = false) }
            TvMangaSourceContent(
                models = emptyList(),
                sources = listOf(source),
                active = source,
                onSelectSource = {},
                initialQuery = query,
                initialGenre = null,
                onSelectManga = rememberMigrationSelection(current),
            )
        }
    }
}

@Composable
private fun rememberMigrationSelection(current: Manga?): ((Manga) -> Unit)? {
    if (current == null) return null
    val navigator = LocalNavigator.currentOrThrow
    var selected by rememberSaveable { mutableStateOf<Manga?>(null) }
    selected?.let { target ->
        TvMigratePanel(
            current = current,
            target = target,
            onShowTitle = {
                selected = null
                navigator.push(TvMangaDetailScreen(target.id, fromSource = true))
            },
            onDismissRequest = { selected = null },
            onComplete = {
                navigator.popUntil { it is TvFindElsewhereScreen }
                navigator.replace(TvMangaDetailScreen(target.id))
            },
        )
    }
    return remember { { target: Manga -> selected = target } }
}
