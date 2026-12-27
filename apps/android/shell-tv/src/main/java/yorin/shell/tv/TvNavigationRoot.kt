package yorin.shell.tv

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import androidx.compose.runtime.staticCompositionLocalOf
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.NavigatorDisposeBehavior
import eu.kanade.presentation.util.VoyagerAppNavigator
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.AppNavigator

internal val LocalTvRouteRegistry = staticCompositionLocalOf<TvRouteRegistry?> { null }

@Composable
fun TvNavigationRoot(
    rootScreen: Screen,
    registry: TvRouteRegistry,
    onNavigatorReady: @Composable (Navigator, AppNavigator) -> Unit = { _, _ -> },
    transition: @Composable (Navigator) -> Unit,
) {
    Navigator(
        rootScreen,
        disposeBehavior = NavigatorDisposeBehavior(disposeNestedNavigators = false, disposeSteps = true),
    ) { navigator ->
        val appNavigator = remember(navigator, registry) { VoyagerAppNavigator(navigator, registry) }
        CompositionLocalProvider(
            LocalAppNavigator provides appNavigator,
            LocalTvRouteRegistry provides registry,
        ) {
            onNavigatorReady(navigator, appNavigator)
            transition(navigator)
        }
    }
}
