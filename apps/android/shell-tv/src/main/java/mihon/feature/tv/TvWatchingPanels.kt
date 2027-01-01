package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Text
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import mihon.feature.media.tracking.SyncState
import mihon.feature.media.tracking.TrackRow
import mihon.feature.media.tracking.TrackerScope
import mihon.feature.media.tracking.TrackingTexts
import mihon.feature.media.tracking.TvEpisodeCode
import mihon.feature.media.ui.detail.EpisodeRow
import mihon.feature.media.ui.detail.MediaDetailViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import shiori.domain.media.model.MediaKind
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

@Composable
internal fun TvEpisodeOptionsPanel(
    title: String,
    row: EpisodeRow,
    actions: TvTitleActions,
    onDismissRequest: () -> Unit,
) {
    TvEpisodeMenuShowcase(
        title = title,
        row = row,
        actions = actions,
        onDismissRequest = onDismissRequest,
    )
}

@Composable
internal fun TvEpisodeMenuShowcase(
    title: String,
    row: EpisodeRow,
    actions: TvTitleActions = TvTitleActions(),
    onDismissRequest: () -> Unit = {},
) {
    fun select(action: () -> Unit) {
        onDismissRequest()
        action()
    }
    TvSidePanel(
        eyebrow = "$title · ${episodeCaption(row)}",
        title = stringResource(MR.strings.tvui_episode_options),
        footerHint = stringResource(MR.strings.tvui_panel_episode_hint),
        onDismissRequest = onDismissRequest,
    ) { first ->
        item {
            TvPanelRow(
                label = stringResource(MR.strings.media_play),
                supporting = row.timeLeft() ?: row.durationLabel(),
                selected = false,
                leadingIcon = MaterialSymbols.RoundedFilled.PlayArrow,
                modifier = Modifier.focusRequester(first),
                onClick = { select { actions.onPlay(row) } },
            )
        }
        actions.onSetWatched?.let { setWatched ->
            item {
                TvPanelRow(
                    label = stringResource(
                        if (row.seen) MR.strings.tvui_mark_unwatched else MR.strings.tvui_mark_watched,
                    ),
                    selected = false,
                    leadingIcon = MaterialSymbols.Rounded.Check,
                    onClick = { select { setWatched(row, !row.seen) } },
                )
            }
        }
        actions.onMarkPrevious?.let { markPrevious ->
            item {
                TvPanelRow(
                    label = stringResource(MR.strings.media_mark_previous_watched),
                    selected = false,
                    leadingIcon = MaterialSymbols.Rounded.Check,
                    onClick = { select { markPrevious(row) } },
                )
            }
        }
        actions.onDownload?.takeIf { actions.canDownload(row) }?.let { download ->
            item {
                TvPanelRow(
                    label = stringResource(MR.strings.action_download),
                    selected = false,
                    leadingIcon = MaterialSymbols.Rounded.Download,
                    onClick = { select { download(row) } },
                )
            }
        }
        item {
            TvPanelRow(
                label = stringResource(MR.strings.tvui_pick_source),
                selected = false,
                leadingIcon = MaterialSymbols.Rounded.Hub,
                onClick = { select { actions.onSources(row) } },
            )
        }
    }
}

internal class TvWatchStream(
    val source: String,
    val server: String,
    val description: String,
    val quality: String,
    val onPick: () -> Unit = {},
)

@Composable
internal fun TvWhereToWatchShowcase(
    eyebrow: String,
    streams: List<TvWatchStream>,
    filters: List<TvTitleTab> = emptyList(),
    onDismissRequest: () -> Unit = {},
) {
    TvSidePanel(
        eyebrow = eyebrow,
        title = stringResource(MR.strings.tvui_where_to_watch),
        onDismissRequest = onDismissRequest,
        footerHint = stringResource(MR.strings.tvui_panel_where_to_watch_hint),
        headerExtra = if (filters.isEmpty()) {
            null
        } else {
            {
                Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                    filters.forEach {
                        TvFilterPill(it.label, it.selected, it.select, useAccentWhenSelected = true)
                    }
                }
            }
        },
    ) { first ->
        streams.groupBy { it.source }.forEach { (source, servers) ->
            item {
                Text(source, style = TvType.Caption, color = TvPalette.TextSecondary)
            }
            itemsIndexed(servers) { index, stream ->
                TvPanelRow(
                    label = stream.server,
                    supporting = stream.description,
                    badge = stream.quality,
                    selected = false,
                    modifier = if (index == 0 && stream === streams.first()) {
                        Modifier.focusRequester(first)
                    } else {
                        Modifier
                    },
                    onClick = stream.onPick,
                )
            }
        }
    }
}

@Composable
internal fun TvMediaTrackingPanel(
    title: String,
    state: MediaDetailViewModel.State,
    viewModel: MediaDetailViewModel,
    onManage: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    var statusFor by remember { mutableStateOf<TrackRow?>(null) }
    TvTrackingPanel(
        title = title,
        tracks = state.tracks,
        onStatus = { statusFor = it },
        onProgress = viewModel::setTrackProgress,
        onScore = viewModel::setPersonalScore,
        onManage = onManage,
        onDismissRequest = onDismissRequest,
    )
    statusFor?.let { row ->
        TvChoicePanel(
            title = stringResource(MR.strings.tvui_tracking_status),
            choices = AnimeStatus.entries.map { it.name to stringResource(TrackingTexts.status(it)) },
            current = row.status?.name,
            onDismissRequest = { statusFor = null },
        ) { status ->
            statusFor = null
            viewModel.setTrackStatus(row, AnimeStatus.valueOf(status))
        }
    }
}

@Composable
internal fun TvTrackingShowcase(title: String, tracks: List<TrackRow>) {
    TvTrackingPanel(title, tracks, {}, { _, _ -> }, {}, {}, {})
}

@Composable
private fun TvTrackingPanel(
    title: String,
    tracks: List<TrackRow>,
    onStatus: (TrackRow) -> Unit,
    onProgress: (TrackRow, Int) -> Unit,
    onScore: (Int?) -> Unit,
    onManage: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    TvSidePanel(
        eyebrow = title,
        title = stringResource(MR.strings.tvui_tracking_panel_title),
        footerHint = stringResource(MR.strings.tvui_tracking_hint),
        onDismissRequest = onDismissRequest,
    ) { first ->
        itemsIndexed(tracks, key = { _, it -> it.track.trackerId }) { index, row ->
            val track = row.track
            val names = TrackerScope.trackerIds(row.kind).zip(TrackerScope.names(row.kind)).toMap()
            val name = row.api?.name ?: names[track.trackerId] ?: track.title
            val sync = when (row.meta.state) {
                SyncState.SYNCED -> MR.strings.media_track_state_synced
                SyncState.SYNCING -> MR.strings.media_track_state_syncing
                SyncState.QUEUED -> MR.strings.media_track_state_queued
                SyncState.FAILED -> MR.strings.media_track_state_failed
            }
            val score = track.score.toInt()
            var focused by remember { mutableStateOf(false) }
            Column(
                Modifier.fillMaxWidth()
                    .onFocusChanged { focused = it.hasFocus }
                    .focusGroup()
                    .tvFocusGapRing(focused, 16.dp, gapColor = TvPalette.SidePanel)
                    .background(if (focused) TvPalette.CardElevated else TvPalette.Panel, RoundedCornerShape(16.dp))
                    .padding(14.dp),
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(
                        Modifier.size(34.dp).background(TvModeAccents.Manga, RoundedCornerShape(9.dp)),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(name.take(1), style = TvType.RowHeader)
                    }
                    Text(name, style = TvType.RowHeader, modifier = Modifier.weight(1f), maxLines = 1)
                    Text(
                        stringResource(sync),
                        style = TvType.Caption,
                        color = if (row.meta.state == SyncState.FAILED) TvPalette.Danger else TvPalette.TextSecondary,
                    )
                }
                Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    val initial = if (index == 0) Modifier.focusRequester(first) else Modifier
                    val statusInteraction = remember { MutableInteractionSource() }
                    val statusFocused by statusInteraction.collectIsFocusedAsState()
                    Column(
                        Modifier
                            .weight(1f)
                            .then(initial)
                            .tvFocusGapRing(statusFocused, 10.dp, gap = 2.dp, gapColor = TvPalette.Panel)
                            .background(
                                if (statusFocused) TvPalette.FocusWhite else TvPalette.TrackOff,
                                RoundedCornerShape(10.dp),
                            )
                            .clickable(interactionSource = statusInteraction, indication = null) { onStatus(row) }
                            .padding(8.dp),
                    ) {
                        Text(
                            stringResource(MR.strings.tvui_tracking_status),
                            style = TvType.Caption,
                            color = if (statusFocused) TvPalette.FocusDarkSecondary else TvPalette.TextSecondary,
                        )
                        Text(
                            stringResource(TrackingTexts.status(row.status)),
                            style = TvType.Label,
                            color = if (statusFocused) TvPalette.FocusDarkText else TvPalette.TextPrimary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                    ProgressStepper(row, Modifier.weight(1.1f)) { onProgress(row, it) }
                    TrackingStepper(
                        label = stringResource(MR.strings.tvui_tracking_score),
                        value = when {
                            track.score <= 0 -> "–"
                            track.score % 1.0 == 0.0 -> score.toString()
                            else -> "%.1f".format(track.score)
                        },
                        minus = if (score > 0) ({ onScore((score - 1).takeIf { it > 0 }) }) else null,
                        plus = if (score < 10) ({ onScore(score + 1) }) else null,
                        modifier = Modifier.weight(1f),
                    )
                }
            }
        }
        item {
            TvPanelRow(
                label = stringResource(MR.strings.label_more),
                leadingIcon = MaterialSymbols.Rounded.MoreHoriz,
                selected = false,
                modifier = if (tracks.isEmpty()) Modifier.focusRequester(first) else Modifier,
                onClick = onManage,
            )
        }
    }
}

@Composable
private fun ProgressStepper(row: TrackRow, modifier: Modifier, onProgress: (Int) -> Unit) {
    val current = row.track.lastEpisodeSeen.toInt()
    val total = if (row.kind == MediaKind.MOVIE) 1 else row.track.totalEpisodes.toInt()
    val tv = row.kind == MediaKind.TV
    val season = TvEpisodeCode.season(current).coerceAtLeast(1)
    val number = TvEpisodeCode.episode(current)
    val previous = when {
        !tv -> current - 1
        number > 1 -> TvEpisodeCode.encode(season, number - 1)
        else -> 0
    }
    val next = if (tv) TvEpisodeCode.encode(season, number + 1) else current + 1
    TrackingStepper(
        label = stringResource(MR.strings.tvui_tracking_progress),
        value = when {
            tv -> TvEpisodeCode.label(current) ?: "0"
            total > 0 -> "$current / $total"
            else -> current.toString()
        },
        minus = if (current > 0) ({ onProgress(previous) }) else null,
        plus = if (total == 0 || current < total) ({ onProgress(next) }) else null,
        modifier = modifier,
    )
}

@Composable
private fun TrackingStepper(
    label: String,
    value: String,
    minus: (() -> Unit)?,
    plus: (() -> Unit)?,
    modifier: Modifier,
) {
    Column(
        modifier.background(TvPalette.TrackOff, RoundedCornerShape(10.dp)).padding(vertical = 4.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Text(label, style = TvType.Caption)
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.SpaceBetween) {
            StepButton("−", minus)
            Text(value, style = TvType.Label, maxLines = 1, modifier = Modifier.weight(1f, fill = false))
            StepButton("+", plus)
        }
    }
}

@Composable
private fun StepButton(label: String, action: (() -> Unit)?) {
    Box(Modifier.size(32.dp).trackingButton(action), contentAlignment = Alignment.Center) {
        val color = if (action == null) TvPalette.TextMuted else TvPalette.TextPrimary
        Text(label, style = TvType.RowHeader, color = color)
    }
}

@Composable
private fun Modifier.trackingButton(action: (() -> Unit)?): Modifier {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    return tvFocusGapRing(focused, 10.dp, gap = 2.dp, gapColor = TvPalette.Panel)
        .background(if (focused) TvPalette.FocusWhite else TvPalette.TrackOff, RoundedCornerShape(10.dp))
        .clickable(interactionSource = interaction, indication = null, enabled = action != null) { action?.invoke() }
}
