package yorin.designsystem

import android.graphics.Canvas
import android.graphics.drawable.RippleDrawable
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.captureToImage
import androidx.compose.ui.test.hasText
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performClick
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.performTouchInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import androidx.compose.ui.unit.dp
import com.github.takahirom.roborazzi.captureRoboImage
import com.github.takahirom.roborazzi.captureScreenRoboImage
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import org.robolectric.annotation.Implementation
import org.robolectric.annotation.Implements
import org.robolectric.annotation.ReflectorObject
import org.robolectric.shadows.ShadowDrawable
import org.robolectric.shadows.ShadowLooper
import org.robolectric.util.reflector.Direct
import org.robolectric.util.reflector.ForType
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.TwoPanelBox
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.components.YorinButton
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.components.YorinRow
import yorin.designsystem.components.YorinSheet
import yorin.designsystem.components.YorinSlider
import yorin.designsystem.components.YorinTextField
import yorin.designsystem.theme.YorinTheme
import java.time.Duration

// Run the real ripple on Robolectric's main looper instead of the wall-clock RenderThread.
@Implements(RippleDrawable::class)
class ClockedRipple : ShadowDrawable() {
    @ForType(RippleDrawable::class)
    interface Ripple {
        fun setForceSoftware(force: Boolean)

        @Direct
        fun draw(canvas: Canvas)
    }

    @ReflectorObject
    lateinit var ripple: Ripple

    @Implementation
    protected fun draw(canvas: Canvas) {
        ripple.setForceSoftware(true)
        ripple.draw(canvas)
    }
}

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w1280dp-h720dp-xhdpi")
class YorinPrimitivesScreenshotTest {
    @get:Rule
    val compose = createComposeRule()

    @Test
    @Config(shadows = [ClockedRipple::class])
    fun dpadControls() = controls(DeviceCapabilities.TvDefault)

    @Test
    @Config(sdk = [34], qualifiers = "w411dp-h891dp-xxhdpi", shadows = [ClockedRipple::class])
    fun touchControls() = controls(DeviceCapabilities.MobileDefault)

    @Test
    fun dpadOverlays() = overlays(DeviceCapabilities.TvDefault)

    @Test
    @Config(sdk = [34], qualifiers = "w411dp-h891dp-xxhdpi")
    fun touchOverlays() = overlays(DeviceCapabilities.MobileDefault)

    private fun file(device: DeviceCapabilities, state: String) =
        "src/test/snapshots/images/${device.inputProfile.name.lowercase()}-$state.png"

    private fun controls(device: DeviceCapabilities) {
        var enabled by mutableStateOf(true)
        var useKeyboard by mutableStateOf(false)
        compose.setContent {
            YorinTheme(device, darkColorScheme(primary = Color(0xFF8ECCFF))) {
                val mode = LocalInputModeManager.current
                LaunchedEffect(mode, useKeyboard) {
                    if (useKeyboard) mode.requestInputMode(InputMode.Keyboard)
                }
                Scaffold(topBar = { TopAppBar(title = { Text("Reader") }) }) { padding ->
                    Column(
                        Modifier.padding(padding).widthIn(max = 600.dp).padding(16.dp),
                        verticalArrangement = Arrangement.spacedBy(16.dp),
                    ) {
                        YorinButton({}, Modifier.testTag("button"), enabled) { Text("Apply") }
                        YorinRow(
                            "Page layout",
                            {},
                            Modifier.testTag("row").background(MaterialTheme.colorScheme.surfaceContainer),
                            subtitle = "Automatically fit pages to the display",
                            enabled = enabled,
                        )
                        YorinTextField("Night", {}, Modifier.fillMaxWidth().testTag("field"), enabled, label = "Preset")
                        Text("Brightness")
                        YorinSlider(0.6f, {}, Modifier.testTag("slider"), enabled)
                        var index by remember { mutableIntStateOf(0) }
                        SegmentedPicker(
                            listOf("Page", "Strip", "Spread"),
                            index,
                            { index = it },
                            selectOnFocus = true,
                            enabled = enabled,
                        )
                    }
                }
            }
        }
        fun settleRipple() {
            // Android starts the enter and exit animations on the first draw after each event.
            compose.onRoot().captureToImage()
            ShadowLooper.shadowMainLooper().idleFor(Duration.ofMillis(500))
            compose.waitForIdle()
        }
        fun capture(state: String, pressed: Boolean = false) {
            compose.mainClock.advanceTimeBy(250)
            if (pressed) settleRipple()
            compose.onRoot().captureRoboImage(file(device, state))
        }
        capture("idle")
        compose.runOnIdle { useKeyboard = true }
        for (tag in listOf("button", "row", "field", "slider", "tabs")) {
            val node = if (tag == "tabs") {
                if (device.isDpad) {
                    compose.onNodeWithText("Page").requestFocus().performKeyInput { pressKey(Key.DirectionRight) }
                }
                compose.onNodeWithText("Strip")
            } else {
                compose.onNodeWithTag(tag)
            }
            if (!(tag == "tabs" && device.isDpad)) node.requestFocus()
            node.assertIsFocused()
            capture("$tag-focused")
            if (device.isDpad && tag != "slider") {
                node.performKeyInput { keyDown(Key.DirectionCenter) }
                capture("$tag-pressed", pressed = true)
                node.performKeyInput { keyUp(Key.DirectionCenter) }
            } else {
                node.performTouchInput { down(center) }
                capture("$tag-pressed", pressed = true)
                node.performTouchInput { up() }
            }
            compose.mainClock.advanceTimeBy(1_000)
            settleRipple()
        }
        compose.runOnIdle { enabled = false }
        capture("disabled")
    }

    @OptIn(com.github.takahirom.roborazzi.ExperimentalRoborazziApi::class)
    private fun overlays(device: DeviceCapabilities) {
        var overlay by mutableStateOf("dialog")
        compose.setContent {
            YorinTheme(device, darkColorScheme(primary = Color(0xFF8ECCFF))) {
                val mode = LocalInputModeManager.current
                LaunchedEffect(mode) { if (device.isDpad) mode.requestInputMode(InputMode.Keyboard) }
                Box(Modifier.fillMaxSize()) {
                    Scaffold(topBar = { TopAppBar(title = { Text("Settings") }) }) { padding ->
                        TwoPanelBox(
                            startContent = { SettingsList("Library") },
                            endContent = { SettingsList("Appearance") },
                            modifier = Modifier.padding(padding),
                        )
                    }
                    when (overlay) {
                        "dialog" -> AlertDialog(
                            onDismissRequest = {},
                            title = { Text("Restore defaults?") },
                            text = { Text("Your custom reading preferences will be reset on this device.") },
                            confirmButton = { YorinButton({}) { Text("Restore") } },
                            dismissButton = { TextButton({}) { Text("Cancel") } },
                        )
                        "sheet" -> YorinSheet(onDismissRequest = {}) {
                            Text(
                                "Reading mode",
                                Modifier.padding(16.dp),
                                style = MaterialTheme.typography.headlineSmall,
                            )
                            listOf("Left to right", "Right to left", "Vertical", "Webtoon").forEach {
                                YorinRow(it, {})
                            }
                        }
                    }
                }
            }
        }
        for (state in listOf("dialog", "sheet", "select")) {
            compose.runOnIdle { overlay = state }
            if (state == "select") {
                val anchor = compose.onNodeWithText("Color theme")
                if (device.isDpad) {
                    anchor.requestFocus().performKeyInput { pressKey(Key.DirectionCenter) }
                } else {
                    anchor.performClick()
                }
                compose.onNodeWithText("Sunrise").assertExists()
                if (device.isDpad) {
                    compose.onNode(hasText("Midnight") and !hasText("Color theme")).assertIsFocused()
                }
            }
            compose.mainClock.advanceTimeBy(400)
            compose.waitForIdle()
            captureScreenRoboImage(file(device, state))
        }
    }

    @Composable
    private fun SettingsList(heading: String) {
        val accents = listOf(Color(0xFF007AFF), Color(0xFFFF375F), Color(0xFF30B0C7), Color(0xFFAF52DE))
        Column(Modifier.padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
            Text(heading, style = MaterialTheme.typography.headlineSmall)
            if (heading == "Appearance") {
                val themes = listOf("Midnight", "Sunrise", "Forest", "Ocean")
                var selected by remember { mutableStateOf(themes.first()) }
                var expanded by remember { mutableStateOf(false) }
                Box {
                    YorinRow("Color theme", { expanded = true }, subtitle = selected)
                    YorinDropdownMenu(expanded, onDismissRequest = { expanded = false }) {
                        themes.forEach { theme ->
                            YorinDropdownMenuItem(
                                label = theme,
                                selected = theme == selected,
                                onClick = {
                                    selected = theme
                                    expanded = false
                                },
                            )
                        }
                    }
                }
            }
            val items = listOf("Reader", "Downloads", "Tracking", "Navigation", "Privacy", "Backups", "Advanced")
            items.forEachIndexed { index, item ->
                val accent = accents[index % accents.size]
                YorinRow(
                    item,
                    {},
                    Modifier.background(accent.copy(alpha = 0.23f), RoundedCornerShape(12.dp)),
                    subtitle = "Configure ${item.lowercase()} options",
                    leading = { Box(Modifier.size(32.dp).background(accent, RoundedCornerShape(8.dp))) },
                )
            }
        }
    }
}
