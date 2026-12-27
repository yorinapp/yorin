package yorin.core.capabilities

object DeviceCapabilitiesFactory {
    fun create(
        inputProfile: InputProfile,
        hasBrowser: Boolean = inputProfile == InputProfile.TOUCH,
        hasFilePicker: Boolean = inputProfile == InputProfile.TOUCH,
    ): DeviceCapabilities {
        val preset = when (inputProfile) {
            InputProfile.DPAD -> DeviceCapabilities.TvDefault
            InputProfile.TOUCH -> DeviceCapabilities.MobileDefault
        }
        return preset.copy(hasBrowser = hasBrowser, hasFilePicker = hasFilePicker)
    }
}
