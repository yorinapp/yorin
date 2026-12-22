package tachiyomi.presentation.core.components

import androidx.compose.animation.core.animateDpAsState
import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxWithConstraints
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.selection.selectableGroup
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import tachiyomi.presentation.core.theme.card
import yorin.designsystem.theme.isDpadInput

/**
 * The iOS segmented control: equal segments on a grey track, the selected one on a raised thumb. [selectOnFocus]
 * selects a segment as soon as the remote moves to it, as TV tabs do.
 */
@Composable
fun SegmentedPicker(
    options: List<String>,
    selectedIndex: Int,
    onSelect: (Int) -> Unit,
    modifier: Modifier = Modifier,
    selectOnFocus: Boolean = false,
    enabled: Boolean = true,
) {
    val isTv = isDpadInput
    val selectedFocus = remember { FocusRequester() }
    var focusedIndex by remember { mutableIntStateOf(-1) }
    // On TV the selected segment under the remote turns into a solid pill, as TV tabs do: a veil over the grey thumb
    // barely showed.
    val thumbFocused = isTv && enabled && focusedIndex == selectedIndex
    val dark = MaterialTheme.colorScheme.background.luminance() < 0.5f
    val track = MaterialTheme.colorScheme.surfaceContainerHighest
    val thumb = if (dark) MaterialTheme.colorScheme.onSurface.copy(alpha = 0.22f) else MaterialTheme.colorScheme.card
    val shape = RoundedCornerShape(9.dp)
    BoxWithConstraints(
        modifier = modifier
            .fillMaxWidth()
            .height(34.dp)
            .alpha(if (enabled) 1f else 0.38f)
            .clip(shape)
            .background(track)
            .padding(2.dp),
    ) {
        val segmentWidth = maxWidth / options.size.coerceAtLeast(1)
        val offset by animateDpAsState(segmentWidth * selectedIndex, label = "segmentThumb")
        Box(
            modifier = Modifier
                .offset(x = offset)
                .width(segmentWidth)
                .fillMaxHeight()
                .shadow(if (dark) 0.dp else 2.dp, RoundedCornerShape(7.dp))
                .background(
                    if (thumbFocused) MaterialTheme.colorScheme.onSurface else thumb,
                    RoundedCornerShape(7.dp),
                ),
        )
        Row(
            Modifier
                .fillMaxWidth()
                .selectableGroup()
                // On TV, Up from the page below lands on the selected segment rather than the nearest one
                .then(
                    if (isTv && enabled) {
                        Modifier.focusProperties {
                            onEnter = { selectedFocus.requestFocus() }
                        }.focusGroup()
                    } else {
                        Modifier
                    },
                ),
        ) {
            options.forEachIndexed { index, option ->
                Box(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .then(if (index == selectedIndex) Modifier.focusRequester(selectedFocus) else Modifier)
                        .then(
                            if (isTv) {
                                Modifier.onFocusChanged {
                                    if (enabled && it.isFocused) {
                                        focusedIndex = index
                                        if (selectOnFocus && index != selectedIndex) onSelect(index)
                                    } else if (focusedIndex == index) {
                                        focusedIndex = -1
                                    }
                                }
                            } else {
                                Modifier
                            },
                        )
                        .clip(RoundedCornerShape(7.dp))
                        .clickable(
                            interactionSource = remember { MutableInteractionSource() },
                            // The sliding thumb shows the selection; on TV the remote also needs to see focus.
                            indication = if (isTv && index != selectedIndex) LocalIndication.current else null,
                            enabled = enabled,
                            role = Role.Tab,
                            onClick = { onSelect(index) },
                        )
                        .semantics { selected = index == selectedIndex },
                    contentAlignment = Alignment.Center,
                ) {
                    Text(
                        text = option,
                        // Scaled like the theme's text on TV, which this fixed size skips
                        fontSize = if (isTv) 15.sp else 13.sp,
                        fontWeight = if (index == selectedIndex) FontWeight.SemiBold else FontWeight.Medium,
                        color = if (thumbFocused && index == selectedIndex) {
                            MaterialTheme.colorScheme.inverseOnSurface
                        } else {
                            MaterialTheme.colorScheme.onSurface
                        },
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(horizontal = 6.dp),
                    )
                }
            }
        }
    }
}
