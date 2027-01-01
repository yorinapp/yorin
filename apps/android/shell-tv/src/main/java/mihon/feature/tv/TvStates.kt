package mihon.feature.tv

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.rounded.VideoLibrary
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

@Composable
fun TvSkeletonBox(
    modifier: Modifier = Modifier,
    cornerRadius: Dp = 12.dp,
) {
    val reduceMotion = LocalTvReduceMotion.current
    val color = if (reduceMotion) {
        TvPalette.Panel
    } else {
        val transition = rememberInfiniteTransition(label = "tvSkeleton")
        val progress by transition.animateFloat(
            initialValue = 0f,
            targetValue = 1f,
            animationSpec = infiniteRepeatable(tween(900), RepeatMode.Reverse),
            label = "tvSkeletonPulse",
        )
        lerp(TvPalette.Panel, TvPalette.CardSurface, progress)
    }
    Box(modifier.clip(RoundedCornerShape(cornerRadius)).background(color))
}

@Composable
fun TvLoadingSkeleton(
    modifier: Modifier = Modifier,
    cardCount: Int = 6,
    wide: Boolean = false,
) {
    Column(
        modifier = modifier.fillMaxWidth(),
        verticalArrangement = Arrangement.spacedBy(24.dp),
    ) {
        Column(verticalArrangement = Arrangement.spacedBy(12.dp)) {
            TvSkeletonBox(Modifier.size(width = 160.dp, height = 16.dp), cornerRadius = 8.dp)
            TvSkeletonBox(Modifier.size(width = 360.dp, height = 36.dp), cornerRadius = 10.dp)
            TvSkeletonBox(Modifier.size(width = 480.dp, height = 18.dp), cornerRadius = 8.dp)
            Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                TvSkeletonBox(Modifier.size(width = 150.dp, height = 42.dp), cornerRadius = 999.dp)
                TvSkeletonBox(Modifier.size(width = 120.dp, height = 42.dp), cornerRadius = 999.dp)
            }
        }
        Column(verticalArrangement = Arrangement.spacedBy(14.dp)) {
            TvSkeletonBox(Modifier.size(width = 190.dp, height = 20.dp), cornerRadius = 8.dp)
            Row(horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap)) {
                val width = if (wide) TvDimens.StillWidth else TvDimens.PosterWidth
                repeat(cardCount) {
                    Column(Modifier.width(width), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                        TvSkeletonBox(
                            Modifier
                                .fillMaxWidth()
                                .aspectRatio(if (wide) 16f / 9f else 2f / 3f),
                            cornerRadius = 12.dp,
                        )
                        TvSkeletonBox(Modifier.size(width * 0.72f, 14.dp), cornerRadius = 6.dp)
                    }
                }
            }
        }
    }
}

@Composable
fun TvEmptyState(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    icon: ImageVector = MaterialSymbols.Rounded.VideoLibrary,
    accent: Color = LocalTvAccent.current,
    actionLabel: String? = null,
    actionIcon: ImageVector? = null,
    onAction: (() -> Unit)? = null,
    secondaryActionLabel: String? = null,
    onSecondaryAction: (() -> Unit)? = null,
    requestFocus: Boolean = false,
) {
    val primaryFocus = remember { FocusRequester() }
    LaunchedEffect(requestFocus, actionLabel) {
        if (requestFocus && actionLabel != null && onAction != null) {
            withFrameNanos {}
            runCatching { primaryFocus.requestFocus() }
        }
    }
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 32.dp, vertical = 48.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Box(
            modifier = Modifier
                .size(64.dp)
                .clip(CircleShape)
                .background(accent.copy(alpha = 0.16f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(icon, contentDescription = null, tint = accent, modifier = Modifier.size(30.dp))
        }
        Text(
            text = title,
            style = TvType.RowHeader.copy(fontSize = 22.sp),
            color = TvPalette.TextPrimary,
            textAlign = TextAlign.Center,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
        if (subtitle != null) {
            Text(
                text = subtitle,
                style = TvType.Body,
                color = TvPalette.TextSecondary,
                textAlign = TextAlign.Center,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.widthIn(max = 520.dp),
            )
        }
        if (actionLabel != null && onAction != null) {
            Spacer(Modifier.height(6.dp))
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp), verticalAlignment = Alignment.CenterVertically) {
                TvPillButton(
                    label = actionLabel,
                    icon = actionIcon,
                    onClick = onAction,
                    primary = true,
                    modifier = Modifier.focusRequester(primaryFocus),
                )
                if (secondaryActionLabel != null && onSecondaryAction != null) {
                    TvPillButton(
                        label = secondaryActionLabel,
                        onClick = onSecondaryAction,
                    )
                }
            }
        }
    }
}

@Composable
fun TvErrorState(
    title: String,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    retryLabel: String? = null,
    onRetry: (() -> Unit)? = null,
    secondaryLabel: String? = null,
    onSecondary: (() -> Unit)? = null,
    requestFocus: Boolean = false,
) {
    TvEmptyState(
        title = title,
        modifier = modifier,
        subtitle = subtitle,
        icon = MaterialSymbols.Rounded.Error,
        accent = TvPalette.Danger,
        actionLabel = if (onRetry != null) retryLabel ?: stringResource(MR.strings.action_retry) else null,
        actionIcon = MaterialSymbols.Rounded.Refresh,
        onAction = onRetry,
        secondaryActionLabel = secondaryLabel,
        onSecondaryAction = onSecondary,
        requestFocus = requestFocus,
    )
}
