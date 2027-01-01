package tachiyomi.presentation.core.components

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.core.tween
import androidx.compose.animation.fadeIn
import androidx.compose.animation.fadeOut
import androidx.compose.animation.slideInVertically
import androidx.compose.animation.slideOutVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarData
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.semantics.LiveRegionMode
import androidx.compose.ui.semantics.liveRegion
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.separator

/** How long a toast with [duration] stays; Material's own times, which iOS toasts also roughly use. */
internal fun toastMillis(duration: SnackbarDuration, hasAction: Boolean): Long? = when (duration) {
    SnackbarDuration.Indefinite -> null
    SnackbarDuration.Long -> if (hasAction) 10_000L else 4_000L
    SnackbarDuration.Short -> if (hasAction) 6_000L else 2_500L
}

/**
 * The iOS toast in place of a Material snackbar, driven by the same [SnackbarHostState] so `showSnackbar` calls stay as
 * they are: a small rounded capsule that slides in at the edge, goes away on its own and may carry one action.
 */
@Composable
fun SnackbarHost(
    hostState: SnackbarHostState,
    modifier: Modifier = Modifier,
    snackbar: @Composable (SnackbarData) -> Unit = { IosToast(it) },
) {
    val data = hostState.currentSnackbarData
    // Kept while it slides out, so the capsule keeps its text.
    var shown by remember { mutableStateOf<SnackbarData?>(null) }
    if (data != null) shown = data
    LaunchedEffect(data) {
        if (data == null) return@LaunchedEffect
        val millis = toastMillis(data.visuals.duration, data.visuals.actionLabel != null)
        if (millis != null) {
            delay(millis)
            data.dismiss()
        }
    }
    Box(modifier = modifier.fillMaxWidth().padding(horizontal = 16.dp), contentAlignment = Alignment.Center) {
        AnimatedVisibility(
            visible = data != null,
            enter = slideInVertically(tween(220)) { it } + fadeIn(tween(220)),
            exit = slideOutVertically(tween(180)) { it } + fadeOut(tween(180)),
        ) {
            shown?.let { snackbar(it) }
        }
    }
}

/** The capsule of one message with its optional action. */
@Composable
fun IosToast(data: SnackbarData, modifier: Modifier = Modifier) {
    val colors = MaterialTheme.colorScheme
    val shape = RoundedCornerShape(percent = 50)
    val action = data.visuals.actionLabel
    Row(
        modifier = modifier
            .widthIn(max = 420.dp)
            .shadow(6.dp, shape, clip = false, ambientColor = colors.scrim, spotColor = colors.scrim)
            .clip(shape)
            .background(colors.card.copy(alpha = 0.97f))
            .border(0.5.dp, colors.separator.copy(alpha = 0.7f), shape)
            .semantics { liveRegion = LiveRegionMode.Polite }
            .padding(start = 18.dp, end = if (action != null) 6.dp else 18.dp, top = 11.dp, bottom = 11.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Text(
            text = data.visuals.message,
            style = MaterialTheme.typography.bodyMedium,
            color = colors.onSurface,
            maxLines = 3,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f, fill = false),
        )
        if (action != null) {
            Text(
                text = action,
                style = MaterialTheme.typography.bodyMedium,
                fontWeight = FontWeight.SemiBold,
                color = colors.primary,
                modifier = Modifier
                    .clip(shape)
                    .clickable { data.performAction() }
                    .padding(horizontal = 12.dp, vertical = 6.dp),
            )
        }
    }
}
