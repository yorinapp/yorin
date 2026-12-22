package mihon.baselineprofile

import android.content.pm.PackageManager
import androidx.benchmark.macro.junit4.BaselineProfileRule
import androidx.test.ext.junit.runners.AndroidJUnit4
import androidx.test.filters.LargeTest
import androidx.test.platform.app.InstrumentationRegistry
import androidx.test.uiautomator.By
import androidx.test.uiautomator.BySelector
import androidx.test.uiautomator.UiDevice
import androidx.test.uiautomator.Until
import org.junit.Rule
import org.junit.Test
import org.junit.runner.RunWith

@RunWith(AndroidJUnit4::class)
@LargeTest
class BaselineProfileGenerator {

    @get:Rule
    val rule = BaselineProfileRule()

    @Test
    fun generate() {
        rule.collect(TARGET_PACKAGE_NAME) {
            pressHome()
            val pm = InstrumentationRegistry.getInstrumentation().context.packageManager
            if (pm.hasSystemFeature(PackageManager.FEATURE_LEANBACK)) {
                startActivityAndWait(checkNotNull(pm.getLeanbackLaunchIntentForPackage(TARGET_PACKAGE_NAME)))
            } else {
                startActivityAndWait()
            }

            if (device.hasObject(By.text("Updates"))) {
                device.waitAndClick(By.text("Updates"))
                device.waitForIdle()

                device.waitAndClick(By.text("History"))
                device.waitForIdle()

                device.waitAndClick(By.text("Browse"))
                device.waitForIdle()
                device.waitAndClick(By.text("Extensions"))
                device.waitForIdle()

                device.waitAndClick(By.text("More"))
                device.waitForIdle()
            } else {
                // TV shell journey: browse Home rows, open a title, return, and visit rail sections.
                device.pressDPadDown()
                device.waitForIdle()
                device.pressDPadRight()
                device.waitForIdle()
                device.pressDPadCenter()
                device.waitForIdle()
                device.pressBack()
                device.waitForIdle()
                device.pressDPadLeft()
                device.waitForIdle()
                repeat(4) {
                    device.pressDPadDown()
                    device.waitForIdle()
                    device.pressDPadCenter()
                    device.waitForIdle()
                }
            }
        }
    }
}

private fun UiDevice.waitAndClick(by: BySelector) {
    wait(Until.findObject(by), 60_000).click()
}
