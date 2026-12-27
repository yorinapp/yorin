package tachiyomi.presentation.core.components

import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.relocation.BringIntoViewRequester
import androidx.compose.foundation.relocation.bringIntoViewRequester
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.disabled
import androidx.compose.ui.semantics.semantics
import dev.icerock.moko.resources.StringResource
import kotlinx.coroutines.launch
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.theme.isDpadInput

@Composable
fun AdaptiveReorderHandle(
    index: Int,
    count: Int,
    onMove: (from: Int, to: Int) -> Unit,
    dragHandle: @Composable () -> Unit,
) {
    if (isDpadInput) {
        TvMoveButtons(index, count, onMove)
    } else {
        dragHandle()
    }
}

@Composable
private fun TvMoveButtons(
    index: Int,
    count: Int,
    onMove: (from: Int, to: Int) -> Unit,
) {
    val requester = remember { BringIntoViewRequester() }
    val scope = rememberCoroutineScope()
    fun move(to: Int) {
        onMove(index, to)
        scope.launch {
            withFrameNanos {}
            requester.bringIntoView()
        }
    }
    Row(Modifier.bringIntoViewRequester(requester)) {
        MoveButton(MaterialSymbols.Rounded.ArrowUpward, MR.strings.src_move_up, index > 0) { move(index - 1) }
        MoveButton(MaterialSymbols.Rounded.ArrowDownward, MR.strings.src_move_down, index < count - 1) {
            move(index + 1)
        }
    }
}

@Composable
private fun MoveButton(icon: ImageVector, label: StringResource, canMove: Boolean, onClick: () -> Unit) {
    // Stays focusable at the end of the list: disabling the focused button would leave the remote with no focus.
    IconButton(
        onClick = { if (canMove) onClick() },
        modifier = if (canMove) Modifier else Modifier.semantics { disabled() },
    ) {
        Icon(icon, stringResource(label), Modifier.alpha(if (canMove) 1f else 0.38f))
    }
}
