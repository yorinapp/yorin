package yorin.core.capabilities

data class DeviceCapabilities(
    val inputProfile: InputProfile,
    val hasBrowser: Boolean,
    val hasFilePicker: Boolean,
    val supportsPipOnLeave: Boolean,
    val supportsBackgroundPlay: Boolean,
    val supportsOrientationLock: Boolean,
    val supportsNotifications: Boolean,
    val supportsTouchGestures: Boolean,
    val alwaysDark: Boolean,
) {
    val isDpad: Boolean get() = inputProfile == InputProfile.DPAD
    val isTouch: Boolean get() = inputProfile == InputProfile.TOUCH

    companion object {
        val MobileDefault = DeviceCapabilities(
            inputProfile = InputProfile.TOUCH,
            hasBrowser = true,
            hasFilePicker = true,
            supportsPipOnLeave = true,
            supportsBackgroundPlay = true,
            supportsOrientationLock = true,
            supportsNotifications = true,
            supportsTouchGestures = true,
            alwaysDark = false,
        )

        val TvDefault = DeviceCapabilities(
            inputProfile = InputProfile.DPAD,
            hasBrowser = false,
            hasFilePicker = false,
            supportsPipOnLeave = false,
            supportsBackgroundPlay = false,
            supportsOrientationLock = false,
            supportsNotifications = false,
            supportsTouchGestures = false,
            alwaysDark = true,
        )
    }
}
