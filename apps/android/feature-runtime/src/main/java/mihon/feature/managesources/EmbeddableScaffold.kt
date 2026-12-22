package mihon.feature.managesources

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import tachiyomi.presentation.core.components.material.Scaffold

/**
 * A page's own scaffold, or, [embedded] as a tab of the Extensions page, only its content and snackbars: the page
 * around it has the bar.
 */
@Composable
fun EmbeddableScaffold(
    embedded: Boolean,
    topBar: @Composable () -> Unit,
    snackbarHost: @Composable () -> Unit = {},
    content: @Composable (PaddingValues) -> Unit,
) {
    if (embedded) {
        Box(Modifier.fillMaxSize()) {
            content(PaddingValues())
            Box(Modifier.align(Alignment.BottomCenter)) { snackbarHost() }
        }
    } else {
        Scaffold(topBar = { topBar() }, snackbarHost = snackbarHost, content = content)
    }
}
