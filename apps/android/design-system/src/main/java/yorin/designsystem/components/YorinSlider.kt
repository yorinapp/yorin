package yorin.designsystem.components

import androidx.compose.foundation.indication
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderColors
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.rememberSliderState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.key
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.unit.dp
import tachiyomi.presentation.core.util.tvSliderKeys
import yorin.designsystem.theme.YorinFocusIndication
import yorin.designsystem.theme.isDpadInput

@Composable
fun YorinSlider(
    value: Float,
    onValueChange: (Float) -> Unit,
    modifier: Modifier = Modifier,
    enabled: Boolean = true,
    valueRange: ClosedFloatingPointRange<Float> = 0f..1f,
    steps: Int = 0,
    dpadSteps: Int = steps,
    colors: SliderColors = SliderDefaults.colors(),
    onValueChangeFinished: (() -> Unit)? = null,
) {
    val source = remember { MutableInteractionSource() }
    val tv = isDpadInput
    val focus = if (tv) {
        Modifier.indication(source, YorinFocusIndication()).padding(horizontal = 10.dp, vertical = 6.dp)
    } else {
        Modifier
    }
    val controller = if (!tv && steps == 0 && dpadSteps > 0 && enabled) {
        Modifier.onPreviewKeyEvent { event ->
            if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val step = (valueRange.endInclusive - valueRange.start) / (dpadSteps + 1)
            val next = when (event.key) {
                Key.DirectionLeft -> value - step
                Key.DirectionRight -> value + step
                else -> return@onPreviewKeyEvent false
            }
            onValueChange(next.coerceIn(valueRange))
            onValueChangeFinished?.invoke()
            true
        }
    } else {
        Modifier
    }
    val effectiveSteps = if (tv) dpadSteps else steps
    val state = key(effectiveSteps, valueRange) {
        rememberSliderState(value = value, steps = effectiveSteps, trackRange = valueRange)
    }
    state.value = value
    Slider(
        state = state,
        onValueChange = onValueChange,
        modifier = modifier.tvSliderKeys().then(controller).then(focus),
        enabled = enabled,
        colors = colors,
        onValueChangeFinished = onValueChangeFinished,
        interactionSource = source,
    )
}
