package yorin.shell.mobile

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier

@Composable
fun TouchPlayerHudContainer(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    TouchHudContainer(modifier, content)
}

@Composable
fun TouchReaderHudContainer(modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    TouchHudContainer(modifier, content)
}

@Composable
private fun TouchHudContainer(modifier: Modifier, content: @Composable () -> Unit) {
    Box(modifier.fillMaxSize().systemBarsPadding()) {
        content()
    }
}
