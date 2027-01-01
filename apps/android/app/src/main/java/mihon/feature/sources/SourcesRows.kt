package mihon.feature.sources

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import coil3.compose.AsyncImage
import dev.icerock.moko.resources.StringResource
import mihon.feature.managesources.ItemIcon
import mihon.feature.managesources.ManagedItem
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.MoreVert
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.groupedRow

/** A visible ring on the focused row, for a D-pad. Applied before the click, which is what takes focus. */
@Composable
fun Modifier.focusRing(): Modifier {
    var focused by remember { mutableStateOf(false) }
    return this
        .onFocusChanged { focused = it.isFocused }
        .then(
            if (focused) {
                Modifier.border(
                    2.dp,
                    MaterialTheme.colorScheme.primary,
                    RoundedCornerShape(10.dp),
                )
            } else {
                Modifier
            },
        )
}

/** A row of an inset-grouped list inside a LazyColumn item: the card's corners by position, a hairline above. */
@Composable
fun GroupedItem(index: Int, count: Int, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(modifier.groupedRow(index, count)) {
        if (index >
            0
        ) {
            HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp, MaterialTheme.colorScheme.outlineVariant)
        }
        content()
    }
}

@Composable
fun healthText(health: SourceHealth): String {
    val label = stringResource(
        when (health.label) {
            HealthLabel.WORKING -> MR.strings.src_health_working
            HealthLabel.UPDATE_READY -> MR.strings.src_health_update_ready
            HealthLabel.NOT_LOADING -> MR.strings.src_health_not_loading
            HealthLabel.SLOW -> MR.strings.src_health_slow
            HealthLabel.CANT_REACH -> MR.strings.src_health_cant_reach
            HealthLabel.NEEDS_LINK -> MR.strings.src_health_needs_link
            HealthLabel.UNVERIFIED -> MR.strings.src_health_unverified
            HealthLabel.SIGNED_OUT -> MR.strings.src_health_signed_out
        },
    )
    val detail = health.detail?.let {
        if (it == "site asked for a check") stringResource(MR.strings.src_health_site_check) else it
    }
    return if (detail != null) "$label · $detail" else label
}

fun actionLabel(action: HealthAction): StringResource = when (action) {
    HealthAction.UPDATE -> MR.strings.src_sheet_update
    HealthAction.TRUST -> MR.strings.ext_trust
    HealthAction.REINSTALL -> MR.strings.src_action_reinstall
    HealthAction.OPEN_SITE -> MR.strings.src_action_open_site
    HealthAction.RETRY -> MR.strings.action_retry
    HealthAction.ADD_LINK -> MR.strings.src_action_add_link
    HealthAction.SIGN_IN -> MR.strings.src_action_sign_in
}

@Composable
fun toneColor(tone: HealthTone): Color = when (tone) {
    HealthTone.OK -> IosColors.Green
    HealthTone.INFO -> IosColors.Blue
    HealthTone.WARN -> IosColors.Orange
    HealthTone.BAD -> IosColors.Red
}

/** The health sentence under a row's name, in the tone's colour. */
@Composable
fun HealthLine(health: SourceHealth) {
    Text(
        healthText(health),
        style = MaterialTheme.typography.bodySmall,
        color = toneColor(health.tone),
        maxLines = 2,
        overflow = TextOverflow.Ellipsis,
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun InstalledSourceRow(
    row: InstalledRow,
    selected: Boolean?,
    updating: Boolean,
    onClick: () -> Unit,
    onAction: (HealthAction) -> Unit,
    /** Long-press menu entry; null when this row cannot be uninstalled. */
    onUninstall: (() -> Unit)? = null,
) {
    val haptic = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    Row(
        Modifier
            .fillMaxWidth()
            .focusRing()
            .combinedClickable(
                onClick = onClick,
                onLongClick = onUninstall?.let {
                    {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        menu = true
                    }
                },
            )
            .defaultMinSize(minHeight = 60.dp)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (selected != null) {
            Text(
                if (selected) "●" else "○",
                color = if (selected) IosColors.Blue else MaterialTheme.colorScheme.outline,
            )
        }
        ItemIcon(row.item, 36.dp)
        Column(Modifier.weight(1f)) {
            Text(row.item.title, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                row.item.subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            HealthLine(row.health)
        }
        val action = row.health.action
        when {
            updating -> CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            action != null && selected == null -> TextButton(onClick = { onAction(action) }) {
                Text(stringResource(actionLabel(action)))
            }
        }
        if (onUninstall != null) UninstallMenu(menu, onDismiss = { menu = false }, onUninstall = onUninstall)
    }
}

/** A letter on a tinted square, or the source's icon. */
@Composable
fun SourceMono(name: String, icon: Any?, size: Dp = 36.dp) {
    val shape = RoundedCornerShape(size / 4)
    var failed by remember(icon) { mutableStateOf(false) }
    if (icon is String && icon.isNotBlank() && !failed) {
        AsyncImage(
            model = icon,
            contentDescription = null,
            modifier = Modifier.size(size).clip(shape),
            onError = { failed = true },
        )
    } else {
        Box(
            Modifier.size(size).clip(shape).background(MaterialTheme.colorScheme.surfaceContainerHighest),
            contentAlignment = Alignment.Center,
        ) {
            Text(name.take(1).uppercase(), color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
    }
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
fun AvailableSourceRow(
    source: AvailableSource,
    step: InstallStep?,
    checked: Boolean? = null,
    onClick: (() -> Unit)? = null,
    onGet: (() -> Unit)? = null,
    /** An installed source with a newer version: the button reads Update instead of Install. */
    updateLabel: Boolean = false,
    /** An installed source: Uninstall from its long-press menu and the ⋮ button. */
    onUninstall: (() -> Unit)? = null,
) {
    val haptic = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    Row(
        Modifier
            .fillMaxWidth()
            .focusRing()
            .then(
                if (onClick != null) {
                    Modifier.combinedClickable(
                        onClick = onClick,
                        onLongClick = onUninstall?.let {
                            {
                                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                menu = true
                            }
                        },
                    )
                } else if (onUninstall != null) {
                    Modifier.pointerInput(Unit) {
                        detectTapGestures(
                            onLongPress = {
                                haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                                menu = true
                            },
                        )
                    }
                } else {
                    Modifier
                },
            )
            .defaultMinSize(minHeight = 56.dp)
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (checked != null) {
            val ring = if (checked) IosColors.Blue else MaterialTheme.colorScheme.outline
            Text(if (checked) "●" else "○", color = ring)
        }
        SourceMono(source.name, source.icon)
        Column(Modifier.weight(1f)) {
            Text(source.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text(
                listOf(source.lang.uppercase().ifBlank { null }, source.version.ifBlank { null })
                    .filterNotNull().joinToString(" · "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
            )
        }
        when {
            source.installed && updateLabel && onGet != null ->
                TextButton(onClick = onGet) { Text(stringResource(MR.strings.src_sheet_update)) }
            source.installed -> Text(
                stringResource(MR.strings.src_done),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            step == InstallStep.WORKING -> CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
            step == InstallStep.QUEUED -> Text(
                stringResource(MR.strings.src_queued),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            step == InstallStep.FAILED -> TextButton(onClick = { onGet?.invoke() }) {
                Text(stringResource(MR.strings.action_retry), color = IosColors.Red)
            }
            onGet != null -> TextButton(onClick = onGet) { Text(stringResource(MR.strings.ext_install)) }
        }
        if (source.installed && onUninstall != null) {
            Box {
                IconButton(onClick = { menu = true }) {
                    Icon(
                        MaterialSymbols.Rounded.MoreVert,
                        contentDescription = stringResource(MR.strings.ext_uninstall),
                        tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                UninstallMenu(menu, onDismiss = { menu = false }, onUninstall = onUninstall)
            }
        }
    }
}
