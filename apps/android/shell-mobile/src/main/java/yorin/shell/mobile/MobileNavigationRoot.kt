package yorin.shell.mobile

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.remember
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.NavigatorDisposeBehavior
import eu.kanade.presentation.util.VoyagerAppNavigator
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.AppNavigator

@Composable
fun MobileNavigationRoot(
    rootScreen: Screen,
    registry: MobileRouteRegistry,
    onNavigatorReady: @Composable (Navigator, AppNavigator) -> Unit = { _, _ -> },
    transition: @Composable (Navigator) -> Unit,
) {
    Navigator(
        rootScreen,
        disposeBehavior = NavigatorDisposeBehavior(disposeNestedNavigators = false, disposeSteps = true),
    ) { navigator ->
        val appNavigator = remember(navigator, registry) { VoyagerAppNavigator(navigator, registry) }
        CompositionLocalProvider(LocalAppNavigator provides appNavigator) {
            onNavigatorReady(navigator, appNavigator)
            transition(navigator)
        }
    }
}
