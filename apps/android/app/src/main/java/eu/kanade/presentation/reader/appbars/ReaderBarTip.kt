package eu.kanade.presentation.reader.appbars

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.unit.IntOffset
import androidx.compose.ui.unit.IntRect
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.LayoutDirection
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Popup
import androidx.compose.ui.window.PopupPositionProvider
import androidx.compose.ui.window.PopupProperties
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/**
 * The one-time callout on the Translate button, shown from inside the box that holds the button. It sits above the
 * button when there is room (the bottom bar), otherwise below it (the Minimal column). Tapping outside dismisses it.
 */
@Composable
fun ReaderBarTip(onCustomise: () -> Unit, onDismiss: () -> Unit) {
    Popup(
        popupPositionProvider = TipPositionProvider,
        onDismissRequest = onDismiss,
        properties = PopupProperties(focusable = true, dismissOnClickOutside = true),
    ) {
        val shape = RoundedCornerShape(18.dp)
        Column(
            modifier = Modifier
                .widthIn(max = 300.dp)
                .background(Color(0xFF282830), shape)
                .border(0.5.dp, Color.White.copy(alpha = 0.14f), shape)
                .padding(14.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(text = stringResource(MR.strings.reader_bar_tip), color = Color.White)
            Row(
                modifier = Modifier.fillMaxWidth(),
                horizontalArrangement = Arrangement.SpaceBetween,
                verticalAlignment = Alignment.CenterVertically,
            ) {
                TextButton(onClick = onCustomise) { Text(stringResource(MR.strings.reader_bar_tip_customise)) }
                Button(onClick = onDismiss) { Text(stringResource(MR.strings.reader_bar_tip_got_it)) }
            }
        }
    }
}

private object TipPositionProvider : PopupPositionProvider {
    private const val GAP = 24

    override fun calculatePosition(
        anchorBounds: IntRect,
        windowSize: IntSize,
        layoutDirection: LayoutDirection,
        popupContentSize: IntSize,
    ): IntOffset {
        val x = (anchorBounds.center.x - popupContentSize.width / 2)
            .coerceIn(GAP, (windowSize.width - popupContentSize.width - GAP).coerceAtLeast(GAP))
        val above = anchorBounds.top - popupContentSize.height - GAP
        val y = if (above >= GAP) above else anchorBounds.bottom + GAP / 2
        return IntOffset(x, y)
    }
}
