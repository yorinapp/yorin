package eu.kanade.tachiyomi.ui.setting

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.systemBars
import androidx.compose.foundation.layout.windowInsetsPadding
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
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.more.settings.screen.SettingsAdvancedScreen
import eu.kanade.presentation.more.settings.screen.SettingsAppearanceScreen
import eu.kanade.presentation.more.settings.screen.SettingsBrowseScreen
import eu.kanade.presentation.more.settings.screen.SettingsDataScreen
import eu.kanade.presentation.more.settings.screen.SettingsDownloadScreen
import eu.kanade.presentation.more.settings.screen.SettingsLibraryScreen
import eu.kanade.presentation.more.settings.screen.SettingsMainScreen
import eu.kanade.presentation.more.settings.screen.SettingsMediaScreen
import eu.kanade.presentation.more.settings.screen.SettingsReaderScreen
import eu.kanade.presentation.more.settings.screen.SettingsSearchScreen
import eu.kanade.presentation.more.settings.screen.SettingsSecurityScreen
import eu.kanade.presentation.more.settings.screen.SettingsTrackingScreen
import eu.kanade.presentation.more.settings.screen.SettingsTranslationScreen
import eu.kanade.presentation.more.settings.screen.SettingsWatchingScreen
import eu.kanade.presentation.more.settings.screen.about.AboutScreen
import eu.kanade.presentation.util.DefaultNavigatorScreenTransition
import eu.kanade.presentation.util.LocalBackPress
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.delay
import tachiyomi.presentation.core.components.TwoPanelBox
import tachiyomi.presentation.core.components.material.TvSafeInsets
import tachiyomi.presentation.core.util.isTabletUi
import yorin.designsystem.theme.LocalDeviceCapabilities

class SettingsScreen(
    private val destination: Int? = null,
) : Screen() {

    constructor(destination: Destination) : this(destination.id)

    @Composable
    override fun Content() {
        val parentNavigator = LocalNavigator.currentOrThrow
        if (!isTabletUi()) {
            Navigator(
                screen = destinationScreen() ?: SettingsMainScreen,
                onBackPressed = null,
            ) {
                val pop: () -> Unit = {
                    if (it.canPop) {
                        it.pop()
                    } else {
                        parentNavigator.pop()
                    }
                }
                CompositionLocalProvider(LocalBackPress provides pop) {
                    DefaultNavigatorScreenTransition(navigator = it)
                }
            }
        } else {
            Navigator(
                screen = destinationScreen() ?: SettingsAppearanceScreen,
                onBackPressed = null,
            ) {
                val insets = WindowInsets.systemBars.only(WindowInsetsSides.Horizontal)
                val dpad = !LocalDeviceCapabilities.current.supportsTouchGestures
                // On TV a screen opened or closed in the right pane takes its focus along, or the remote would land
                // in the list on the left. Not when the list on the left picked it: focus stays on the list.
                var inEnd by remember { mutableStateOf(false) }
                var endFocused by remember { mutableStateOf(false) }
                // Where focus was as the screen changed: the old screen's removal moves it right after.
                val fromEnd = remember(it.lastItem.key) { inEnd }
                val end = remember { FocusRequester() }
                val start = remember { FocusRequester() }
                // Back in the right pane goes to the list, not past it to the menu. A screen opened in the pane pops
                // first: the pane's own back handler, registered later, goes before this one.
                BackHandler(enabled = dpad && endFocused) { runCatching { start.requestFocus() } }
                LaunchedEffect(it.lastItem.key) {
                    if (!dpad || !fromEnd) return@LaunchedEffect
                    // Until it holds: during the transition the old screen still takes it, then goes with it.
                    var held = 0
                    repeat(30) {
                        withFrameNanos {}
                        if (endFocused) {
                            held++
                        } else {
                            held = 0
                            end.requestFocus()
                        }
                        if (held == 5) return@LaunchedEffect
                        delay(50)
                    }
                }
                TwoPanelBox(
                    modifier = Modifier
                        .windowInsetsPadding(insets)
                        .consumeWindowInsets(insets),
                    // On TV the panes share one set of safe margins: none between them.
                    startContent = {
                        val between = if (dpad) TvSafeInsets.only(WindowInsetsSides.End) else WindowInsets(0)
                        Box(
                            Modifier
                                .consumeWindowInsets(between)
                                .onFocusChanged { f -> if (f.hasFocus) inEnd = false }
                                .then(
                                    if (dpad) Modifier.focusRequester(start).focusRestorer().focusGroup() else Modifier,
                                ),
                        ) {
                            CompositionLocalProvider(LocalBackPress provides parentNavigator::pop) {
                                SettingsMainScreen.Content(twoPane = true)
                            }
                        }
                    },
                    endContent = {
                        val between = if (dpad) TvSafeInsets.only(WindowInsetsSides.Start) else WindowInsets(0)
                        Box(
                            Modifier
                                .consumeWindowInsets(between)
                                .onFocusChanged { f ->
                                    endFocused = f.hasFocus
                                    if (f.hasFocus) inEnd = true
                                }
                                .focusRequester(end)
                                .focusGroup(),
                        ) {
                            DefaultNavigatorScreenTransition(navigator = it)
                        }
                    },
                )
            }
        }
    }

    private fun destinationScreen() = when (destination) {
        Destination.About.id -> AboutScreen
        Destination.DataAndStorage.id -> SettingsDataScreen
        Destination.Tracking.id -> SettingsTrackingScreen
        Destination.Appearance.id -> SettingsAppearanceScreen
        Destination.Library.id -> SettingsLibraryScreen
        Destination.Reader.id -> SettingsReaderScreen
        Destination.Watching.id -> SettingsWatchingScreen
        Destination.Translation.id -> SettingsTranslationScreen
        Destination.Media.id -> SettingsMediaScreen
        Destination.Downloads.id -> SettingsDownloadScreen
        Destination.Browse.id -> SettingsBrowseScreen
        Destination.Security.id -> SettingsSecurityScreen
        Destination.Advanced.id -> SettingsAdvancedScreen
        Destination.Search.id -> SettingsSearchScreen()
        else -> null
    }

    sealed class Destination(val id: Int) {
        data object About : Destination(0)
        data object DataAndStorage : Destination(1)
        data object Tracking : Destination(2)
        data object Appearance : Destination(3)
        data object Library : Destination(4)
        data object Reader : Destination(5)
        data object Downloads : Destination(6)
        data object Browse : Destination(7)
        data object Security : Destination(8)
        data object Advanced : Destination(9)
        data object Search : Destination(10)
        data object Watching : Destination(11)
        data object Media : Destination(12)
        data object Translation : Destination(13)
    }
}
