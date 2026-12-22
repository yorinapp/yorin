package mihon.feature.habits

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Text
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
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.onDpadFocusChanged
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.theme.YorinFocusTokens

object HabitsColors {
    val Amber = Color(0xFFFFC27A)
    val Ink = Color(0xFF1A1208)
    val Night = Color(0xFF101014)
    val Text = Color(0xFFF2F2F5)
    val Muted = Color(0xFFA6A6AE)
}

private const val MAX_PIN = 6

/**
 * A numeric keypad with the PIN's dots above it. The keys take focus, so a TV remote's D-pad walks them and the
 * focused one turns white; number keys of a keyboard or remote type digits too. The check key submits.
 */
@Composable
fun PinPad(
    pin: String,
    onPinChange: (String) -> Unit,
    onSubmit: () -> Unit,
    modifier: Modifier = Modifier,
    contentColor: Color = HabitsColors.Text,
    accent: Color = HabitsColors.Amber,
) {
    fun append(digit: Char) {
        if (pin.length < MAX_PIN) onPinChange(pin + digit)
    }

    Column(
        modifier = modifier.onPreviewKeyEvent { event ->
            if (event.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
            val digit = DIGIT_KEYS[event.key]
            when {
                digit != null -> true.also { append(digit) }
                event.key == Key.Backspace || event.key == Key.Delete -> true.also { onPinChange(pin.dropLast(1)) }
                else -> false
            }
        },
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
            repeat(maxOf(4, pin.length)) { index ->
                Box(
                    Modifier
                        .size(13.dp)
                        .then(
                            if (index < pin.length) {
                                Modifier.background(contentColor, CircleShape)
                            } else {
                                Modifier.border(2.dp, contentColor.copy(alpha = 0.4f), CircleShape)
                            },
                        ),
                )
            }
        }
        Column(
            modifier = Modifier.padding(top = 22.dp).tvFocusOnEnter(),
            verticalArrangement = Arrangement.spacedBy(14.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            listOf("123", "456", "789").forEach { digits ->
                Row(horizontalArrangement = Arrangement.spacedBy(26.dp)) {
                    digits.forEach { digit ->
                        PinKey(
                            label = digit.toString(),
                            description = digit.toString(),
                            onClick = { append(digit) },
                            contentColor = contentColor,
                            accent = accent,
                            filled = true,
                        )
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(26.dp)) {
                PinKey(
                    label = "✓",
                    description = stringResource(MR.strings.action_ok),
                    onClick = onSubmit,
                    contentColor = accent,
                    accent = accent,
                    enabled = ReadingPlan.pinValid(pin),
                )
                PinKey(
                    label = "0",
                    description = "0",
                    onClick = { append('0') },
                    contentColor = contentColor,
                    accent = accent,
                    filled = true,
                )
                PinKey(
                    label = "⌫",
                    description = stringResource(MR.strings.habits_pin_delete),
                    onClick = { onPinChange(pin.dropLast(1)) },
                    contentColor = contentColor,
                    accent = accent,
                    enabled = pin.isNotEmpty(),
                )
            }
        }
    }
}

@Composable
private fun PinKey(
    label: String,
    description: String,
    onClick: () -> Unit,
    contentColor: Color,
    accent: Color,
    filled: Boolean = false,
    enabled: Boolean = true,
) {
    var focused by remember { mutableStateOf(false) }
    var dpadFocused by remember { mutableStateOf(false) }
    Box(
        modifier = Modifier
            .size(72.dp)
            .clip(CircleShape)
            .background(
                when {
                    dpadFocused -> YorinFocusTokens.FocusFill
                    filled -> contentColor.copy(alpha = 0.08f)
                    else -> Color.Transparent
                },
            )
            .then(if (focused && !dpadFocused) Modifier.border(3.dp, accent, CircleShape) else Modifier)
            .onDpadFocusChanged { dpadFocused = it }
            .onFocusChanged { focused = it.isFocused }
            .clickable(
                interactionSource = null,
                // The white key is the focus; the TV ring indication would draw clipped inside it
                indication = if (dpadFocused) null else LocalIndication.current,
                enabled = enabled,
                onClickLabel = description,
                role = Role.Button,
                onClick = onClick,
            ),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            text = label,
            color = when {
                dpadFocused -> YorinFocusTokens.FocusContent
                enabled -> contentColor
                else -> contentColor.copy(alpha = 0.3f)
            },
            fontSize = if (filled) 28.sp else 24.sp,
            fontWeight = FontWeight.Medium,
        )
    }
}

private val DIGIT_KEYS = mapOf(
    Key.Zero to '0', Key.One to '1', Key.Two to '2', Key.Three to '3', Key.Four to '4',
    Key.Five to '5', Key.Six to '6', Key.Seven to '7', Key.Eight to '8', Key.Nine to '9',
    Key.NumPad0 to '0', Key.NumPad1 to '1', Key.NumPad2 to '2', Key.NumPad3 to '3', Key.NumPad4 to '4',
    Key.NumPad5 to '5', Key.NumPad6 to '6', Key.NumPad7 to '7', Key.NumPad8 to '8', Key.NumPad9 to '9',
)
