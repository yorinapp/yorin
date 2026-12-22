package yorin.designsystem.theme

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.staticCompositionLocalOf
import yorin.core.capabilities.DeviceCapabilities

val LocalDeviceCapabilities = staticCompositionLocalOf { DeviceCapabilities.MobileDefault }

internal val isDpadInput: Boolean
    @Composable
    @ReadOnlyComposable
    get() = LocalDeviceCapabilities.current.isDpad
