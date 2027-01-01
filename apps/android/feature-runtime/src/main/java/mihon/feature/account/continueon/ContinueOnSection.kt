package mihon.feature.account.continueon

import android.provider.Settings
import android.text.format.DateUtils
import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.heading
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.card
import yorin.account.NowPlayingRecord
import yorin.designsystem.components.YorinSheet

/**
 * The "Continue on" cards at the top of the Library (`docs/design/continue-on/Main.dc.html`): what the account's other
 * devices are playing or reading, one tap from continuing it here. Nothing shows when there is nothing to continue.
 */
@Composable
fun ContinueOnSection(modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val center = remember { context.appGraph.continueOn }
    val items by center.items.collectAsStateWithLifecycle()
    var missing by remember { mutableStateOf<MissingSource?>(null) }
    if (items.isEmpty() && missing == null) return

    val playing = items.any { it.card.isPlaying }
    val now by produceState(center.now(), playing, items) {
        while (true) {
            value = center.now()
            delay(if (playing) 1_000 else 30_000)
        }
    }
    Column(modifier.fillMaxWidth()) {
        if (items.isNotEmpty()) {
            Row(
                Modifier
                    .fillMaxWidth()
                    .padding(start = 20.dp, end = 20.dp, top = 12.dp, bottom = 6.dp),
                verticalAlignment = Alignment.Bottom,
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                Text(
                    stringResource(MR.strings.continue_on_title),
                    style = MaterialTheme.typography.titleLarge,
                    fontWeight = FontWeight.Bold,
                    modifier = Modifier.semantics { heading() },
                )
                Text(
                    stringResource(MR.strings.continue_on_subtitle),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            Column(
                Modifier.padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 8.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                items.forEach { item ->
                    ContinueOnCard(
                        item = item,
                        now = now,
                        onOpen = {
                            scope.launch {
                                missing = ContinueOnOpener.open(
                                    context,
                                    navigator,
                                    item,
                                    item.card.position(center.now()),
                                )
                            }
                        },
                        onHide = { center.dismiss(item) },
                    )
                }
            }
        }
    }
    missing?.let { source ->
        MissingSourceSheet(
            source = source,
            onInstall = {
                missing = null
                scope.launch { ContinueOnOpener.install(source) }
            },
            onFind = {
                missing = null
                scope.launch { ContinueOnOpener.findElsewhere(context, navigator, source) }
            },
            onDismiss = { missing = null },
        )
    }
}

/** The words a card shows, shared with the Settings and TV views. */
@Composable
fun ContinueOnItem.deviceLabel(): String =
    deviceName.ifBlank { stringResource(MR.strings.continue_on_other_device) }

@Composable
fun detailLine(record: NowPlayingRecord, position: Long): String {
    val label = record.unitLabel.orEmpty()
    val rest = if (record.kind == NowPlayingRecord.Kind.MEDIA) {
        val at = ContinueOnFormat.clock(position)
        if (record.length > 0) {
            stringResource(MR.strings.continue_on_clock_of, at, ContinueOnFormat.clock(record.length))
        } else {
            at
        }
    } else {
        val page = position.toInt() + 1
        if (record.length > 0) {
            stringResource(MR.strings.continue_on_page_of, page, record.length.toInt())
        } else {
            stringResource(MR.strings.continue_on_page, page)
        }
    }
    return if (label.isBlank()) rest else stringResource(MR.strings.continue_on_detail, label, rest)
}

@Composable
private fun ContinueOnCard(item: ContinueOnItem, now: Long, onOpen: () -> Unit, onHide: () -> Unit) {
    val record = item.record
    val playing = item.card.isPlaying
    val position = item.card.position(now)
    val accent = MaterialTheme.colorScheme.primary
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    val device = item.deviceLabel()
    val eyebrow = if (playing) {
        stringResource(MR.strings.continue_on_playing_on, device)
    } else {
        stringResource(
            MR.strings.continue_on_device_ago,
            device,
            DateUtils.getRelativeTimeSpanString(record.at, now, DateUtils.MINUTE_IN_MILLIS).toString(),
        )
    }
    val action = if (record.kind == NowPlayingRecord.Kind.MEDIA) {
        stringResource(MR.strings.continue_on_watch_here, ContinueOnFormat.clock(position))
    } else {
        stringResource(MR.strings.continue_on_read_here, ContinueOnFormat.page(record))
    }
    val title = record.title.orEmpty()
    val summary = "$eyebrow, $title, ${detailLine(record, position)}"
    Box(
        Modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.card)
            .clickable(onClick = onOpen)
            .semantics { contentDescription = summary },
    ) {
        Row(
            Modifier.padding(12.dp),
            horizontalArrangement = Arrangement.spacedBy(12.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            AsyncImage(
                model = record.cover,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .size(width = 60.dp, height = 86.dp)
                    .clip(RoundedCornerShape(8.dp))
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            )
            Column(Modifier.weight(1f).padding(end = 44.dp), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    if (playing) PulsingDot(accent)
                    DeviceGlyph(if (playing) accent else muted)
                    Text(
                        eyebrow,
                        style = MaterialTheme.typography.labelMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = if (playing) accent else muted,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                Text(
                    title,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Text(
                    detailLine(record, position),
                    style = MaterialTheme.typography.bodySmall,
                    color = muted,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
                Box(
                    Modifier
                        .padding(top = 4.dp)
                        .fillMaxWidth()
                        .height(4.dp)
                        .clip(RoundedCornerShape(2.dp))
                        .background(MaterialTheme.colorScheme.surfaceVariant),
                ) {
                    Box(
                        Modifier
                            .fillMaxWidth(ContinueOnFormat.fraction(record, position))
                            .height(4.dp)
                            .background(accent),
                    )
                }
            }
        }
        Box(
            Modifier
                .align(Alignment.TopEnd)
                .size(48.dp)
                .clip(CircleShape)
                .clickable(role = Role.Button, onClick = onHide),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                MaterialSymbols.Rounded.Close,
                contentDescription = stringResource(MR.strings.continue_on_hide),
                tint = muted,
                modifier = Modifier.size(14.dp),
            )
        }
        Box(
            Modifier
                .align(Alignment.BottomEnd)
                .padding(12.dp)
                .size(36.dp)
                .clip(CircleShape)
                .background(accent)
                .clickable(role = Role.Button, onClick = onOpen),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                MaterialSymbols.RoundedFilled.PlayArrow,
                contentDescription = action,
                tint = MaterialTheme.colorScheme.onPrimary,
                modifier = Modifier.size(14.dp),
            )
        }
    }
}

/** Whether the system's animations are switched off, so the pulse stays still. */
@Composable
internal fun rememberReducedMotion(): Boolean {
    val resolver = LocalContext.current.contentResolver
    return remember { Settings.Global.getFloat(resolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) == 0f }
}

@Composable
fun PulsingDot(color: Color, size: androidx.compose.ui.unit.Dp = 7.dp) {
    val still = rememberReducedMotion()
    val alpha = if (still) {
        1f
    } else {
        rememberInfiniteTransition(label = "continue-on-pulse").animateFloat(
            initialValue = 1f,
            targetValue = 0.35f,
            animationSpec = infiniteRepeatable(tween(800), RepeatMode.Reverse),
            label = "alpha",
        ).value
    }
    Box(Modifier.size(size).alpha(alpha).background(color, CircleShape))
}

/** The board's small screen icon: a rounded rectangle on a stand. */
@Composable
internal fun DeviceGlyph(color: Color, size: androidx.compose.ui.unit.Dp = 14.dp) {
    Canvas(Modifier.size(size).clearAndSetSemantics { }) {
        val unit = this.size.width / 24f
        val stroke = Stroke(width = 2f * unit, cap = StrokeCap.Round)
        drawRoundRect(
            color,
            topLeft = Offset(2f * unit, 4f * unit),
            size = Size(20f * unit, 13f * unit),
            cornerRadius = CornerRadius(2f * unit),
            style = stroke,
        )
        drawLine(
            color,
            Offset(8f * unit, 21f * unit),
            Offset(16f * unit, 21f * unit),
            strokeWidth = 2f * unit,
            cap = StrokeCap.Round,
        )
    }
}

/** "<Source> isn’t installed here" (`docs/design/continue-on/TitleHint.dc.html`). */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun MissingSourceSheet(
    source: MissingSource,
    onInstall: () -> Unit,
    onFind: () -> Unit,
    onDismiss: () -> Unit,
) {
    val name = source.sourceName.ifBlank { stringResource(MR.strings.continue_on_missing_this_source) }
    val device = source.deviceName.ifBlank { stringResource(MR.strings.continue_on_other_device) }
    val unit = source.unitLabel?.ifBlank { null } ?: stringResource(MR.strings.continue_on_missing_this_chapter)
    YorinSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        Column(
            Modifier
                .fillMaxWidth()
                .navigationBarsPadding()
                .padding(start = 20.dp, end = 20.dp, bottom = 24.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                stringResource(MR.strings.continue_on_missing_title, name),
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.semantics { heading() },
            )
            Text(
                stringResource(MR.strings.continue_on_missing_body, device, unit, source.page),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            SheetButton(
                stringResource(MR.strings.continue_on_missing_install, name),
                MaterialTheme.colorScheme.primary,
                MaterialTheme.colorScheme.onPrimary,
                onInstall,
                Modifier.padding(top = 4.dp),
            )
            SheetButton(
                stringResource(MR.strings.continue_on_missing_find),
                MaterialTheme.colorScheme.surfaceVariant,
                MaterialTheme.colorScheme.primary,
                onFind,
            )
            Box(
                Modifier.fillMaxWidth().height(44.dp).clickable(role = Role.Button, onClick = onDismiss),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    stringResource(MR.strings.continue_on_missing_not_now),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.Center,
                )
            }
            Text(
                stringResource(MR.strings.continue_on_missing_media_note),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
}

@Composable
private fun SheetButton(
    label: String,
    container: Color,
    content: Color,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier
            .fillMaxWidth()
            .height(50.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(container)
            .clickable(role = Role.Button, onClick = onClick),
        contentAlignment = Alignment.Center,
    ) {
        Text(label, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.SemiBold, color = content)
    }
}
