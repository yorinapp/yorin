package yorin.shell.tv

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.ripple
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.unit.dp
import androidx.tv.material3.NavigationDrawerItemDefaults
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.core.screen.uniqueScreenKey
import cafe.adriel.voyager.navigator.Navigator
import kotlinx.coroutines.delay
import mihon.feature.tv.TvBackground
import tachiyomi.presentation.core.components.material.LocalTvSideMenu
import tachiyomi.presentation.core.util.LocalTvFocusMemory
import tachiyomi.presentation.core.util.rememberTvFocusMemory
import tachiyomi.presentation.core.util.tvFreshPress
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.AppNavigator
import yorin.navigation.Route

// Collapsed drawer item, its horizontal padding and the gap to the page.
val TvRailContentStart = 20.dp + NavigationDrawerItemDefaults.CollapsedDrawerItemWidth + 12.dp + 24.dp

class TvUtilityHostScreen(val root: Screen, private val showSideMenuOffset: Boolean = false) : Screen {
    override val key = uniqueScreenKey

    @Composable
    override fun Content() {
        TvEmbeddedUtilityHost(root, showSideMenuOffset)
    }
}

private class UtilityAppNavigator(
    private val navigator: Navigator,
    private val registry: TvRouteRegistry,
    private val parent: AppNavigator,
) : AppNavigator by parent {
    override fun push(route: Route) {
        if (route.isUtilityRoute) navigator.push(registry.resolveUnwrapped(route)) else parent.push(route)
    }

    override fun replace(route: Route) {
        if (route.isUtilityRoute) navigator.replace(registry.resolveUnwrapped(route)) else parent.replace(route)
    }

    override fun pop(): Boolean = if (navigator.canPop) navigator.pop() else parent.pop()
}

@Composable
fun TvEmbeddedUtilityHost(root: Screen, showSideMenuOffset: Boolean = true) {
    val focus = remember { FocusRequester() }
    val start = if (showSideMenuOffset) TvRailContentStart - 8.dp else 0.dp
    CompositionLocalProvider(LocalTvSideMenu provides showSideMenuOffset) {
        Navigator(root) { navigator ->
            val parentAppNavigator = LocalAppNavigator.current
            val registry = LocalTvRouteRegistry.current
            val scopedAppNavigator = remember(navigator, registry, parentAppNavigator) {
                if (parentAppNavigator != null && registry != null) {
                    UtilityAppNavigator(navigator, registry, parentAppNavigator)
                } else {
                    parentAppNavigator
                }
            }
            var skipEntry by remember { mutableStateOf(showSideMenuOffset) }
            var inside by remember { mutableStateOf(false) }
            val screen = navigator.lastItem
            Box(
                Modifier
                    .fillMaxSize()
                    .background(TvBackground)
                    .padding(start = start)
                    .tvFreshPress(screen.key)
                    .focusRequester(focus)
                    .onFocusChanged { inside = it.hasFocus }
                    .focusGroup(),
            ) {
                navigator.saveableState("currentScreen", screen) {
                    val memory = rememberTvFocusMemory()
                    LaunchedEffect(memory) {
                        // The rail moves focus into the first page itself.
                        if (skipEntry) {
                            skipEntry = false
                            return@LaunchedEffect
                        }
                        // The row we left may not be composed until its data loads.
                        repeat(20) {
                            if (memory.last != null && memory.restore()) return@LaunchedEffect
                            if (!inside) {
                                withFrameNanos {}
                                focus.requestFocus()
                            } else if (memory.last == null) {
                                return@LaunchedEffect
                            }
                            delay(50)
                        }
                    }
                    CompositionLocalProvider(
                        LocalIndication provides ripple(),
                        LocalTvFocusMemory provides memory,
                        LocalAppNavigator provides scopedAppNavigator,
                    ) {
                        screen.Content()
                    }
                }
            }
        }
    }
}
