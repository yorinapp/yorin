package mihon.feature.tv

import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.compositionLocalOf
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import mihon.feature.media.ui.MediaMode
import tachiyomi.presentation.core.util.tvMenuKey

object TvPalette {
    val Ground = Color(0xFF0F0E13)
    val Panel = Color(0xFF1A1920)
    val SidePanel = Color(0xFF16151C)
    val CardSurface = Color(0xFF23222A)
    val CardElevated = Color(0xFF2B2A35)
    val PillSurface = Color(0xFF25242E)
    val Divider = Color(0xFF2A2934)
    val TextPrimary = Color(0xFFF3F2F7)
    val TextSecondary = Color(0xFFA7A5B0)
    val TextMuted = Color(0xFF7B7985)
    val FocusWhite = Color(0xFFFFFFFF)
    val FocusDarkText = Color(0xFF0F0E13)
    val FocusDarkSecondary = Color(0xFF4A4856)
    val Success = Color(0xFF4ADE80)
    val Danger = Color(0xFFF87171)
    val StarGold = Color(0xFFF5C542)
    val TrackOff = Color(0xFF3A3846)
    val Scrim = Color(0xFF0F0E13)

    fun accentText(accent: Color): Color = lerp(accent, FocusWhite, 0.32f)
}

object TvModeAccents {
    val Anime = Color(0xFFE91E7A)
    val Movies = Color(0xFF9B6BFF)
    val Manga = Color(0xFF2F80FF)
    val Books = Color(0xFFF2A93B)

    fun forMode(mode: MediaMode?): Color = when (mode) {
        MediaMode.ANIME, null -> Anime
        MediaMode.MOVIES_TV -> Movies
        MediaMode.MANGA -> Manga
        MediaMode.NOVELS -> Books
    }
}

object TvType {
    val Display = TextStyle(
        fontSize = 40.sp,
        lineHeight = 44.sp,
        fontWeight = FontWeight.ExtraBold,
        letterSpacing = (-0.5).sp,
    )
    val Title = TextStyle(
        fontSize = 28.sp,
        lineHeight = 32.sp,
        fontWeight = FontWeight.ExtraBold,
        letterSpacing = (-0.3).sp,
    )
    val PanelTitle = TextStyle(
        fontSize = 26.sp,
        lineHeight = 30.sp,
        fontWeight = FontWeight.ExtraBold,
        letterSpacing = (-0.2).sp,
    )
    val RowHeader = TextStyle(
        fontSize = 19.sp,
        lineHeight = 24.sp,
        fontWeight = FontWeight.Bold,
    )
    val CardTitle = TextStyle(
        fontSize = 15.sp,
        lineHeight = 19.sp,
        fontWeight = FontWeight.SemiBold,
    )
    val Body = TextStyle(
        fontSize = 15.5.sp,
        lineHeight = 21.sp,
        fontWeight = FontWeight.Normal,
    )
    val Label = TextStyle(
        fontSize = 15.sp,
        lineHeight = 18.sp,
        fontWeight = FontWeight.SemiBold,
    )
    val Caption = TextStyle(
        fontSize = 13.5.sp,
        lineHeight = 18.sp,
        fontWeight = FontWeight.Medium,
    )
}

val LocalTvAccent = compositionLocalOf { TvModeAccents.Anime }
val LocalTvReduceMotion = compositionLocalOf { false }
val LocalTvHeroAutoRotate = compositionLocalOf { true }

/**
 * Makogai's signature TV focus ring: a dark inset gap around the focused element framed by a crisp white outer ring
 * with mathematically concentric corners, drawn outset so content never shifts or clips internally.
 */
fun Modifier.tvFocusGapRing(
    focused: Boolean,
    cornerRadius: Dp = 12.dp,
    gap: Dp = 3.5.dp,
    ringWidth: Dp = 3.dp,
    gapColor: Color = TvPalette.Ground,
    ringColor: Color = TvPalette.FocusWhite,
): Modifier = drawWithContent {
    drawContent()
    if (!focused) return@drawWithContent
    val gapPx = gap.toPx()
    val ringPx = ringWidth.toPx()
    val baseRadius = cornerRadius.toPx().coerceAtMost(minOf(size.width, size.height) / 2f)

    val gapCenter = gapPx / 2f
    drawRoundRect(
        color = gapColor,
        topLeft = Offset(-gapCenter, -gapCenter),
        size = Size(size.width + gapPx, size.height + gapPx),
        cornerRadius = CornerRadius(baseRadius + gapCenter),
        style = Stroke(width = gapPx),
    )

    val ringOutset = gapPx + ringPx / 2f
    drawRoundRect(
        color = ringColor,
        topLeft = Offset(-ringOutset, -ringOutset),
        size = Size(size.width + ringOutset * 2f, size.height + ringOutset * 2f),
        cornerRadius = CornerRadius(baseRadius + ringOutset),
        style = Stroke(width = ringPx),
    )
}

@Composable
fun TvPillButton(
    label: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector? = null,
    trailingIcon: ImageVector? = null,
    subtitle: String? = null,
    onLongClick: (() -> Unit)? = null,
    enabled: Boolean = true,
    primary: Boolean = false,
    accent: Color? = null,
    gapColor: Color = TvPalette.Ground,
    contentPadding: PaddingValues = if (subtitle != null) {
        PaddingValues(horizontal = 18.dp, vertical = 9.dp)
    } else {
        PaddingValues(horizontal = 22.dp, vertical = 12.dp)
    },
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val reduceMotion = LocalTvReduceMotion.current
    val scale by animateFloatAsState(
        targetValue = if (focused && !reduceMotion) 1.04f else 1f,
        animationSpec = tween(140),
        label = "tvPillScale",
    )
    val restBg = when {
        !enabled -> TvPalette.PillSurface.copy(alpha = 0.45f)
        accent != null -> accent
        primary -> TvPalette.FocusWhite
        else -> TvPalette.PillSurface
    }
    val restContent = when {
        !enabled -> TvPalette.TextMuted
        accent != null -> if (accent.luminance() > 0.55f) TvPalette.FocusDarkText else TvPalette.FocusWhite
        primary -> TvPalette.FocusDarkText
        else -> TvPalette.TextPrimary
    }
    val bg by animateColorAsState(
        targetValue = if (focused && enabled) TvPalette.FocusWhite else restBg,
        animationSpec = tween(120),
        label = "tvPillBg",
    )
    val fg by animateColorAsState(
        targetValue = if (focused && enabled) TvPalette.FocusDarkText else restContent,
        animationSpec = tween(120),
        label = "tvPillFg",
    )
    val subColor = if (focused && enabled) TvPalette.FocusDarkSecondary else TvPalette.TextSecondary
    val shape = RoundedCornerShape(999.dp)

    Row(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .tvFocusGapRing(focused = focused && enabled, cornerRadius = 999.dp, gapColor = gapColor)
            .clip(shape)
            .background(bg, shape)
            .tvMenuKey(onLongClick)
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(contentPadding),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.Center,
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, tint = fg, modifier = Modifier.size(20.dp))
            Spacer(Modifier.width(8.dp))
        }
        if (subtitle != null) {
            Column(horizontalAlignment = Alignment.Start) {
                Text(label, style = TvType.Label, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(subtitle, style = TvType.Caption, color = subColor, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        } else {
            Text(label, style = TvType.Label, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        if (trailingIcon != null) {
            Spacer(Modifier.width(6.dp))
            Icon(trailingIcon, contentDescription = null, tint = fg, modifier = Modifier.size(18.dp))
        }
    }
}

@Composable
fun TvCircleIconButton(
    icon: ImageVector,
    contentDescription: String?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    size: Dp = 46.dp,
    iconSize: Dp = 22.dp,
    enabled: Boolean = true,
    active: Boolean = false,
    accent: Color = LocalTvAccent.current,
    gapColor: Color = TvPalette.Ground,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val reduceMotion = LocalTvReduceMotion.current
    val scale by animateFloatAsState(
        targetValue = if (focused && !reduceMotion) 1.06f else 1f,
        animationSpec = tween(140),
        label = "tvCircleScale",
    )
    val restBg = when {
        !enabled -> TvPalette.PillSurface.copy(alpha = 0.45f)
        active -> accent
        else -> TvPalette.PillSurface
    }
    val bg by animateColorAsState(
        targetValue = if (focused && enabled) TvPalette.FocusWhite else restBg,
        animationSpec = tween(120),
        label = "tvCircleBg",
    )
    val fg by animateColorAsState(
        targetValue = when {
            !enabled -> TvPalette.TextMuted
            focused -> TvPalette.FocusDarkText
            active && accent.luminance() > 0.55f -> TvPalette.FocusDarkText
            else -> TvPalette.TextPrimary
        },
        animationSpec = tween(120),
        label = "tvCircleFg",
    )
    Box(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .size(size)
            .tvFocusGapRing(focused = focused && enabled, cornerRadius = size / 2, gapColor = gapColor)
            .clip(CircleShape)
            .background(bg, CircleShape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Icon(icon, contentDescription = contentDescription, tint = fg, modifier = Modifier.size(iconSize))
    }
}

@Composable
fun TvFilterPill(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    count: String? = null,
    leadingIcon: ImageVector? = null,
    useAccentWhenSelected: Boolean = false,
    accent: Color = LocalTvAccent.current,
    gapColor: Color = TvPalette.Ground,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val reduceMotion = LocalTvReduceMotion.current
    val scale by animateFloatAsState(
        targetValue = if (focused && !reduceMotion) 1.04f else 1f,
        animationSpec = tween(130),
        label = "tvChipScale",
    )
    val selectedBg = if (useAccentWhenSelected) accent else TvPalette.FocusWhite
    val selectedFg = if (useAccentWhenSelected && accent.luminance() <= 0.55f) {
        TvPalette.FocusWhite
    } else {
        TvPalette.FocusDarkText
    }
    val bg = when {
        focused -> if (selected && useAccentWhenSelected) accent else TvPalette.FocusWhite
        selected -> selectedBg
        else -> TvPalette.Panel
    }
    val fg = when {
        focused -> if (selected && useAccentWhenSelected && accent.luminance() <= 0.55f) {
            TvPalette.FocusWhite
        } else {
            TvPalette.FocusDarkText
        }
        selected -> selectedFg
        else -> TvPalette.TextPrimary
    }
    val countColor = if (fg == TvPalette.FocusDarkText) TvPalette.FocusDarkSecondary else TvPalette.TextSecondary
    val shape = RoundedCornerShape(999.dp)

    Row(
        modifier = modifier
            .graphicsLayer {
                scaleX = scale
                scaleY = scale
            }
            .tvFocusGapRing(focused = focused, cornerRadius = 999.dp, gapColor = gapColor)
            .clip(shape)
            .background(bg, shape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 18.dp, vertical = 9.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (leadingIcon != null) {
            Icon(leadingIcon, contentDescription = null, tint = fg, modifier = Modifier.size(18.dp))
        }
        Text(label, style = TvType.Label, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
        if (count != null) {
            Text(count, style = TvType.Caption, color = countColor, maxLines = 1)
        }
    }
}

@Composable
fun TvSwitch(
    checked: Boolean,
    modifier: Modifier = Modifier,
    accent: Color = LocalTvAccent.current,
) {
    val trackColor by animateColorAsState(
        targetValue = if (checked) accent else TvPalette.TrackOff,
        animationSpec = tween(140),
        label = "tvSwitchTrack",
    )
    val thumbOffset by animateFloatAsState(
        targetValue = if (checked) 20f else 0f,
        animationSpec = tween(140),
        label = "tvSwitchThumb",
    )
    Box(
        modifier = modifier
            .size(width = 46.dp, height = 26.dp)
            .clip(CircleShape)
            .background(trackColor)
            .padding(3.dp),
        contentAlignment = Alignment.CenterStart,
    ) {
        Box(
            Modifier
                .offset(x = thumbOffset.dp)
                .size(20.dp)
                .clip(CircleShape)
                .background(TvPalette.FocusWhite),
        )
    }
}

@Composable
internal fun tvSettingValueColor() = lerp(LocalTvAccent.current, TvPalette.FocusWhite, 0.35f)

@Composable
fun TvSettingCard(
    title: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    subtitle: String? = null,
    leadingIcon: ImageVector? = null,
    leadingIconContainer: Color? = null,
    trailingText: String? = null,
    trailingTextColor: Color = tvSettingValueColor(),
    checked: Boolean? = null,
    enabled: Boolean = true,
    accent: Color = LocalTvAccent.current,
    gapColor: Color = TvPalette.Ground,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val shape = RoundedCornerShape(14.dp)
    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 68.dp)
            .tvFocusGapRing(focused = focused && enabled, cornerRadius = 14.dp, gapColor = gapColor)
            .clip(shape)
            .background(if (focused) TvPalette.CardSurface else TvPalette.Panel, shape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 18.dp, vertical = 14.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        if (leadingIcon != null || leadingIconContainer != null) {
            Box(
                modifier = Modifier
                    .size(40.dp)
                    .clip(RoundedCornerShape(10.dp))
                    .background(leadingIconContainer ?: TvPalette.CardElevated),
                contentAlignment = Alignment.Center,
            ) {
                if (leadingIcon != null) {
                    Icon(
                        imageVector = leadingIcon,
                        contentDescription = null,
                        tint = TvPalette.FocusWhite,
                        modifier = Modifier.size(22.dp),
                    )
                }
            }
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(3.dp)) {
            Text(
                text = title,
                style = TvType.Label.copy(fontSize = 16.sp),
                color = if (enabled) TvPalette.TextPrimary else TvPalette.TextMuted,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (subtitle != null) {
                Text(
                    text = subtitle,
                    style = TvType.Caption,
                    color = TvPalette.TextSecondary,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (trailingText != null) {
            Text(
                text = trailingText,
                style = TvType.Label,
                color = trailingTextColor,
                maxLines = 1,
            )
        }
        if (checked != null) {
            TvSwitch(checked = checked, accent = accent)
        }
    }
}

@Composable
fun TvUnreadBadge(
    count: Int,
    modifier: Modifier = Modifier,
    accent: Color = LocalTvAccent.current,
) {
    val label = if (count > 99) "99+" else count.toString()
    Box(
        modifier = modifier
            .padding(8.dp)
            .defaultMinSize(minWidth = 24.dp, minHeight = 24.dp)
            .clip(CircleShape)
            .background(accent)
            .padding(horizontal = 6.dp, vertical = 2.dp),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            style = TvType.Caption.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold),
            color = if (accent.luminance() > 0.6f) TvPalette.FocusDarkText else TvPalette.FocusWhite,
            maxLines = 1,
        )
    }
}
