package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.MaterialTheme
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
import eu.kanade.tachiyomi.util.lang.toTimestampString
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.DeleteSweep
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.domain.history.model.HistoryWithRelations
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.theme.YorinFocusTokens

/**
 * The manga reading history on TV, by day: OK reads on, a long press or MENU offers the title's page and removing
 * the entry; Clear history empties it.
 */
class TvMangaHistoryScreen : Screen() {

    @Composable
    override fun Content() {
        val context = LocalContext.current
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<HistoryViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val resume = rememberTvResume(viewModel)
        val locale = LocalLocale.current
        val is24HourSystem = rememberIs24HourSystem()
        val timeFormat by remember { context.appGraph.uiPreferences.timeFormat }.collectAsState()
        val timeFormatter = remember(timeFormat, locale, is24HourSystem) {
            UiPreferences.timeFormat(timeFormat, locale.platformLocale, is24HourSystem)
        }
        var acting by remember { mutableStateOf<HistoryWithRelations?>(null) }
        var clearing by remember { mutableStateOf(false) }
        val list = state.list
        val groups = remember(list, locale, timeFormatter) {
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
                            badge = chapterLabel,
                            accent = TvAccents.Manga,
                            onClick = { resume(history.mangaId, history.chapterId) },
                            onLongClick = { acting = history },
                        )
                    }
                }
            }
            days
        }

        TvTheme {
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
            if (clearing) {
                TvChoicePanel(
                    title = stringResource(MR.strings.clear_history_confirmation),
                    choices = listOf("clear" to stringResource(MR.strings.pref_clear_history)),
                    current = null,
                    onDismissRequest = { clearing = false },
                ) {
                    clearing = false
                    viewModel.removeAllHistory()
                }
            }
        }
    }
}

@Composable
internal fun TvMangaHistoryContent(
    rows: List<TvRowData>,
    isEmpty: Boolean,
    onClearHistory: () -> Unit,
) {
    var last by rememberSaveable { mutableStateOf<String?>(null) }
    val cards = remember(rows) { rows.flatMap { it.items }.associateBy { it.key } }
    val focused = cards[last] ?: cards.values.firstOrNull()
    val focus = remember { FocusRequester() }
    val clear = remember { FocusRequester() }
    LaunchedEffect(rows.isNotEmpty(), isEmpty) {
        if (focused == null && !isEmpty) return@LaunchedEffect
        withFrameNanos {}
        if (focused == null || !runCatching { focus.requestFocus() }.getOrDefault(false)) {
            runCatching { clear.requestFocus() }
        }
    }
    Box(Modifier.fillMaxSize().background(TvBackground).tvKeepFocus(focus, clear)) {
        TvBackdrop(focused)
        TvFocusPadding(72.dp) {
            LazyColumn(
                modifier = Modifier.fillMaxSize().focusGroup(),
                contentPadding = PaddingValues(
                    top = YorinFocusTokens.SafeVertical,
                    bottom = YorinFocusTokens.SafeVertical + 32.dp,
                ),
            ) {
                item(key = "title") {
                    Column(
                        Modifier.padding(start = LocalTvContentStart.current, end = YorinFocusTokens.SafeHorizontal),
                    ) {
                        Text(
                            stringResource(MR.strings.media_mode_manga).uppercase(),
                            style = TvEyebrow,
                            color = TvAccents.Manga,
                        )
                        Row(
                            Modifier.fillMaxWidth().padding(top = 12.dp, bottom = 16.dp),
                            verticalAlignment = Alignment.CenterVertically,
                            horizontalArrangement = Arrangement.spacedBy(24.dp),
                        ) {
                            Text(stringResource(MR.strings.history), style = MaterialTheme.typography.displaySmall)
                            TvButton(
                                stringResource(MR.strings.pref_clear_history),
                                MaterialSymbols.Rounded.DeleteSweep,
                                onClick = onClearHistory,
                                modifier = Modifier.focusRequester(clear),
                            )
                        }
                    }
                }
                if (isEmpty) {
                    item(key = "empty") { TvEmpty(stringResource(MR.strings.information_no_recent_manga)) }
                }
                items(rows, key = { it.key }) { row ->
                    TvRow(
                        row = row,
                        onFocus = { last = it.key },
                        restore = focused?.key,
                        restoreFocus = focus,
                    )
                }
            }
        }
    }
}
