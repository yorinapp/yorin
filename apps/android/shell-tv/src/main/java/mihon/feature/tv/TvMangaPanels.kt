package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.SnackbarHostState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.core.text.HtmlCompat
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.ClickableSurfaceDefaults
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Surface
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.Navigator
import coil3.compose.AsyncImage
import dev.icerock.moko.resources.StringResource
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.NavigatorAdaptiveSheet
import eu.kanade.tachiyomi.ui.category.CategoryScreen
import eu.kanade.tachiyomi.ui.manga.MangaViewModel
import eu.kanade.tachiyomi.ui.manga.track.TrackInfoDialogHomeScreen
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.datetime.TimeZone
import kotlinx.datetime.daysUntil
import mihon.feature.common.utils.getLabel
import mihon.feature.migration.dialog.MigrateDialogViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import tachiyomi.core.common.preference.CheckboxState
import tachiyomi.core.common.preference.TriState
import tachiyomi.domain.manga.interactor.FetchInterval
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvUtilityHostScreen
import kotlin.math.absoluteValue
import kotlin.time.Clock

/** The chapter sort modes, in the phone's order. */
internal val TvChapterSortModes: List<Pair<Long, StringResource>> = listOf(
    Manga.CHAPTER_SORTING_SOURCE to MR.strings.sort_by_source,
    Manga.CHAPTER_SORTING_NUMBER to MR.strings.sort_by_number,
    Manga.CHAPTER_SORTING_UPLOAD_DATE to MR.strings.sort_by_upload_date,
    Manga.CHAPTER_SORTING_ALPHABET to MR.strings.action_sort_alpha,
)

internal fun TriState.toToggleState() = when (this) {
    TriState.DISABLED -> TvToggleState.Off
    TriState.ENABLED_IS -> TvToggleState.On
    TriState.ENABLED_NOT -> TvToggleState.Excluded
}

/**
 * The page's snackbars on TV: one asking something (it has an action) opens as a panel the remote can answer and
 * waits for it; the others show as usual.
 */
@Composable
internal fun TvSnackbarPrompt(hostState: SnackbarHostState, modifier: Modifier = Modifier) {
    val data = hostState.currentSnackbarData ?: return
    val action = data.visuals.actionLabel
    if (action == null) {
        SnackbarHost(hostState, modifier)
        return
    }
    key(data) {
        TvChoicePanel(
            title = data.visuals.message,
            choices = listOf("action" to action, "dismiss" to stringResource(MR.strings.action_cancel)),
            current = null,
            onDismissRequest = data::dismiss,
        ) { choice ->
            if (choice == "action") data.performAction() else data.dismiss()
        }
    }
}

/** The view model's dialogs as TV panels. */
@Composable
internal fun TvMangaDialogs(
    viewModel: MangaViewModel,
    state: MangaViewModel.State.Success,
    navigator: Navigator,
) {
    val manga = state.manga
    var duplicate by remember { mutableStateOf<Manga?>(null) }
    when (val dialog = state.dialog) {
        MangaViewModel.Dialog.RemoveFromLibrary -> TvChoicePanel(
            title = stringResource(MR.strings.remove_manga, manga.title),
            choices = listOf(
                "remove" to stringResource(MR.strings.action_remove),
                "cancel" to stringResource(MR.strings.action_cancel),
            ),
            current = null,
            onDismissRequest = viewModel::dismissDialog,
        ) { choice ->
            viewModel.dismissDialog()
            if (choice == "remove") viewModel.toggleFavorite()
        }
        is MangaViewModel.Dialog.DuplicateManga -> {
            val picked = duplicate
            if (picked == null) {
                TvDuplicatesPanel(
                    dialog = dialog,
                    onPick = { duplicate = it },
                    onAddAnyway = {
                        viewModel.dismissDialog()
                        viewModel.toggleFavorite(onRemoved = {}, checkDuplicate = false)
                    },
                    onDismissRequest = viewModel::dismissDialog,
                )
            } else {
                TvChoicePanel(
                    title = picked.title,
                    choices = listOf(
                        "open" to stringResource(MR.strings.action_show_manga),
                        "migrate" to stringResource(MR.strings.migrate),
                    ),
                    current = null,
                    onDismissRequest = { duplicate = null },
                ) { choice ->
                    duplicate = null
                    if (choice == "open") {
                        viewModel.dismissDialog()
                        navigator.push(TvMangaDetailScreen(picked.id))
                    } else {
                        viewModel.showMigrateDialog(picked)
                    }
                }
            }
        }
        is MangaViewModel.Dialog.Migrate -> TvMigratePanel(
            current = dialog.current,
            target = dialog.target,
            onShowTitle = {
                viewModel.dismissDialog()
                navigator.push(TvMangaDetailScreen(dialog.current.id))
            },
            onDismissRequest = viewModel::dismissDialog,
        )
        is MangaViewModel.Dialog.ChangeCategory -> TvCategoriesPanel(
            dialog = dialog,
            onDismissRequest = viewModel::dismissDialog,
            onEditCategories = {
                viewModel.dismissDialog()
                navigator.push(TvUtilityHostScreen(CategoryScreen()))
            },
            onConfirm = { ids ->
                viewModel.dismissDialog()
                viewModel.moveMangaToCategoriesAndAddToLibrary(dialog.manga, ids)
            },
        )
        is MangaViewModel.Dialog.DeleteChapters -> TvChoicePanel(
            title = stringResource(MR.strings.confirm_delete_chapters),
            choices = listOf(
                "delete" to stringResource(MR.strings.action_delete),
                "cancel" to stringResource(MR.strings.action_cancel),
            ),
            current = null,
            onDismissRequest = viewModel::dismissDialog,
        ) { choice ->
            viewModel.dismissDialog()
            if (choice == "delete") viewModel.deleteChapters(dialog.chapters)
        }
        is MangaViewModel.Dialog.SetFetchInterval -> TvIntervalPanel(
            manga = dialog.manga,
            onDismissRequest = viewModel::dismissDialog,
            onPick = { days ->
                viewModel.dismissDialog()
                viewModel.setFetchInterval(dialog.manga, days)
            },
        )
        // The phone's tracking sheet: its rows and menus take the remote, and AdaptiveSheet moves focus into it.
        MangaViewModel.Dialog.TrackSheet -> NavigatorAdaptiveSheet(
            screen = TrackInfoDialogHomeScreen(
                mangaId = manga.id,
                mangaTitle = manga.title,
                sourceId = state.source.id,
            ),
            enableSwipeDismiss = { it.lastItem is TrackInfoDialogHomeScreen },
            onDismissRequest = viewModel::dismissDialog,
        )
        MangaViewModel.Dialog.FullCover -> TvCoverView(manga, viewModel::dismissDialog)
        MangaViewModel.Dialog.SettingsSheet, null -> Unit
    }
}

@Composable
private fun TvDuplicatesPanel(
    dialog: MangaViewModel.Dialog.DuplicateManga,
    onPick: (Manga) -> Unit,
    onAddAnyway: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    TvSidePanel(
        title = stringResource(MR.strings.possible_duplicates_title),
        onDismissRequest = onDismissRequest,
    ) { first ->
        item(key = "summary") {
            Text(
                stringResource(MR.strings.possible_duplicates_summary),
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            )
        }
        items(dialog.duplicates, key = { it.manga.id }) { duplicate ->
            val count = duplicate.chapterCount.toInt()
            TvPanelRow(
                label = duplicate.manga.title,
                selected = false,
                onClick = { onPick(duplicate.manga) },
                modifier = if (duplicate == dialog.duplicates.first()) Modifier.focusRequester(first) else Modifier,
                supporting = pluralStringResource(MR.plurals.manga_num_chapters, count, count),
            )
        }
        item(key = "add") {
            TvPanelRow(label = stringResource(MR.strings.action_add_anyway), selected = false, onClick = onAddAnyway)
        }
        item(key = "cancel") {
            TvPanelRow(label = stringResource(MR.strings.action_cancel), selected = false, onClick = onDismissRequest)
        }
    }
}

/** The phone's migrate dialog as a panel: what to bring over, then show the entry, copy or migrate. */
@Composable
internal fun TvMigratePanel(
    current: Manga,
    target: Manga,
    onShowTitle: () -> Unit,
    onDismissRequest: () -> Unit,
    onComplete: () -> Unit = onDismissRequest,
) {
    val viewModel = metroViewModel<MigrateDialogViewModel>()
    LaunchedEffect(current, target) {
        viewModel.init(current, target)
    }
    val state by viewModel.state.collectAsStateWithLifecycle()
    val scope = rememberCoroutineScope()
    if (state.isMigrated) return
    val migrate = { replace: Boolean ->
        if (!state.isMigrating) {
            scope.launch(Dispatchers.IO) {
                viewModel.migrateManga(replace)
                withContext(Dispatchers.Main) { onComplete() }
            }
        }
    }
    TvTogglePanel(
        title = stringResource(
            if (state.isMigrating) MR.strings.loading else MR.strings.migration_dialog_what_to_include,
        ),
        toggles = state.applicableFlags.map { flag ->
            TvToggle(
                key = flag.name,
                label = stringResource(flag.getLabel()),
                state = if (flag in state.selectedFlags) TvToggleState.On else TvToggleState.Off,
                onClick = { viewModel.toggleSelection(flag) },
            )
        },
        onDismissRequest = onDismissRequest,
        actions = listOf(
            stringResource(MR.strings.action_show_manga) to onShowTitle,
            stringResource(MR.strings.copy) to { migrate(false) },
            stringResource(MR.strings.migrate) to { migrate(true) },
        ),
    )
}

/** Categories as a multi-select, seeded with the entry's current ones; none means the default category. */
@Composable
private fun TvCategoriesPanel(
    dialog: MangaViewModel.Dialog.ChangeCategory,
    onDismissRequest: () -> Unit,
    onEditCategories: () -> Unit,
    onConfirm: (List<Long>) -> Unit,
) {
    var selected by remember(dialog) {
        mutableStateOf(dialog.initialSelection.filter { it is CheckboxState.State.Checked }.map { it.value.id }.toSet())
    }
    TvTogglePanel(
        title = stringResource(
            if (dialog.manga.favorite) MR.strings.action_move_category else MR.strings.add_to_library,
        ),
        toggles = dialog.initialSelection.map { checkbox ->
            val id = checkbox.value.id
            TvToggle(
                key = id.toString(),
                label = checkbox.value.name,
                state = if (id in selected) TvToggleState.On else TvToggleState.Off,
                onClick = { selected = if (id in selected) selected - id else selected + id },
            )
        },
        onDismissRequest = onDismissRequest,
        actions = buildList {
            // With no categories, the phone offers only Edit too.
            if (dialog.initialSelection.isNotEmpty()) {
                add(stringResource(MR.strings.action_ok) to { onConfirm(selected.toList()) })
            }
            add(stringResource(MR.strings.action_edit_categories) to onEditCategories)
        },
    )
}

/** The phone's smart update dialog: when the next update is expected, and a custom interval in days. */
@Composable
private fun TvIntervalPanel(manga: Manga, onDismissRequest: () -> Unit, onPick: (Int) -> Unit) {
    val interval = manga.fetchInterval
    val current = if (interval < 0) -interval else 0
    val nextUpdateDays = remember(manga.expectedNextUpdate) {
        manga.expectedNextUpdate?.let {
            Clock.System.now().daysUntil(it, TimeZone.currentSystemDefault()).coerceAtLeast(0)
        }
    }
    val info = if (nextUpdateDays != null && interval >= 0) {
        stringResource(
            MR.strings.manga_interval_expected_update,
            pluralStringResource(MR.plurals.day, count = nextUpdateDays, nextUpdateDays),
            pluralStringResource(MR.plurals.day, count = interval.absoluteValue, interval.absoluteValue),
        )
    } else {
        stringResource(MR.strings.manga_interval_expected_update_null)
    }
    TvSidePanel(
        title = stringResource(MR.strings.pref_library_update_smart_update),
        onDismissRequest = onDismissRequest,
    ) { first ->
        item(key = "info") {
            Text(
                "$info\n\n${stringResource(MR.strings.manga_interval_custom_amount)}",
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
            )
        }
        items((0..FetchInterval.MAX_INTERVAL).toList(), key = { it }) { days ->
            TvPanelRow(
                label = if (days == 0) {
                    stringResource(MR.strings.label_default)
                } else {
                    pluralStringResource(MR.plurals.day, count = days, days)
                },
                selected = days == current,
                onClick = { onPick(days) },
                modifier = if (days == current) Modifier.focusRequester(first) else Modifier,
                trailing = if (days == current) MaterialSymbols.Rounded.Check else null,
            )
        }
    }
}

/** The cover over the whole screen; OK or Back closes it. */
@Composable
private fun TvCoverView(manga: Manga, onDismissRequest: () -> Unit) {
    val cover = remember(manga.id, manga.thumbnailUrl, manga.coverLastModified) { manga.asMangaCover() }
    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        Box(
            Modifier
                .fillMaxSize()
                .background(Color.Black)
                .then(tvInitialFocus())
                .clickable(interactionSource = null, indication = null, onClick = onDismissRequest),
            contentAlignment = Alignment.Center,
        ) {
            AsyncImage(
                model = cover,
                contentDescription = null,
                contentScale = ContentScale.Fit,
                modifier = Modifier.fillMaxSize().padding(YorinFocusTokens.SafeVertical),
            )
        }
    }
}

private val descriptionTag = Regex("""</?[a-zA-Z][\w:-]*(?:\s+[^>]*)?/?>""")

@Composable
internal fun TvDescription(title: String, description: String, notes: String = "", maxLines: Int = 4) {
    val paragraphs = remember(description) {
        val html = if (descriptionTag.containsMatchIn(description)) {
            description
        } else {
            description.lineSequence().joinToString("<br>") { it.replace("<", "&lt;") }
        }
        HtmlCompat.fromHtml(html, HtmlCompat.FROM_HTML_MODE_LEGACY).toString()
            .lines()
            .map { it.replace(Regex("\\s+"), " ").trim() }
            .filter { it.isNotEmpty() }
    }
    val preview = if (paragraphs.isEmpty()) {
        if (notes.isBlank()) return
        stringResource(MR.strings.action_notes)
    } else {
        remember(paragraphs) { paragraphs.joinToString(" ") }
    }

    var overflow by remember(preview) { mutableStateOf(false) }
    var expanded by remember(title, description) { mutableStateOf(false) }
    val restingColor = MaterialTheme.colorScheme.onSurface.copy(alpha = 0.85f)
    val content: @Composable (Color) -> Unit = { color ->
        Text(
            text = preview,
            color = color,
            style = MaterialTheme.typography.bodyMedium,
            maxLines = maxLines,
            overflow = TextOverflow.Ellipsis,
            onTextLayout = { overflow = it.hasVisualOverflow },
            modifier = Modifier.padding(horizontal = 10.dp, vertical = 6.dp),
        )
    }
    val modifier = Modifier.padding(top = 8.dp).offset(x = (-10).dp)
    if (overflow || notes.isNotBlank()) {
        Surface(
            onClick = { expanded = true },
            modifier = modifier,
            shape = ClickableSurfaceDefaults.shape(RoundedCornerShape(10.dp)),
            colors = ClickableSurfaceDefaults.colors(
                containerColor = Color.Transparent,
                contentColor = restingColor,
                focusedContainerColor = MaterialTheme.colorScheme.onSurface,
                focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
            ),
            scale = ClickableSurfaceDefaults.scale(focusedScale = 1f),
        ) { content(LocalContentColor.current) }
    } else {
        Box(modifier) { content(restingColor) }
    }
    if (!expanded) return
    TvSidePanel(title = title, onDismissRequest = { expanded = false }, pageWithDpad = true) {
        items(paragraphs) { paragraph -> TvTextBlock(paragraph) }
        if (notes.isNotBlank()) {
            item(key = "notes-header") {
                Text(
                    stringResource(MR.strings.action_notes),
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 12.dp, top = 16.dp),
                )
            }
            item(key = "notes") {
                TvTextBlock(notes)
            }
        }
    }
}

@Composable
private fun TvTextBlock(text: String) {
    Text(text = text, style = MaterialTheme.typography.bodyLarge, modifier = Modifier.padding(12.dp))
}
