package yorin.core.capabilities

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class DeviceCapabilitiesTest {
    @Test
    fun `mobile supports touch and mobile features`() {
        with(DeviceCapabilities.MobileDefault) {
            inputProfile shouldBe InputProfile.TOUCH
            isTouch shouldBe true
            isDpad shouldBe false
            hasBrowser shouldBe true
            hasFilePicker shouldBe true
            supportsPipOnLeave shouldBe true
            supportsBackgroundPlay shouldBe true
            supportsOrientationLock shouldBe true
            supportsNotifications shouldBe true
            supportsTouchGestures shouldBe true
            alwaysDark shouldBe false
        }
    }

    @Test
    fun `TV uses dpad and dark mode without mobile features`() {
        with(DeviceCapabilities.TvDefault) {
            inputProfile shouldBe InputProfile.DPAD
            isTouch shouldBe false
            isDpad shouldBe true
            hasBrowser shouldBe false
            hasFilePicker shouldBe false
            supportsPipOnLeave shouldBe false
            supportsBackgroundPlay shouldBe false
            supportsOrientationLock shouldBe false
            supportsNotifications shouldBe false
            supportsTouchGestures shouldBe false
            alwaysDark shouldBe true
        }
    }

    @Test
    fun `factory defaults match presets`() {
        DeviceCapabilitiesFactory.create(inputProfile = InputProfile.TOUCH) shouldBe DeviceCapabilities.MobileDefault
        DeviceCapabilitiesFactory.create(inputProfile = InputProfile.DPAD) shouldBe DeviceCapabilities.TvDefault
    }

    @Test
    fun `browser and file picker override defaults independently`() {
        val mobile = DeviceCapabilities.MobileDefault
        val tv = DeviceCapabilities.TvDefault
        DeviceCapabilitiesFactory.create(inputProfile = InputProfile.TOUCH, hasBrowser = false) shouldBe
            mobile.copy(hasBrowser = false)
        DeviceCapabilitiesFactory.create(inputProfile = InputProfile.DPAD, hasFilePicker = true) shouldBe
            tv.copy(hasFilePicker = true)
        DeviceCapabilitiesFactory.create(
            inputProfile = InputProfile.DPAD,
            hasBrowser = true,
            hasFilePicker = true,
        ) shouldBe
            tv.copy(hasBrowser = true, hasFilePicker = true)
    }
}
