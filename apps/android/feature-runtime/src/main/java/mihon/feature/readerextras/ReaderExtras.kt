package mihon.feature.readerextras

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.material3.RadioButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.input.ImeAction
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import eu.kanade.presentation.components.AppBar
import eu.kanade.tachiyomi.ui.reader.ReaderViewModel
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.delay
import mihon.feature.habits.PlanNudgeSheet
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.BookmarkAdd
import mihon.icons.materialsymbols.rounded.Schedule
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.LabeledCheckbox
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.components.YorinTextField
import kotlin.time.Clock
import kotlin.time.Duration
import kotlin.time.Duration.Companion.minutes

/** The reader's top bar overflow entries for these extras. */
@Composable
fun readerExtrasActions(
    viewModel: ReaderExtrasViewModel,
    state: ReaderViewModel.State,
): List<AppBar.AppBarAction> {
    val manga = state.manga ?: return emptyList()
    val chapter = state.currentChapter?.chapter ?: return emptyList()
    val timer by viewModel.sleepTimer.collectAsStateWithLifecycle()
    return listOf(
        AppBar.OverflowAction(
            title = stringResource(MR.strings.page_bookmark_add),
            icon = MaterialSymbols.Rounded.BookmarkAdd,
            onClick = { viewModel.showBookmark(manga, chapter, (state.currentPage - 1).coerceAtLeast(0)) },
        ),
        AppBar.OverflowAction(
            title = if (timer == null) {
                stringResource(MR.strings.sleep_timer)
            } else {
                stringResource(MR.strings.sleep_timer_on)
            },
            icon = MaterialSymbols.Rounded.Schedule,
            onClick = { viewModel.showSleepTimer(chapter.id) },
        ),
    )
}

/** Runs the sleep timer, makes the queue offer and shows the extras' dialogs. */
@Composable
fun ReaderExtrasHost(
    viewModel: ReaderExtrasViewModel,
    state: ReaderViewModel.State,
    onClose: () -> Unit,
    onOpenOffer: (QueueOffer) -> Unit,
) {
    val context = LocalContext.current
    val timer by viewModel.sleepTimer.collectAsStateWithLifecycle()
    val dialog by viewModel.dialog.collectAsStateWithLifecycle()
    val offer by viewModel.queueOffer.collectAsStateWithLifecycle()
    val nudge by viewModel.nudge.collectAsStateWithLifecycle()
    val currentChapterId = state.currentChapter?.chapter?.id

    LaunchedEffect(timer, currentChapterId) {
        when (val current = timer) {
            null -> return@LaunchedEffect
            is SleepTimer.AfterChapter -> if (currentChapterId == null || currentChapterId == current.chapterId) {
                return@LaunchedEffect
            }
            is SleepTimer.At -> delay(current.time - Clock.System.now())
        }
        context.toast(MR.strings.sleep_timer_closed)
        onClose()
    }

    val manga = state.manga
    val atEnd = state.totalPages > 0 && state.currentPage == state.totalPages &&
        state.viewerChapters?.nextChapter == null
    LaunchedEffect(atEnd, currentChapterId) {
        if (atEnd && manga != null && currentChapterId != null) viewModel.onReachedEnd(manga, currentChapterId)
    }

    when (val current = dialog) {
        is ReaderExtrasViewModel.Dialog.Bookmark -> PageBookmarkDialog(
            dialog = current,
            onSave = { viewModel.saveBookmark(current, it) },
            onRemove = current.existing?.let { { viewModel.removeBookmark(it) } },
            onDismiss = viewModel::dismissDialog,
        )
        is ReaderExtrasViewModel.Dialog.Sleep -> SleepTimerDialog(
            dialog = current,
            onSet = viewModel::setSleepTimer,
            onDismiss = viewModel::dismissDialog,
        )
        null -> {}
    }

    nudge?.let { current ->
        PlanNudgeSheet(
            nudge = current,
            onNext = { next ->
                viewModel.dismissNudge()
                onOpenOffer(QueueOffer(next.manga, next.next))
            },
            onKeepReading = viewModel::dismissNudge,
        )
    }

    offer?.let { current ->
        AlertDialog(
            onDismissRequest = viewModel::dismissQueueOffer,
            modifier = Modifier.tvFocusOnEnter(),
            title = { Text(stringResource(MR.strings.binge_queue_next)) },
            text = { Text(stringResource(MR.strings.binge_queue_next_body, current.manga.title)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        viewModel.dismissQueueOffer()
                        onOpenOffer(current)
                    },
                ) {
                    Text(
                        stringResource(
                            if (current.chapter !=
                                null
                            ) {
                                MR.strings.action_resume
                            } else {
                                MR.strings.binge_queue_open
                            },
                        ),
                    )
                }
            },
            dismissButton = {
                TextButton(onClick = viewModel::dismissQueueOffer) { Text(stringResource(MR.strings.action_not_now)) }
            },
        )
    }
}

@Composable
private fun PageBookmarkDialog(
    dialog: ReaderExtrasViewModel.Dialog.Bookmark,
    onSave: (String) -> Unit,
    onRemove: (() -> Unit)?,
    onDismiss: () -> Unit,
) {
    var note by rememberSaveable { mutableStateOf(dialog.existing?.note.orEmpty()) }
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(MR.strings.page_bookmark_title, dialog.page + 1)) },
        text = {
            YorinTextField(
                value = note,
                onValueChange = { note = it },
                singleLine = false,
                imeAction = ImeAction.Default,
                label = stringResource(MR.strings.page_bookmark_note),
                modifier = Modifier.fillMaxWidth(),
            )
        },
        confirmButton = {
            TextButton(onClick = { onSave(note) }, modifier = tvInitialFocus()) {
                Text(stringResource(MR.strings.action_save))
            }
        },
        dismissButton = {
            if (onRemove != null) {
                TextButton(onClick = onRemove) { Text(stringResource(MR.strings.action_remove)) }
            } else {
                TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) }
            }
        },
    )
}

private val SLEEP_DURATIONS = listOf(15.minutes, 30.minutes, 60.minutes)

@Composable
private fun SleepTimerDialog(
    dialog: ReaderExtrasViewModel.Dialog.Sleep,
    onSet: (SleepTimer?) -> Unit,
    onDismiss: () -> Unit,
) {
    var afterChapter by remember { mutableStateOf(dialog.current is SleepTimer.AfterChapter) }
    var duration by remember { mutableStateOf<Duration?>(null) }
    AlertDialog(
        onDismissRequest = onDismiss,
        modifier = Modifier.tvFocusOnEnter(),
        title = { Text(stringResource(MR.strings.sleep_timer)) },
        text = {
            Column {
                (dialog.current as? SleepTimer.At)?.let { at ->
                    val left = (at.time - Clock.System.now()).inWholeMinutes.coerceAtLeast(1)
                    Text(stringResource(MR.strings.sleep_timer_left, left))
                }
                LabeledCheckbox(
                    label = stringResource(MR.strings.sleep_timer_after_chapter),
                    checked = afterChapter,
                    onCheckedChange = {
                        afterChapter = it
                        if (it) duration = null
                    },
                )
                SLEEP_DURATIONS.forEach { option ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        RadioButton(
                            selected = duration == option,
                            onClick = {
                                duration = option
                                afterChapter = false
                            },
                        )
                        Text(stringResource(MR.strings.sleep_timer_minutes, option.inWholeMinutes))
                    }
                }
            }
        },
        confirmButton = {
            TextButton(
                enabled = afterChapter || duration != null,
                onClick = {
                    val timer = if (afterChapter) {
                        SleepTimer.AfterChapter(dialog.chapterId)
                    } else {
                        duration?.let { SleepTimer.At(Clock.System.now() + it) }
                    }
                    onSet(timer)
                },
            ) { Text(stringResource(MR.strings.action_start)) }
        },
        dismissButton = {
            if (dialog.current != null) {
                TextButton(onClick = { onSet(null) }) { Text(stringResource(MR.strings.sleep_timer_off)) }
            } else {
                TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) }
            }
        },
    )
}
