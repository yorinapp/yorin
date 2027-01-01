package yorin.designsystem

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableFloatStateOf
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.asAndroidBitmap
import androidx.compose.ui.input.InputMode
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.platform.LocalInputModeManager
import androidx.compose.ui.platform.testTag
import androidx.compose.ui.test.assert
import androidx.compose.ui.test.assertIsFocused
import androidx.compose.ui.test.assertIsNotEnabled
import androidx.compose.ui.test.isFocused
import androidx.compose.ui.test.junit4.v2.createComposeRule
import androidx.compose.ui.test.onNodeWithTag
import androidx.compose.ui.test.onNodeWithText
import androidx.compose.ui.test.onRoot
import androidx.compose.ui.test.performKeyInput
import androidx.compose.ui.test.pressKey
import androidx.compose.ui.test.requestFocus
import com.google.zxing.BinaryBitmap
import com.google.zxing.RGBLuminanceSource
import com.google.zxing.common.HybridBinarizer
import com.google.zxing.qrcode.QRCodeReader
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith
import org.robolectric.RobolectricTestRunner
import org.robolectric.annotation.Config
import org.robolectric.annotation.GraphicsMode
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.TwoPanelBox
import yorin.core.capabilities.DeviceCapabilities
import yorin.designsystem.components.YorinButton
import yorin.designsystem.components.YorinRow
import yorin.designsystem.components.YorinSheetSurface
import yorin.designsystem.components.YorinSlider
import yorin.designsystem.components.qrImageBitmap
import yorin.designsystem.theme.YorinFocusTokens
import yorin.designsystem.theme.YorinTheme
import androidx.tv.material3.MaterialTheme as TvTheme

@RunWith(RobolectricTestRunner::class)
@GraphicsMode(GraphicsMode.Mode.NATIVE)
@Config(sdk = [34], qualifiers = "w1280dp-h720dp-xhdpi")
class YorinFocusBehaviorTest {
    @get:Rule
    val compose = createComposeRule()

    private fun screen(content: @Composable () -> Unit) {
        compose.setContent {
            YorinTheme(DeviceCapabilities.TvDefault, darkColorScheme()) {
                val mode = LocalInputModeManager.current
                LaunchedEffect(mode) { mode.requestInputMode(InputMode.Keyboard) }
                Column { content() }
            }
        }
    }

    private fun press(key: Key) {
        compose.onRoot().performKeyInput { pressKey(key) }
    }

    @Test
    fun sliderStepsAndExitsInBothDirections() {
        var value by mutableFloatStateOf(0.5f)
        screen {
            YorinRow("Above", {})
            YorinSlider(value, { value = it }, Modifier.testTag("slider"), steps = 9)
            YorinRow("Below", {})
        }
        compose.onNodeWithTag("slider").requestFocus().assertIsFocused()
        press(Key.DirectionRight)
        compose.runOnIdle { assertTrue(value > 0.5f) }
        press(Key.DirectionLeft)
        compose.runOnIdle { assertEquals(0.5f, value, 0.001f) }
        press(Key.DirectionDown)
        compose.onNodeWithText("Below").assertIsFocused()
        press(Key.DirectionUp)
        compose.onNodeWithTag("slider").assertIsFocused()
        press(Key.DirectionUp)
        compose.onNodeWithText("Above").assertIsFocused()
    }

    @Test
    fun tabsSelectOnFocus() {
        var index by mutableIntStateOf(0)
        screen { SegmentedPicker(listOf("Read", "Watch"), index, { index = it }, selectOnFocus = true) }
        compose.onNodeWithText("Read").requestFocus()
        press(Key.DirectionRight)
        compose.onNodeWithText("Watch").assertIsFocused()
        compose.runOnIdle { assertEquals(1, index) }
        press(Key.DirectionLeft)
        compose.runOnIdle { assertEquals(0, index) }
    }

    @Test
    fun disabledControlsAreSkippedAndNeverInvoked() {
        var clicks = 0
        screen {
            YorinRow("Start", {})
            YorinButton({ clicks++ }, enabled = false) { Text("Button") }
            YorinRow("Row", { clicks++ }, enabled = false)
            SegmentedPicker(listOf("Read", "Watch"), 0, { clicks++ }, selectOnFocus = true, enabled = false)
            YorinRow("End", { clicks += 10 })
        }
        compose.onNodeWithText("Start").requestFocus()
        press(Key.DirectionDown)
        compose.onNodeWithText("Button").assertIsNotEnabled().assert(!isFocused())
        compose.onNodeWithText("Row").assertIsNotEnabled().assert(!isFocused())
        compose.onNodeWithText("Read").assertIsNotEnabled().assert(!isFocused())
        compose.onNodeWithText("Watch").assertIsNotEnabled().assert(!isFocused())
        compose.onNodeWithText("End").assertIsFocused()
        press(Key.DirectionCenter)
        compose.runOnIdle { assertEquals(10, clicks) }
    }

    @Test
    fun sidePanelKeepsFocusInside() {
        screen {
            Box {
                YorinButton({}) { Text("Behind") }
                YorinSheetSurface({}) { YorinRow("Inside", {}) }
            }
        }
        compose.onNodeWithText("Inside").assertIsFocused()
        press(Key.DirectionLeft)
        compose.onNodeWithText("Inside").assertIsFocused()
    }

    @Test
    fun directionalNavigationCrossesPanes() {
        screen {
            TwoPanelBox(
                startContent = { YorinRow("List", {}) },
                endContent = { YorinRow("Detail", {}) },
            )
        }
        compose.onNodeWithText("List").requestFocus()
        press(Key.DirectionRight)
        compose.onNodeWithText("Detail").assertIsFocused()
        press(Key.DirectionLeft)
        compose.onNodeWithText("List").assertIsFocused()
    }

    @Test
    fun bothMaterialThemesShareDpadTokens() {
        screen {
            val colors = MaterialTheme.colorScheme
            val tvColors = TvTheme.colorScheme
            assertEquals(YorinFocusTokens.TvBackgroundColor, colors.background)
            assertEquals(colors.primary, tvColors.primary)
            assertEquals(colors.onPrimary, tvColors.onPrimary)
            assertEquals(colors.surface, tvColors.surface)
            assertEquals(colors.onSurface, tvColors.onSurface)
            assertEquals(MaterialTheme.typography.bodyLarge, TvTheme.typography.bodyLarge)
            assertTrue(TvTheme.typography.labelSmall.fontSize.value >= 14f)
        }
    }

    @Test
    fun qrRoundTripsUrl() {
        val url = "https://example.org/read?id=123&lang=日本語"
        val image = qrImageBitmap(url).asAndroidBitmap()
        val pixels = IntArray(image.width * image.height)
        image.getPixels(pixels, 0, image.width, 0, 0, image.width, image.height)
        val source = RGBLuminanceSource(image.width, image.height, pixels)
        val result = QRCodeReader().decode(BinaryBitmap(HybridBinarizer(source)))
        assertEquals(url, result.text)
    }
}
