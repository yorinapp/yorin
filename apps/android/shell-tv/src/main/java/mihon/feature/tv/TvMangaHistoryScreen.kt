package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalLocale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.presentation.components.relativeDateText
import eu.kanade.presentation.history.HistoryUiModel
import eu.kanade.presentation.util.Screen
import eu.kanade.presentation.util.rememberIs24HourSystem
import eu.kanade.tachiyomi.ui.history.HistoryViewModel
import eu.kanade.tachiyomi.util.lang.toTimestampString
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.DeleteSweep
import tachiyomi.domain.history.model.HistoryWithRelations
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvMenuKey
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
        // Back from a title's page, focus returns to the row that opened it.
        var last by rememberSaveable { mutableStateOf<Long?>(null) }
        val focus = remember { FocusRequester() }
        val clear = remember { FocusRequester() }
        val list = state.list
        val entries = list.orEmpty().filterIsInstance<HistoryUiModel.Item>().map { it.item }
        val target = last?.takeIf { id -> entries.any { it.id == id } } ?: entries.firstOrNull()?.id
        LaunchedEffect(list != null) {
            if (list == null) return@LaunchedEffect
            withFrameNanos {}
            if (!runCatching { focus.requestFocus() }.getOrDefault(false)) runCatching { clear.requestFocus() }
        }

        TvTheme {
            Box(Modifier.fillMaxSize().background(TvBackground).tvKeepFocus(focus, clear)) {
                LazyColumn(
                    modifier = Modifier.fillMaxSize().focusGroup(),
                    contentPadding = PaddingValues(
                        start = YorinFocusTokens.SafeHorizontal,
                        end = YorinFocusTokens.SafeHorizontal,
                        top = YorinFocusTokens.SafeVertical,
                        bottom = YorinFocusTokens.SafeVertical,
                    ),
                    verticalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    item(key = "title") {
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Text(
                                stringResource(MR.strings.history),
                                style = MaterialTheme.typography.headlineSmall,
                                modifier = Modifier.padding(end = 24.dp),
                            )
                            TvButton(
                                stringResource(MR.strings.pref_clear_history),
                                MaterialSymbols.Rounded.DeleteSweep,
                                onClick = { clearing = true },
                                modifier = Modifier.focusRequester(clear),
                            )
                        }
                    }
                    if (list != null && entries.isEmpty()) {
                        item(key = "empty") { TvEmpty(stringResource(MR.strings.information_no_recent_manga)) }
                    }
                    items(
                        list.orEmpty(),
                        key = {
                            when (it) {
                                is HistoryUiModel.Header -> "header:${it.date}"
                                is HistoryUiModel.Item -> "item:${it.item.id}"
                            }
                        },
                    ) { model ->
                        when (model) {
                            is HistoryUiModel.Header -> Text(
                                relativeDateText(model.date),
                                style = MaterialTheme.typography.titleMedium,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(top = 18.dp, bottom = 4.dp),
                            )
                            is HistoryUiModel.Item -> {
                                val history = model.item
                                val readAt = history.readAt?.toTimestampString(timeFormatter).orEmpty()
                                HistoryRow(
                                    history = history,
                                    subtitle = context.chapterLabel(history)?.let { "$it · $readAt" } ?: readAt,
                                    onClick = { resume(history.mangaId, history.chapterId) },
                                    onActions = { acting = history },
                                    modifier = Modifier
                                        .onFocusChanged { if (it.isFocused) last = history.id }
                                        .then(if (history.id == target) Modifier.focusRequester(focus) else Modifier),
                                )
                            }
                        }
                    }
                }
            }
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
private fun HistoryRow(
    history: HistoryWithRelations,
    subtitle: String,
    onClick: () -> Unit,
    onActions: () -> Unit,
    modifier: Modifier = Modifier,
) {
    ListItem(
        selected = false,
        onClick = onClick,
        onLongClick = onActions,
        modifier = modifier.fillMaxWidth().tvMenuKey(onActions),
        leadingContent = {
            AsyncImage(
                model = history.coverData,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.size(48.dp, 72.dp).clip(RoundedCornerShape(6.dp)),
            )
        },
        headlineContent = {
            Text(
                history.title,
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        },
        supportingContent = { Text(subtitle, maxLines = 1) },
        colors = ListItemDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    )
}
