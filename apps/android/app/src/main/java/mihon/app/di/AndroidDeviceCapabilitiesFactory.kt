package mihon.app.di

import android.content.Context
import android.content.Intent
import android.net.Uri
import tachiyomi.presentation.core.util.isTelevision
import yorin.core.capabilities.DeviceCapabilities
import yorin.core.capabilities.DeviceCapabilitiesFactory
import yorin.core.capabilities.InputProfile

object AndroidDeviceCapabilitiesFactory {
    fun create(context: Context): DeviceCapabilities {
        val appContext = context.applicationContext ?: context
        val isTv = appContext.isTelevision()
        val profile = if (isTv) InputProfile.DPAD else InputProfile.TOUCH
        if (!isTv) return DeviceCapabilitiesFactory.create(inputProfile = profile)
        val pm = appContext.packageManager
        val hasBrowser = runCatching {
            val intent = Intent(Intent.ACTION_VIEW, Uri.parse("https://example.com"))
            intent.resolveActivity(pm) != null
        }.getOrDefault(false)
        val hasFilePicker = runCatching {
            val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            intent.resolveActivity(pm) != null
        }.getOrDefault(false)
        return DeviceCapabilitiesFactory.create(
            inputProfile = profile,
            hasBrowser = hasBrowser,
            hasFilePicker = hasFilePicker,
        )
    }
}
