package mihon.feature.novels.ui

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.components.relativeDateText
import eu.kanade.presentation.components.tabRootScrollBehavior
import eu.kanade.tachiyomi.ui.main.LaunchReadyHost
import kotlinx.datetime.TimeZone
import kotlinx.datetime.toLocalDateTime
import mihon.app.di.appGraph
import mihon.feature.library.NovelRecentlyAdded
import mihon.feature.library.recentlyAddedToggleAction
import mihon.feature.novels.NovelChapterNaming
import mihon.feature.novels.NovelPageState
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.details.CatalogCover
import mihon.feature.novels.reader.NovelReaderActivity
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.History
import mihon.icons.materialsymbols.rounded.NewReleases
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.PullRefresh
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route
import kotlin.time.Instant

/** Recents in Novels mode: reading history by day and the library's new chapters (pull to refresh). */
@Composable
fun NovelRecentsScreen(updates: Boolean, onSelectSegment: (Int) -> Unit) {
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    val context = LocalContext.current
    val viewModel = metroViewModel<NovelRecentsViewModel>()
    val state by viewModel.state.collectAsStateWithLifecycle()
    LaunchedEffect(Unit) { (context as? LaunchReadyHost)?.ready = true }

    Scaffold(
        topBarScrollBehavior = tabRootScrollBehavior(),
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.label_recents),
                largeTitle = true,
                scrollBehavior = scrollBehavior,
                actions = { AppBarActions(listOf(recentlyAddedToggleAction())) },
                bottomContent = {
                    Column {
                        NovelRecentlyAdded()
                        SegmentedPicker(
                            options = listOf(
                                stringResource(MR.strings.history),
                                stringResource(MR.strings.label_recent_updates),
                            ),
                            selectedIndex = if (updates) 1 else 0,
                            onSelect = onSelectSegment,
                            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 2.dp, bottom = 8.dp),
                        )
                    }
                },
            )
        },
    ) { padding ->
        PullRefresh(
            refreshing = state.refreshing,
            enabled = true,
            onRefresh = viewModel::refresh,
            indicatorPadding = PaddingValues(top = padding.calculateTopPadding()),
        ) {
            when {
                state.loading -> LoadingScreen(Modifier.padding(padding))
                updates && state.updates.isEmpty() -> Column(Modifier.padding(padding)) {
                    EmptyScreen(
                        message = stringResource(MR.strings.novels_no_new_chapters),
                        icon = MaterialSymbols.Rounded.NewReleases,
                        modifier = Modifier.weight(1f),
                    )
                }
                !updates && state.history.isEmpty() -> Column(Modifier.padding(padding)) {
                    EmptyScreen(
                        message = stringResource(MR.strings.novels_history_empty),
                        description = stringResource(MR.strings.novels_history_empty_description),
                        icon = MaterialSymbols.Rounded.History,
                        modifier = Modifier.weight(1f),
                    )
                }
                else -> LazyColumn(
                    modifier = Modifier.fillMaxSize(),
                    contentPadding = PaddingValues(
                        top = padding.calculateTopPadding(),
                        bottom = padding.calculateBottomPadding() + 16.dp,
                    ),
                ) {
                    if (updates) {
                        items(state.updates, key = { "u" + it.id }) { item ->
                            RecentRow(
                                title = item.novel.title,
                                subtitle = pluralStringResource(
                                    MR.plurals.novels_new_chapters_count,
                                    item.newChapters.toInt(),
                                    item.newChapters.toInt(),
                                ),
                                cover = context.appGraph.novelFiles.cover(item.novel),
                                catalog = rememberCatalogCover(item.novel.sourceId, item.novel.url, item.novel.title),
                                onClick = { appNavigator.push(Route.NovelDetail(item.id)) },
                            )
                        }
                    } else {
                        val days = state.history.groupBy {
                            Instant.fromEpochMilliseconds(it.lastRead)
                                .toLocalDateTime(TimeZone.currentSystemDefault()).date
                        }
                        days.forEach { (day, rows) ->
                            item(key = "day-$day") { GroupedSectionHeader(relativeDateText(day)) }
                            items(rows, key = { "h" + it.chapter.id }) { item ->
                                val format = NovelPageState.storedFormat(item.novel)
                                val number = NovelChapterNaming.displayNumber(item.chapter.number, format != null)
                                RecentRow(
                                    title = item.novel.title,
                                    subtitle = listOfNotNull(
                                        // A book is one file: its format, not the name of the section last read
                                        format?.uppercase()
                                            ?: number?.let { stringResource(MR.strings.novels_chapter_number, it) }
                                            ?: item.chapter.name,
                                        "${NovelReadingMath.percent(item.progress)}%",
                                    ).joinToString(" · "),
                                    cover = context.appGraph.novelFiles.cover(item.novel),
                                    catalog = rememberCatalogCover(
                                        item.novel.sourceId,
                                        item.novel.url,
                                        item.novel.title,
                                    ),
                                    onClick = {
                                        context.startActivity(
                                            NovelReaderActivity.intent(context, item.novel.id, item.chapter.id),
                                        )
                                    },
                                    onRemove = { viewModel.removeHistory(item.novel.id) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun RecentRow(
    title: String,
    subtitle: String,
    cover: Any?,
    catalog: CatalogCover,
    onClick: () -> Unit,
    onRemove: (() -> Unit)? = null,
) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 72.dp)
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        NovelCover(cover, title, Modifier.width(44.dp), catalog)
        Column(Modifier.weight(1f).padding(horizontal = 12.dp)) {
            Text(title, style = MaterialTheme.typography.titleSmall, maxLines = 2, overflow = TextOverflow.Ellipsis)
            Text(
                subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        onRemove?.let {
            IconButton(onClick = it, modifier = Modifier.size(48.dp)) {
                Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.novels_remove_from_history, title))
            }
        }
    }
}
