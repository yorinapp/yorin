package mihon.feature.account.continueon

import android.text.format.DateUtils
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import mihon.feature.tv.TvChoicePanel
import mihon.feature.tv.TvFindElsewhereScreen
import mihon.feature.tv.TvItem
import mihon.feature.tv.TvRowData
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.account.NowPlayingRecord
import yorin.shell.tv.TvUtilityHostScreen

private const val INSTALL = "install"
private const val FIND = "find"

/**
 * TV Home's first row, "Continue on" (`docs/design/continue-on/TvHome.dc.html`): one wide card per other device that is
 * playing or reading something. Select continues here at its position; long-press hides the card. A manga whose
 * source is missing asks through [onMissing].
 */
@Composable
fun rememberTvContinueOnRow(onMissing: (MissingSource) -> Unit): TvRowData? {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val center = remember { context.appGraph.continueOn }
    val items by center.items.collectAsStateWithLifecycle()
    if (items.isEmpty()) return null

    val playing = items.any { it.card.isPlaying }
    val now by produceState(center.now(), playing, items) {
        while (true) {
            value = center.now()
            delay(if (playing) 1_000 else 30_000)
        }
    }
    val cards = items.map { item ->
        val record = item.record
        val position = item.card.position(now)
        val device = item.deviceLabel()
        val media = record.kind == NowPlayingRecord.Kind.MEDIA
        val clock = ContinueOnFormat.clock(position)
        TvItem(
            key = "continue-on:${item.id}",
            title = record.title.orEmpty(),
            image = record.cover,
            meta = when {
                !media -> detailLine(record, position)
                item.card.isPlaying -> detailLine(record, position)
                else -> listOf(
                    record.unitLabel.orEmpty(),
                    stringResource(MR.strings.continue_on_continue_from, clock),
                ).filter { it.isNotBlank() }.joinToString(" · ")
            },
            progress = ContinueOnFormat.fraction(record, position),
            badge = if (item.card.isPlaying) {
                stringResource(MR.strings.continue_on_badge_playing, device)
            } else {
                stringResource(MR.strings.continue_on_badge_paused, device)
            },
            badgePlaying = item.card.isPlaying,
            onLongClick = { center.dismiss(item) },
            onClick = {
                scope.launch {
                    ContinueOnOpener.open(context, navigator, item, item.card.position(center.now()))
                        ?.let(onMissing)
                }
            },
        )
    }
    return TvRowData(
        key = "continue-on",
        title = stringResource(MR.strings.continue_on_title),
        items = cards,
        wide = true,
        subtitle = stringResource(MR.strings.continue_on_subtitle),
    )
}

/** The missing-source choices on TV: install, find on another source, not now. */
@Composable
fun TvMissingSourcePanel(source: MissingSource, onDismiss: () -> Unit) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val name = source.sourceName.ifBlank { stringResource(MR.strings.continue_on_missing_this_source) }
    TvChoicePanel(
        title = stringResource(MR.strings.continue_on_missing_title, name),
        choices = listOf(
            INSTALL to stringResource(MR.strings.continue_on_missing_install, name),
            FIND to stringResource(MR.strings.continue_on_missing_find),
        ),
        current = null,
        onDismissRequest = onDismiss,
        onPick = { key ->
            when (key) {
                INSTALL -> {
                    onDismiss()
                    val root = SourcesScreen(SourceKind.MANGA, query = source.sourceName.trim())
                    navigator.push(TvUtilityHostScreen(root))
                }
                FIND -> scope.launch {
                    val id = ContinueOnOpener.migrationId(context, source)
                    navigator.push(TvFindElsewhereScreen(source.title, id))
                    onDismiss()
                }
            }
        },
    )
}

/**
 * The newest other-device record for the title with [itemKey] that this device hasn't already continued past, for the
 * title page's "Continue from 23:41 · iPhone". Null while there is none.
 */
@Composable
fun rememberContinueOnHint(itemKey: String?): ContinueOnItem? {
    val context = LocalContext.current
    val center = remember { context.appGraph.continueOn }
    val revision by center.revision.collectAsStateWithLifecycle()
    return produceState<ContinueOnItem?>(null, itemKey, revision) {
        value = itemKey?.let { center.hint(it) }
    }.value
}

/** "S1 E4 · paused on iPhone 3 min ago", the line under the title page's buttons. */
@Composable
fun continueOnHintCaption(item: ContinueOnItem, now: Long): String {
    val device = item.deviceLabel()
    val label = item.record.unitLabel.orEmpty()
    return if (item.card.isPlaying) {
        stringResource(MR.strings.continue_on_hint_caption_playing, label, device)
    } else {
        stringResource(
            MR.strings.continue_on_hint_caption,
            label,
            device,
            DateUtils.getRelativeTimeSpanString(item.record.at, now, DateUtils.MINUTE_IN_MILLIS).toString(),
        )
    }.trim()
}
