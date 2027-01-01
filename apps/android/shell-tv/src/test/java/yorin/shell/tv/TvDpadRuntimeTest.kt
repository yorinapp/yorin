package yorin.shell.tv

import android.app.Application
import androidx.activity.OnBackPressedDispatcher
import androidx.activity.compose.LocalOnBackPressedDispatcherOwner
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.SideEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.runtime.staticCompositionLocalOf
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.layout.boundsInRoot
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.test.assertIsDisplayed
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.hasContentDescription
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithContentDescription
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import com.github.takahirom.roborazzi.captureRoboImage
import eu.kanade.presentation.player.DpadPlayerControls
import eu.kanade.presentation.player.DpadVideoInput
import eu.kanade.presentation.player.PlayerHudAction
import eu.kanade.presentation.reader.ReaderHudAction
import eu.kanade.presentation.reader.appbars.DpadReaderOverlay
import eu.kanade.presentation.reader.appbars.RegularBarsState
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
import org.junit.Assert.assertSame
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.util.tvBackKey
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.components.YorinRow
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.YorinTheme
import yorin.navigation.Route

@RunWith(RobolectricTestRunner::class)
@Config(sdk = [34], qualifiers = "w1280dp-h720dp-xhdpi")
class TvDpadRuntimeTest {
    @get:Rule
    val compose = createComposeRule()

    private fun tv(content: @Composable () -> Unit) {
        compose.setContent {
            YorinTheme(DeviceCapabilities.TvDefault, darkColorScheme()) {
                val mode = LocalInputModeManager.current
                LaunchedEffect(mode) { mode.requestInputMode(InputMode.Keyboard) }
                Box(
                    Modifier.fillMaxSize().background(Color.Black).tvBackKey(),
                    contentAlignment = Alignment.Center,
                ) {
                    content()
                }
            }
        }
    }

    private fun press(key: Key) {
        compose.onRoot().performKeyInput { pressKey(key) }
    }

    private fun capture(name: String) {
        compose.onRoot().captureRoboImage("src/test/snapshots/images/$name.png")
    }

    class ReaderApplication : Application(), GraphProvider<FeatureRuntimeGraph> {
        override val graph by lazy {
            val addonManager = mockk<StremioAddonManager> {
                every { addons } returns MutableStateFlow<List<InstalledAddon>?>(emptyList())
            }
            mockk<FeatureRuntimeGraph> {
                every { stremioAddonManager } returns addonManager
                every { readerHudRenderer } returns DpadReaderOverlay
            }
        }
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun tvDpadPlayerControlsRenderNavigateAndDispatchActions() {
        val actions = mutableListOf<PlayerHudAction>()
        val input = DpadVideoInput()
        val state = PlayerState(title = "Nightfall", single = true, phase = PlayerPhase.PLAYING)
        val position = PlayerPosition(positionMs = 532_000, durationMs = 1_440_000, bufferedMs = 610_000)
        tv {
            Box(Modifier.fillMaxSize()) {
                Skyline(Modifier.fillMaxSize())
                DpadPlayerControls(
                    input = input,
                    state = state,
                    position = position,
                    seekSeconds = 10,
                    showChrome = true,
                    loading = false,
                    sheet = null,
                    overlayFocus = null,
                    aboveBar = null,
                    canOpenTitle = false,
                    onAction = { actions += it },
                    onHide = {},
                    onInteract = {},
                    onScrubbing = {},
                )
            }
        }
        compose.onNodeWithContentDescription("Pause").assertIsDisplayed().assertIsFocused()
        capture("tv-dpad-player-hud")
        press(Key.DirectionCenter)
        compose.runOnIdle { assertEquals(listOf(PlayerHudAction.TogglePlayPause), actions) }

        val expected = mutableListOf<PlayerHudAction>(PlayerHudAction.TogglePlayPause)
        for (target in listOf(522_000L, 542_000L)) {
            press(Key.DirectionRight)
            compose.onNode(hasContentDescription("10") and isFocused()).assertIsDisplayed()
            compose.runOnIdle { assertEquals(expected, actions) }
            press(Key.DirectionCenter)
            expected += PlayerHudAction.SeekTo(target)
            compose.runOnIdle { assertEquals(expected, actions) }
        }
    }

    private val readerState = RegularBarsState(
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
        orientation = ReaderOrientation.LANDSCAPE,
        cropEnabled = false,
        canMakeCard = true,
        autoScrolling = false,
        showSlider = true,
        showChapterButtons = true,
        showRotationLock = false,
        showCrop = true,
        barButtons = listOf(
            ReaderBarButton.READING_MODE,
            ReaderBarButton.TRANSLATE,
            ReaderBarButton.CROP_BORDERS,
            ReaderBarButton.AUTO_SCROLL,
        ),
    )

    @Composable
    private fun Reader(state: RegularBarsState, onAction: (ReaderHudAction) -> Unit) {
        Skyline(
            Modifier.fillMaxHeight().aspectRatio(0.7f).background(Color.White).padding(16.dp),
            monochrome = true,
        )
        DpadReaderOverlay.Render(state, onAction)
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun tvDpadReaderOverlayRenderNavigateWithoutLayoutJumpAndDispatch() {
        val actions = mutableListOf<ReaderHudAction>()
        tv { Reader(readerState) { actions += it } }
        compose.onNodeWithContentDescription("Page 3 of 24").assertIsDisplayed().assertIsFocused()
        press(Key.DirectionDown)
        compose.onNodeWithContentDescription("Reading mode").assertIsDisplayed().assertIsFocused()
        val crop = compose.onNodeWithContentDescription("Crop borders").assertIsDisplayed()
        val settings = compose.onNodeWithContentDescription("Settings").assertIsDisplayed()

        // The focused icon scales by 10%; its layout column and the next button must stay put.
        fun cropSlot() = checkNotNull(crop.fetchSemanticsNode().layoutInfo.coordinates.parentLayoutCoordinates)
            .boundsInRoot()

        val slotBefore = cropSlot()
        val before = settings.fetchSemanticsNode().boundsInRoot
        press(Key.DirectionRight)
        compose.onNodeWithContentDescription("Translate pages").assertIsFocused()
        compose.mainClock.autoAdvance = false
        press(Key.DirectionRight)
        crop.assertIsFocused()
        repeat(2) {
            compose.mainClock.advanceTimeBy(75, ignoreFrameDuration = true)
            compose.waitForIdle()
            assertEquals(slotBefore, cropSlot())
            assertEquals(before, settings.fetchSemanticsNode().boundsInRoot)
        }
        compose.mainClock.autoAdvance = true
        capture("tv-dpad-reader-hud")
        press(Key.DirectionCenter)
        compose.runOnIdle { assertEquals(listOf(ReaderHudAction.ToggleCropBorders), actions) }
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun tvDpadReaderOverlayScrubberRespectsRtlAndDispatchesSeek() {
        val actions = mutableListOf<ReaderHudAction>()
        var currentPage by mutableIntStateOf(8)
        tv {
            Reader(readerState.copy(currentPage = currentPage)) { action ->
                actions += action
                if (action is ReaderHudAction.SeekPage) currentPage = action.page + 1
            }
        }
        compose.onNodeWithContentDescription("Page 8 of 24").assertIsDisplayed().assertIsFocused()
        capture("tv-dpad-reader-hud-scrubber")
        press(Key.DirectionLeft)
        compose.onNodeWithContentDescription("Page 9 of 24").assertIsFocused()
        val expected = mutableListOf<ReaderHudAction>(ReaderHudAction.SeekPage(8), ReaderHudAction.FinishSeek)
        compose.runOnIdle { assertEquals(expected, actions) }
        press(Key.DirectionRight)
        compose.onNodeWithContentDescription("Page 8 of 24").assertIsFocused()
        expected += ReaderHudAction.SeekPage(7)
        expected += ReaderHudAction.FinishSeek
        compose.runOnIdle { assertEquals(expected, actions) }
        press(Key.DirectionUp)
        compose.onNodeWithContentDescription("Bookmark chapter").assertIsFocused()
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun tvDpadReaderOverlayHandlesSinglePageDisabledChaptersAndEmptyBar() {
        val actions = mutableListOf<ReaderHudAction>()
        val state = readerState.copy(
            currentPage = 1,
            totalPages = 1,
            showSlider = true,
            enabledPrevious = false,
            enabledNext = false,
            barButtons = emptyList(),
        )
        tv { Reader(state) { actions += it } }
        compose.onNodeWithContentDescription("Page 1 of 1").assertDoesNotExist()
        compose.onNodeWithContentDescription("Chapters").assertIsDisplayed().assertIsFocused()
        compose.onNodeWithContentDescription("Previous chapter").assertIsDisplayed().assertIsNotEnabled()
        compose.onNodeWithContentDescription("Next chapter").assertIsDisplayed().assertIsNotEnabled()
        press(Key.DirectionCenter)
        compose.runOnIdle { assertEquals(listOf(ReaderHudAction.OpenChapters), actions) }
    }

    @Test
    @Config(application = ReaderApplication::class)
    fun tvDpadReaderOverlayActiveStatesAndTranslateDispatch() {
        val actions = mutableListOf<ReaderHudAction>()
        val state = readerState.copy(showSlider = false, bookmarked = true, translated = true, cropEnabled = true)
        tv { Reader(state) { actions += it } }
        compose.onNodeWithContentDescription("Reading mode").assertIsFocused()
        press(Key.DirectionRight)
        compose.onNodeWithContentDescription("Translate pages").assertIsFocused()
        compose.mainClock.advanceTimeBy(180)
        capture("tv-dpad-reader-hud-translate")
        press(Key.DirectionCenter)
        compose.runOnIdle { assertEquals(listOf(ReaderHudAction.OpenTranslate), actions) }
    }

    @Test
    fun tvNavigationRootUtilityHostFocusAndBackRestoration() {
        var utility: Navigator? = null
        val registry = TvRouteRegistry(::Destination)
        lateinit var root: Navigator
        lateinit var backDispatcher: OnBackPressedDispatcher
        tv {
            backDispatcher = LocalOnBackPressedDispatcherOwner.current!!.onBackPressedDispatcher
            CompositionLocalProvider(LocalUtilityNavigatorCapture provides { utility = it }) {
                TvNavigationRoot(registry.resolve(Route.Home()), registry) { navigator ->
                    SideEffect { root = navigator }
                    val screen = navigator.lastItem
                    navigator.saveableState("currentScreen", screen) { screen.Content() }
                }
            }
        }

        fun verifyBack(captureHost: Boolean, back: () -> Unit) {
            compose.onNodeWithText("Home").assertIsDisplayed()
            compose.onNodeWithText("Settings").requestFocus().assertIsFocused()
            press(Key.DirectionCenter)
            val host = compose.runOnIdle { root.lastItem as TvUtilityHostScreen }
            assertEquals(Destination(Route.Settings()), host.root)

            fun backToSettings(row: String) {
                back()
                compose.mainClock.advanceTimeBy(250)
                compose.waitForIdle()
                compose.onNodeWithText("Settings").assertIsDisplayed()
                compose.runOnIdle { assertSame(host, root.lastItem) }
                compose.onNodeWithText(row).assertIsFocused()
            }

            compose.onNodeWithText("Settings").assertIsDisplayed()
            compose.onNodeWithText("General").assertIsFocused()
            press(Key.DirectionDown)
            compose.onNodeWithText("Nightfall").assertIsFocused()
            press(Key.DirectionDown)
            compose.onNodeWithText("Sources").assertIsFocused()
            press(Key.DirectionCenter)
            compose.onNodeWithText("Sources").assertIsDisplayed()
            compose.onNodeWithText("Back").assertIsFocused()
            compose.runOnIdle {
                assertSame(host, root.lastItem)
                assertEquals(
                    listOf(Destination(Route.Settings()), Destination(Route.Sources())),
                    checkNotNull(utility).items,
                )
            }
            if (captureHost) capture("tv-dpad-utility-host")
            backToSettings("Sources")

            press(Key.DirectionUp)
            compose.onNodeWithText("Nightfall").assertIsFocused()
            press(Key.DirectionCenter)
            compose.onNodeWithText("Manga 42").assertIsDisplayed()
            compose.runOnIdle { assertEquals(Destination(Route.MangaDetail(42L)), root.lastItem) }
            compose.onNodeWithText("Back").requestFocus().assertIsFocused()
            backToSettings("Nightfall")

            back()
            compose.onNodeWithText("Home").assertIsDisplayed()
            compose.runOnIdle { assertEquals(listOf(Destination(Route.Home())), root.items) }
        }

        verifyBack(captureHost = true) { compose.runOnIdle { backDispatcher.onBackPressed() } }
        verifyBack(captureHost = false) { press(Key.Back) }
    }

    private data class Destination(val route: Route) : Screen {
        override val key = route.toString()

        @Composable
        override fun Content() {
            val navigator = checkNotNull(LocalAppNavigator.current)
            val title = when (route) {
                is Route.Home -> "Home"
                is Route.Settings -> "Settings"
                is Route.Sources -> "Sources"
                is Route.MangaDetail -> "Manga ${route.mangaId}"
                else -> error("Unexpected route: $route")
            }
            Scaffold(topBar = { TopAppBar(title = { Text(title) }) }) { padding ->
                Column(Modifier.padding(padding).padding(16.dp)) {
                    when (route) {
                        is Route.Home -> YorinRow("Settings", { navigator.push(Route.Settings()) })
                        is Route.Settings -> {
                            YorinRow("General", {})
                            YorinRow("Nightfall", { navigator.push(Route.MangaDetail(42L)) }, subtitle = "Chapter 7")
                            YorinRow("Sources", { navigator.push(Route.Sources()) })
                        }
                        is Route.Sources -> {
                            val stack = LocalNavigator.currentOrThrow
                            val capture = LocalUtilityNavigatorCapture.current
                            SideEffect { capture(stack) }
                            YorinRow("Back", { error("Back should be driven by system Back") })
                        }
                        else -> YorinRow("Back", { error("Back should be driven by system Back") })
                    }
                }
            }
        }
    }
}

private val LocalUtilityNavigatorCapture = staticCompositionLocalOf<(Navigator) -> Unit> { {} }

@Composable
private fun Skyline(modifier: Modifier, monochrome: Boolean = false) {
    Canvas(modifier) {
        val sky = if (monochrome) listOf(Color.DarkGray, Color.White) else listOf(Color(0xFF372961), Color(0xFFFF986B))
        val ink = if (monochrome) Color.Black else Color(0xFF13132C)
        drawRect(Brush.verticalGradient(sky))
        drawCircle(Color.White, size.height * 0.12f, Offset(size.width * 0.72f, size.height * 0.28f))
        val block = size.width / 17
        repeat(17) { i ->
            val top = size.height * (0.42f + (i * 7 % 11) * 0.04f)
            drawRect(ink, Offset(block * i, top), Size(block, size.height - top))
        }
    }
}
