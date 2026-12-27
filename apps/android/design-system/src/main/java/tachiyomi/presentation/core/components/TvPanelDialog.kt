package tachiyomi.presentation.core.components

import android.view.WindowManager
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.runtime.Composable
import androidx.compose.runtime.SideEffect
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalView
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.compose.ui.window.DialogWindowProvider
import yorin.designsystem.theme.YorinFocusTokens

/**
 * A dialog in the TV pages' side panel: full height at the right edge, over a scrim that darkens towards it. A size
 * in [modifier] replaces the panel's width.
 */
@Composable
fun TvPanelDialog(
    onDismissRequest: () -> Unit,
    modifier: Modifier = Modifier,
    properties: DialogProperties = DialogProperties(),
    content: @Composable ColumnScope.() -> Unit,
) {
    PanelWindow(onDismissRequest, properties) {
        SidePanelSurface(onDismissRequest, properties.dismissOnClickOutside, modifier, content)
    }
}

@Composable
internal fun PanelWindow(
    onDismissRequest: () -> Unit,
    properties: DialogProperties = DialogProperties(),
    content: @Composable () -> Unit,
) {
    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(
            dismissOnBackPress = properties.dismissOnBackPress,
            dismissOnClickOutside = properties.dismissOnClickOutside,
            securePolicy = properties.securePolicy,
            usePlatformDefaultWidth = false,
            decorFitsSystemWindows = false,
        ),
    ) {
        val view = LocalView.current
        SideEffect {
            (view.parent as? DialogWindowProvider)?.window?.setSoftInputMode(
                WindowManager.LayoutParams.SOFT_INPUT_STATE_ALWAYS_HIDDEN,
            )
        }
        content()
    }
}

@Composable
internal fun SidePanelSurface(
    onDismissRequest: () -> Unit,
    dismissOnClickOutside: Boolean,
    modifier: Modifier,
    content: @Composable ColumnScope.() -> Unit,
) {
    Box(
        Modifier.fillMaxSize().background(YorinFocusTokens.SidePanelScrim),
        contentAlignment = Alignment.CenterEnd,
    ) {
        if (dismissOnClickOutside) {
            Box(
                Modifier.matchParentSize().pointerInput(onDismissRequest) {
                    detectTapGestures { onDismissRequest() }
                },
            )
        }
        Column(
            modifier
                .width(YorinFocusTokens.SidePanelWidth)
                .fillMaxHeight()
                .background(YorinFocusTokens.SidePanelColor)
                .pointerInput(Unit) { detectTapGestures {} }
                .focusProperties { onExit = { cancelFocusChange() } }
                .focusGroup()
                .padding(
                    start = 28.dp,
                    top = YorinFocusTokens.SafeVertical,
                    end = YorinFocusTokens.SafeHorizontal,
                    bottom = YorinFocusTokens.SafeVertical,
                ),
            content = content,
        )
    }
}
