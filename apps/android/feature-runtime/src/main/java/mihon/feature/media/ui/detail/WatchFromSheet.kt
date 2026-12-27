package mihon.feature.media.ui.detail

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Surface
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateMapOf
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import tachiyomi.presentation.core.components.AdaptiveSheet
import kotlinx.coroutines.launch
import mihon.feature.media.core.StreamLane
import mihon.feature.media.switcher.MatchNote
import mihon.feature.media.switcher.MatchedNote
import mihon.feature.media.switcher.MediaSourceSwitcher
import mihon.feature.media.switcher.SourceIcon
import mihon.feature.media.switcher.WatchChoice
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.roundedfilled.Star
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource

/**
 * The chip left of Play on an anime title page: the source the title plays from (with Sub or Dub) and a chevron, or
 * "Best match" while no source is chosen. It opens [WatchFromSheet].
 */
@Composable
fun WatchSourceChip(
    choices: List<WatchChoice>,
    current: String?,
    playedFrom: String?,
    dub: Boolean?,
    switching: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val picked = choices.firstOrNull { it.key == current && it.key != WatchChoice.ADDONS }
        ?: choices.firstOrNull { it.key != WatchChoice.ADDONS && it.name == playedFrom && current == null }
    // "Best match" until a first play shows where it played from.
    val name = picked?.name ?: playedFrom?.takeIf { it.isNotBlank() && current == null }
        ?: stringResource(MR.strings.media_watch_best_match)
    val line = stringResource(MR.strings.media_watch_chip_line) +
        when (dub) {
            true -> " · " + stringResource(MR.strings.media_dub)
            false -> " · " + stringResource(MR.strings.media_sub)
            null -> ""
        }
    val spoken = stringResource(MR.strings.media_watching_from_spoken, name)
    Surface(
        onClick = { if (!switching) onClick() },
        modifier = modifier.semantics { contentDescription = spoken },
        shape = CircleShape,
        color = MaterialTheme.colorScheme.surfaceContainerHigh.copy(alpha = 0.95f),
        shadowElevation = 8.dp,
    ) {
        Row(
            Modifier.padding(start = 12.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            if (picked != null) {
                SourceIcon(picked.icon, picked.kind, size = 28.dp)
            } else {
                Icon(
                    MaterialSymbols.RoundedFilled.Star,
                    null,
                    Modifier.size(24.dp),
                    tint = MaterialTheme.colorScheme.primary,
                )
            }
            Spacer(Modifier.width(10.dp))
            Column(Modifier.widthIn(max = 150.dp)) {
                Text(
                    line,
                    style = MaterialTheme.typography.labelSmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    name,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Spacer(Modifier.width(4.dp))
            if (switching) {
                CircularProgressIndicator(Modifier.size(16.dp), strokeWidth = 2.dp)
            } else {
                Icon(MaterialSymbols.Rounded.ChevronRight, null, Modifier.size(18.dp))
            }
        }
    }
}

/**
 * "Watch E<n> from": Watching from and Where to watch in one sheet. Sub | Dub on top, a row per source (a tap plays
 * from it), "Servers" for the current source's stream list and "Add-ons & torrents" for the rest.
 */
@Composable
fun WatchFromSheet(
    episodeLabel: String,
    title: String,
    choices: List<WatchChoice>,
    current: String?,
    showsSubDub: Boolean,
    dub: Boolean,
    onDub: (Boolean) -> Unit,
    lanes: suspend () -> List<StreamLane>,
    matchNote: MatchNote?,
    note: String?,
    onRetry: () -> Unit,
    probe: suspend (WatchChoice) -> MediaSourceSwitcher.Probe?,
    onChooseAnother: (MatchNote) -> Unit,
    onPick: (WatchChoice) -> Unit,
    onServers: () -> Unit,
    onAddons: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    val lookup = rememberLiveLookup(lanes)
    val live = lookup.live
    val sources = choices.filter { it.key != WatchChoice.ADDONS }
    // What each other source has for this episode, as the probes answer (null: it can't be told).
    val probes = remember { mutableStateMapOf<String, MediaSourceSwitcher.Probe?>() }
    val answered = remember { mutableStateMapOf<String, Boolean>() }
    LaunchedEffect(sources.map { it.key }, current) {
        sources.filter { it.key != current }.forEach { choice ->
            launch {
                probes[choice.key] = probe(choice)
                answered[choice.key] = true
            }
        }
    }
    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(Modifier.fillMaxWidth().padding(vertical = 16.dp)) {
            Row(
                Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    stringResource(MR.strings.media_watch_sheet_title, episodeLabel),
                    style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.weight(1f),
                )
                if (showsSubDub) SubDubToggle(dub = dub, onDub = onDub)
            }
            note?.let {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 4.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        it,
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = onRetry) { Text(stringResource(MR.strings.media_watch_retry)) }
                }
            }
            sources.forEach { choice ->
                val isCurrent = choice.key == current
                val streams = if (isCurrent) {
                    live?.offer?.streams.orEmpty().filter { StreamGroups.fromSource(it, choice.name) }
                } else {
                    emptyList()
                }
                val probed = probes[choice.key]
                val status = when {
                    !isCurrent -> when {
                        probed is MediaSourceSwitcher.Probe.Has -> listOfNotNull(
                            probed.quality,
                            pluralStringResource(MR.plurals.media_stream_count, probed.streams, probed.streams),
                        ).joinToString(" · ")
                        probed == MediaSourceSwitcher.Probe.Missing -> stringResource(
                            MR.strings.media_watch_missing,
                            episodeLabel,
                        )
                        answered[choice.key] == true -> null
                        choice.key.startsWith("source:") -> stringResource(MR.strings.media_watch_checking)
                        else -> null
                    }
                    streams.isNotEmpty() -> pluralStringResource(
                        MR.plurals.media_stream_count,
                        streams.size,
                        streams.size,
                    )
                    live == null || !live.complete -> stringResource(MR.strings.media_watch_checking)
                    else -> stringResource(MR.strings.media_watch_missing, episodeLabel)
                }
                val missing = (isCurrent && streams.isEmpty() && live?.complete == true) ||
                    probed == MediaSourceSwitcher.Probe.Missing
                Row(
                    Modifier
                        .fillMaxWidth()
                        .clickable(role = Role.Button) { onPick(choice) }
                        .alpha(if (missing) 0.5f else 1f)
                        .heightIn(min = 56.dp)
                        .padding(horizontal = 20.dp, vertical = 8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    SourceIcon(choice.icon, choice.kind, size = 32.dp)
                    Spacer(Modifier.width(14.dp))
                    Column(Modifier.weight(1f)) {
                        Text(
                            choice.name,
                            style = MaterialTheme.typography.titleMedium,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                        status?.let {
                            Text(
                                it,
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    if (isCurrent) {
                        Icon(MaterialSymbols.Rounded.Check, null, tint = MaterialTheme.colorScheme.primary)
                        Text(
                            stringResource(MR.strings.media_watch_servers),
                            style = MaterialTheme.typography.labelLarge,
                            color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier
                                .clip(CircleShape)
                                .clickable(onClick = onServers)
                                .padding(horizontal = 10.dp, vertical = 8.dp),
                        )
                    }
                }
            }
            Row(
                Modifier
                    .fillMaxWidth()
                    .clickable(role = Role.Button, onClick = onAddons)
                    .heightIn(min = 56.dp)
                    .padding(horizontal = 20.dp, vertical = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Column(Modifier.weight(1f)) {
                    Text(stringResource(MR.strings.media_watch_addons), style = MaterialTheme.typography.titleMedium)
                    Text(
                        stringResource(MR.strings.media_watch_addons_hint),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                Icon(MaterialSymbols.Rounded.ChevronRight, null, tint = MaterialTheme.colorScheme.onSurfaceVariant)
            }
            matchNote?.let {
                MatchedNote(it, onChooseAnother = {
                    onChooseAnother(it)
                }, modifier = Modifier.padding(horizontal = 16.dp))
            }
            Text(
                stringResource(MR.strings.media_watch_footer, title),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
            )
        }
    }
}
