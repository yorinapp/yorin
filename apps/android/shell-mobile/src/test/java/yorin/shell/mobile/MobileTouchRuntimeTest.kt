package yorin.shell.mobile

import android.app.Application
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.click
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.core.screen.Screen
import com.github.takahirom.roborazzi.captureRoboImage
import eu.kanade.presentation.player.PlayerHudAction
import eu.kanade.presentation.player.PlayerSystemControls
import eu.kanade.presentation.player.TouchPlayerControls
import eu.kanade.presentation.reader.ReaderHudAction
import eu.kanade.presentation.reader.appbars.ReaderHudRenderer
import eu.kanade.presentation.reader.appbars.RegularBarsState
import eu.kanade.presentation.reader.appbars.TouchReaderOverlay
import eu.kanade.presentation.reader.components.ChapterNavigatorType
import eu.kanade.tachiyomi.ui.player.PlayerPhase
import eu.kanade.tachiyomi.ui.player.PlayerPosition
import eu.kanade.tachiyomi.ui.player.PlayerState
import eu.kanade.tachiyomi.ui.reader.setting.ReaderBarButton
import eu.kanade.tachiyomi.ui.reader.setting.ReaderOrientation
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.flow.MutableStateFlow
import mihon.app.di.FeatureRuntimeGraph
import mihon.core.metro.GraphProvider
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.StremioAddonManager
import org.junit.Assert.assertEquals
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import tachiyomi.presentation.core.components.material.Scaffold
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.components.YorinRow
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.YorinTheme
import yorin.navigation.Route

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w411dp-h891dp-xxhdpi")
class MobileTouchRuntimeTest {
    @get:Rule
    val compose = createComposeRule()

    private fun phone(content: @Composable () -> Unit) {
        compose.setContent {
            YorinTheme(capabilities = DeviceCapabilities.MobileDefault, colorScheme = darkColorScheme()) {
                Box(Modifier.fillMaxSize().background(Color.Black), contentAlignment = Alignment.Center) {
                    content()
                }
            }
        }
    }

    private fun capture(name: String) {
        compose.onRoot().captureRoboImage("src/test/snapshots/images/$name.png")
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun mobileTouchPlayerControlsRenderAndDispatchActions() {
        val actions = mutableListOf<PlayerHudAction>()
        val system = object : PlayerSystemControls {
            override var brightness = 0.6f
            override var volume = 0.5f
            override val maxVolume = 1f
        }
        phone {
            Box(Modifier.fillMaxSize(), contentAlignment = Alignment.Center) {
                Skyline(Modifier.fillMaxWidth().aspectRatio(16f / 9f))
                TouchPlayerControls(
                    state = PlayerState(title = "Nightfall", single = true, phase = PlayerPhase.PLAYING),
                    position = PlayerPosition(positionMs = 532_000, durationMs = 1_440_000, bufferedMs = 610_000),
                    system = system,
                    stepSeconds = 10,
                    fullscreen = true,
                    controlsVisible = true,
                    showChrome = true,
                    canEnterPip = true,
                    onAction = { actions += it },
                    onVisibilityChange = {},
                    onScrubbing = {},
                )
            }
        }
        for (label in listOf("Pause", "Lock controls", "Picture in picture", "Fit")) {
            compose.onNodeWithContentDescription(label).assertIsDisplayed()
        }
        capture("mobile-touch-player-hud")
        compose.onNodeWithContentDescription("Pause").performTouchInput { click() }
        compose.onNodeWithContentDescription("Picture in picture").performTouchInput { click() }
        compose.runOnIdle { assertEquals(listOf(PlayerHudAction.TogglePlayPause, PlayerHudAction.EnterPip), actions) }
    }

    class ReaderApplication : Application(), GraphProvider<FeatureRuntimeGraph> {
        override val graph by lazy {
            val addonManager = mockk<StremioAddonManager> {
                every { addons } returns MutableStateFlow<List<InstalledAddon>?>(emptyList())
            }
            mockk<FeatureRuntimeGraph> {
                every { stremioAddonManager } returns addonManager
                every { readerHudRenderer } returns ReaderHudRenderer { state, action ->
                    TouchReaderOverlay(state, action)
                }
            }
        }
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun mobileTouchReaderOverlayRenderAndDispatchActions() {
        val actions = mutableListOf<ReaderHudAction>()
        val state = RegularBarsState(
            visible = true,
            mangaTitle = "Nightfall",
            chapterTitle = "Chapter 7",
            bookmarked = false,
            isHttpSource = true,
            extraActions = emptyList(),
            chapterNavigatorType = ChapterNavigatorType.HORIZONTAL_RTL,
            verticalNavigatorHeight = 1f,
            enabledNext = true,
            enabledPrevious = true,
            currentPage = 3,
            totalPages = 24,
            readingMode = ReadingMode.RIGHT_TO_LEFT,
            orientation = ReaderOrientation.PORTRAIT,
            cropEnabled = false,
            canMakeCard = true,
            autoScrolling = null,
            showSlider = true,
            showChapterButtons = true,
            showRotationLock = true,
            showCrop = true,
            barButtons = listOf(
                ReaderBarButton.READING_MODE,
                ReaderBarButton.ROTATION_LOCK,
                ReaderBarButton.CROP_BORDERS,
                ReaderBarButton.AUTO_SCROLL,
                ReaderBarButton.SCREENSHOT,
            ),
        )
        phone {
            Column(
                Modifier.fillMaxWidth().aspectRatio(0.7f).background(Color.White).padding(16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Skyline(Modifier.fillMaxWidth().weight(1f), monochrome = true)
                Skyline(Modifier.fillMaxWidth().weight(2f), monochrome = true)
            }
            TouchReaderOverlay(state) { actions += it }
        }
        for (label in listOf("Rotation", "Screenshot", "Crop borders")) {
            compose.onNodeWithContentDescription(label).assertIsDisplayed()
        }
        capture("mobile-touch-reader-hud")
        compose.onNodeWithContentDescription("Rotation").performTouchInput { click() }
        compose.onNodeWithContentDescription("Screenshot").performTouchInput { click() }
        compose.onNodeWithText("Long screenshot").performTouchInput { click() }
        compose.runOnIdle {
            assertEquals(listOf(ReaderHudAction.OpenRotation, ReaderHudAction.CaptureLongScreenshot), actions)
        }
    }

    @Test
    fun mobileNavigationRootPushesRoutesWithoutTvWrappers() {
        val registry = MobileRouteRegistry(::Destination)
        phone {
            MobileNavigationRoot(registry.resolve(Route.Home()), registry) { navigator ->
                val screen = navigator.lastItem
                check(screen is Destination)
                screen.Content()
            }
        }
        for ((button, title) in listOf("Settings" to "Settings", "Nightfall" to "Manga 42")) {
            compose.onNodeWithText("Home").assertIsDisplayed()
            compose.onNodeWithText(button).performTouchInput { click() }
            compose.onNodeWithText("Home").assertDoesNotExist()
            compose.onNodeWithText(title).assertIsDisplayed()
            compose.onNodeWithText("Back").performTouchInput { click() }
            compose.onNodeWithText("Home").assertIsDisplayed()
        }
        capture("mobile-navigation-root")
    }

    private data class Destination(val route: Route) : Screen {
        override val key = route.toString()

        @Composable
        override fun Content() {
            val navigator = checkNotNull(LocalAppNavigator.current)
            val title = when (route) {
                is Route.Home -> "Home"
                is Route.Settings -> "Settings"
                is Route.MangaDetail -> "Manga ${route.mangaId}"
                else -> error("Unexpected route: $route")
            }
            Scaffold(topBar = { TopAppBar(title = { Text(title) }) }) { padding ->
                Column(Modifier.padding(padding).padding(16.dp)) {
                    if (route is Route.Home) {
                        Skyline(Modifier.fillMaxWidth().aspectRatio(1.5f))
                        YorinRow("Nightfall", { navigator.push(Route.MangaDetail(42L)) }, subtitle = "Chapter 7")
                        YorinRow("Settings", { navigator.push(Route.Settings()) })
                    } else {
                        YorinRow("Back", { navigator.pop() })
                    }
                }
            }
        }
    }
}

@Composable
private fun Skyline(modifier: Modifier, monochrome: Boolean = false) {
    Canvas(modifier) {
        val sky = if (monochrome) listOf(Color.DarkGray, Color.White) else listOf(Color(0xFF372961), Color(0xFFFF986B))
        val light = if (monochrome) Color.White else Color(0xFFFFE5AD)
        val ink = if (monochrome) Color.Black else Color(0xFF13132C)
        drawRect(Brush.verticalGradient(sky, endY = size.height * 0.7f))
        drawCircle(light, size.height * 0.15f, Offset(size.width * 0.72f, size.height * 0.32f))
        val block = size.width / 17
        repeat(17) { i ->
            val top = size.height * (0.42f + (i * 7 % 11) * 0.04f)
            drawRect(ink, Offset(block * i, top), Size(block, size.height - top))
            repeat(8) { floor ->
                val y = top + block * (0.3f + floor * 0.5f)
                if (y < size.height - block && (floor + i) % 3 != 0) {
                    drawRect(light, Offset(block * (i + 0.2f), y), Size(block * 0.6f, block * 0.1f))
                }
            }
        }
    }
}
