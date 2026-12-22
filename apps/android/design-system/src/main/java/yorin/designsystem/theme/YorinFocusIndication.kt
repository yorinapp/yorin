package yorin.designsystem.theme

import androidx.compose.animation.core.Animatable
import androidx.compose.animation.core.tween
import androidx.compose.foundation.IndicationNodeFactory
import androidx.compose.foundation.interaction.FocusInteraction
import androidx.compose.foundation.interaction.InteractionSource
import androidx.compose.foundation.interaction.PressInteraction
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.drawscope.ContentDrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.node.DelegatableNode
import androidx.compose.ui.node.DrawModifierNode
import androidx.compose.ui.node.invalidateDraw
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.launch

data class YorinFocusIndication(val fillOnly: Boolean = false) : IndicationNodeFactory {
    override fun create(interactionSource: InteractionSource): DelegatableNode =
        FocusNode(interactionSource, fillOnly)
}

private class FocusNode(
    private val source: InteractionSource,
    private val fillOnly: Boolean,
) : Modifier.Node(), DrawModifierNode {
    private val focus = Animatable(0f)
    private var presses = 0

    override fun onAttach() {
        coroutineScope.launch {
            source.interactions.collect { interaction ->
                when (interaction) {
                    is FocusInteraction.Focus -> launch { focus.animateTo(1f, tween(120)) }
                    is FocusInteraction.Unfocus -> launch { focus.animateTo(0f, tween(120)) }
                    is PressInteraction.Press -> presses++
                    is PressInteraction.Cancel, is PressInteraction.Release -> presses = (presses - 1).coerceAtLeast(0)
                }
                invalidateDraw()
            }
        }
    }

    override fun ContentDrawScope.draw() {
        val alpha = focus.value
        val radius = YorinFocusTokens.FocusCornerRadius.toPx()
        if (fillOnly) {
            drawRoundRect(YorinFocusTokens.FocusFill, cornerRadius = CornerRadius(radius), alpha = alpha * 0.18f)
        }
        drawContent()
        if (presses > 0) {
            drawRoundRect(YorinFocusTokens.FocusFill, cornerRadius = CornerRadius(radius), alpha = 0.2f)
        }
        if (fillOnly || alpha == 0f) return
        val stroke = YorinFocusTokens.FocusRingWidth.toPx()
        val hairline = 1.dp.toPx()
        if (size.minDimension <= 2 * (stroke + hairline)) return
        drawRoundRect(
            color = YorinFocusTokens.FocusRingColor,
            alpha = alpha,
            topLeft = Offset(stroke / 2, stroke / 2),
            size = Size(size.width - stroke, size.height - stroke),
            cornerRadius = CornerRadius(radius - stroke / 2),
            style = Stroke(stroke),
        )
        val inset = stroke + hairline / 2
        drawRoundRect(
            color = YorinFocusTokens.FocusRingHairline,
            alpha = alpha,
            topLeft = Offset(inset, inset),
            size = Size(size.width - 2 * inset, size.height - 2 * inset),
            cornerRadius = CornerRadius(radius - inset),
            style = Stroke(hairline),
        )
    }
}
