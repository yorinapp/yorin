package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.presentation.components.relativeDateText
import eu.kanade.presentation.history.HistoryUiModel
import eu.kanade.presentation.util.Screen
import eu.kanade.presentation.util.formatChapterNumber
import eu.kanade.presentation.util.rememberIs24HourSystem
import eu.kanade.tachiyomi.ui.history.HistoryViewModel
import eu.kanade.tachiyomi.ui.library.LibraryViewModel
import eu.kanade.tachiyomi.util.lang.toTimestampString
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.library.episodeLabel
import mihon.feature.media.ui.recents.MediaHistoryGrouping
import mihon.feature.media.ui.recents.MediaHistoryViewModel
import shiori.domain.media.model.MediaKind
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.domain.history.model.HistoryWithRelations
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.rememberTvFocusMemory
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens
import kotlin.time.Instant

/**
 * The manga reading history on TV, by day: OK reads on, a long press or MENU offers the title's page and removing
 * the entry; Clear history empties it.
 */
class TvMangaHistoryScreen : Screen() {

    @Composable
    override fun Content() {
        TvTheme { TvHistoryPage(MediaMode.MANGA) }
    }
}

@Composable
fun TvHistoryPage(mode: MediaMode? = null) {
    val context = LocalContext.current
    val locale = LocalLocale.current
    val is24HourSystem = rememberIs24HourSystem()
    val timeFormat by remember { context.appGraph.uiPreferences.timeFormat }.collectAsState()
    val timeFormatter = remember(timeFormat, locale, is24HourSystem) {
        UiPreferences.timeFormat(timeFormat, locale.platformLocale, is24HourSystem)
    }
    var clearing by remember(mode) { mutableStateOf(false) }
    val clear: () -> Unit
    if (mode == MediaMode.MANGA) {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<HistoryViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val resume = rememberTvResume(viewModel)
        val library by metroViewModel<LibraryViewModel>().state.collectAsStateWithLifecycle()
        val favorites = library.libraryData.favoritesById
        clear = viewModel::removeAllHistory
        var acting by remember { mutableStateOf<HistoryWithRelations?>(null) }
        val list = state.list
        val groups = remember(list, favorites, locale, timeFormatter) {
            val days = linkedMapOf<HistoryUiModel.Header?, MutableList<TvItem>>()
            var day: HistoryUiModel.Header? = null
            for (model in list.orEmpty()) {
                when (model) {
                    is HistoryUiModel.Header -> day = model
                    is HistoryUiModel.Item -> {
                        val history = model.item
                        val chapterLabel = history.chapterNumber.takeIf { it > -1 }?.let {
                            context.stringResource(MR.strings.folder_sync_chapter_short, formatChapterNumber(it))
                        }
                        val readAt = history.readAt?.toTimestampString(timeFormatter)
                        days.getOrPut(day) { mutableListOf() } += TvItem(
                            key = history.id.toString(),
                            title = history.title,
                            image = history.coverData,
                            meta = listOfNotNull(chapterLabel, readAt).joinToString(" · "),
                            progress = favorites[history.mangaId]?.libraryManga?.let {
                                it.readCount.toFloat() / it.totalChapters.coerceAtLeast(1)
                            },
                            accent = TvAccents.Manga,
                            onClick = { resume(history.mangaId, history.chapterId) },
                            onLongClick = { acting = history },
                        )
                    }
                }
            }
            days
        }

        TvMangaHistoryContent(
            rows = groups.map { (day, items) ->
                TvRowData(key = "day:${day?.date}", title = relativeDateText(day?.date), items = items)
            },
            isEmpty = list != null && groups.isEmpty(),
            onClearHistory = { clearing = true },
        )
        acting?.let { history ->
            TvChoicePanel(
                title = history.title,
                choices = listOf(
                    "open" to stringResource(MR.strings.tvui_title_page),
                    "remove" to stringResource(MR.strings.action_remove),
                    "reset" to stringResource(MR.strings.dialog_with_checkbox_reset),
                ),
                current = null,
                onDismissRequest = { acting = null },
            ) { choice ->
                acting = null
                when (choice) {
                    "open" -> navigator.push(TvMangaDetailScreen(history.mangaId))
                    "remove" -> viewModel.removeFromHistory(history)
                    "reset" -> viewModel.removeAllFromHistory(history.mangaId)
                }
            }
        }
    } else {
        val history = metroViewModel<MediaHistoryViewModel>()
        val state by history.state.collectAsStateWithLifecycle()
        LifecycleResumeEffect(history) {
            history.refresh()
            onPauseOrDispose {}
        }
        val hidden by context.appGraph.mediaPreferences.hiddenModes.collectAsState()
        val modes = if (mode != null) {
            listOf(mode)
        } else {
            listOf(MediaMode.ANIME, MediaMode.MOVIES_TV).filterNot { it.name in hidden }
        }
        clear = { modes.forEach(history::clear) }
        val items = rememberTvItems()
        val scope = rememberCoroutineScope()
        val days = remember(state.items, modes) {
            MediaHistoryGrouping.byDay(state.items.filter { entry -> modes.any { entry.media.kind in it.kinds } })
        }
        val rows = days.map { (day, entries) ->
            TvRowData(
                key = "day:$day",
                title = relativeDateText(day),
                wide = true,
                items = entries.map { entry ->
                    val media = entry.media
                    val episode = entry.episode
                    val time = Instant.fromEpochMilliseconds(entry.lastSeen).toTimestampString(timeFormatter)
                    val caption = if (media.kind == MediaKind.MOVIE) {
                        stringResource(MR.strings.media_kind_movie)
                    } else {
                        episodeLabel(episode.seasonNumber, episode.episodeNumber)
                    }
                    TvItem(
                        key = "episode:${episode.id}",
                        title = media.title,
                        image = episode.previewUrl ?: media.backgroundUrl ?: media.thumbnailUrl,
                        meta = "$caption · $time",
                        progress = when {
                            episode.seen -> 1f
                            episode.durationMs > 0 -> episode.positionMs.toFloat() / episode.durationMs
                            else -> null
                        },
                        accent = if (media.kind == MediaKind.ANIME) TvAccents.Anime else TvAccents.Movies,
                        onClick = {
                            scope.launch {
                                try {
                                    context.appGraph.mediaPlaybackLauncher.pressPlay(context, media, episode.id)
                                } catch (e: CancellationException) {
                                    throw e
                                } catch (_: Exception) {
                                    items.details(media)
                                }
                            }
                        },
                        onLongClick = { items.details(media) },
                    )
                },
            )
        }
        val labels = modes.map {
            stringResource(if (it == MediaMode.ANIME) MR.strings.media_mode_anime else MR.strings.media_mode_movies_tv)
        }
        TvMangaHistoryContent(
            rows = rows,
            isEmpty = !state.loading && rows.isEmpty(),
            onClearHistory = { clearing = true },
            subtitle = labels.joinToString(" · "),
            manga = false,
        )
    }
    if (clearing) {
        TvChoicePanel(
            title = stringResource(MR.strings.clear_history_confirmation),
            choices = listOf("clear" to stringResource(MR.strings.pref_clear_history)),
            current = null,
            onDismissRequest = { clearing = false },
        ) {
            clearing = false
            clear()
        }
    }
}

@Composable
internal fun TvMangaHistoryContent(
    rows: List<TvRowData>,
    isEmpty: Boolean,
    onClearHistory: () -> Unit,
    subtitle: String = stringResource(MR.strings.media_mode_manga),
    manga: Boolean = true,
) {
    val memory = rememberTvFocusMemory()
    val target = remember { memory.last }
    val clear = remember { FocusRequester() }
    val first = rows.firstOrNull()?.items?.firstOrNull()?.key
    val selected = target?.takeIf { rows.any { row -> row.items.any { it.key == target } } } ?: first
    var entered by remember { mutableStateOf(false) }
    LaunchedEffect(first, isEmpty) {
        if (!entered && (first != null || isEmpty)) {
            entered = true
            if (!memory.restore()) runCatching { clear.requestFocus() }
        }
    }
    val start = LocalTvContentStart.current
    val end = YorinFocusTokens.SafeHorizontal
    LazyColumn(
        modifier = Modifier.fillMaxSize().background(TvPalette.Ground),
        contentPadding = PaddingValues(vertical = YorinFocusTokens.SafeVertical),
        verticalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        item("title") {
            Row(
                Modifier.fillMaxWidth().padding(start = start, end = end),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(14.dp),
            ) {
                Text(stringResource(MR.strings.history), style = TvType.Title, color = TvPalette.TextPrimary)
                Text(
                    "$subtitle · ${rows.sumOf { it.items.size }}",
                    style = TvType.Body,
                    color = TvPalette.TextSecondary,
                    modifier = Modifier.weight(1f),
                    maxLines = 1,
                )
                TvPillButton(
                    stringResource(MR.strings.pref_clear_history),
                    onClearHistory,
                    modifier = Modifier.focusRequester(clear),
                )
            }
        }
        if (isEmpty) {
            item("empty") {
                TvEmptyState(
                    title = stringResource(
                        if (manga) MR.strings.information_no_recent_manga else MR.strings.media_history_empty,
                    ),
                )
            }
        }
        items(rows, key = { it.key }) { row ->
            Column {
                Text(
                    row.title,
                    style = TvType.RowHeader,
                    color = TvPalette.TextPrimary,
                    modifier = Modifier.padding(start = start),
                )
                LazyRow(
                    modifier = Modifier.tvRow().focusRestorer(),
                    horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
                    contentPadding = PaddingValues(start = start, end = end, top = 16.dp),
                ) {
                    items(row.items, key = { it.key }) { item ->
                        val width = if (row.wide) TvDimens.StillWidth else TvDimens.PosterWidth
                        Column(Modifier.width(width)) {
                            TvCard(
                                TvItem(
                                    key = item.key,
                                    title = item.title,
                                    image = item.image,
                                    progress = item.progress,
                                    accent = item.accent,
                                    onClick = item.onClick,
                                    onLongClick = item.onLongClick,
                                ),
                                width,
                                wide = row.wide,
                                onFocus = {},
                                modifier = memory.modifier(item.key, selected),
                            )
                            item.meta?.let {
                                Text(
                                    it,
                                    style = TvType.Caption,
                                    color = TvPalette.TextSecondary,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}
