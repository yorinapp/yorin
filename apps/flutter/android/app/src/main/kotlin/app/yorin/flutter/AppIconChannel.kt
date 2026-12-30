package app.yorin.flutter

import android.content.ComponentName
import android.content.Context
import android.content.pm.PackageManager
import io.flutter.plugin.common.MethodChannel

/**
 * The native side of `app.yorin/app_icon` (Dart `ChannelAppIconPort`, iOS `setAlternateIconName`): the home screen
 * icon is one enabled `activity-alias` of [MainActivity], named as `AppIconOption.alternateName` (the primary icon is
 * the `Yorin` alias, whose component keeps the native launcher name). Switching enables one alias and disables the
 * others with DONT_KILL_APP; the launcher refreshes its icon a moment later, as it does on every Android.
 *
 * Calls: `supported` -> bool, `current` -> alias name (null for the primary icon), `set {name}` -> void (null name:
 * the primary icon).
 */
object AppIconChannel {
    private const val PRIMARY = "Yorin"
    private const val PRIMARY_COMPONENT = "eu.kanade.tachiyomi.ui.main.MainActivity"
    private val aliases = listOf(PRIMARY, "ShioriIcon", "AppIcon", "AppIconLight", "AppIconBlue", "AppIconClassic")

    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "supported" -> result.success(true)
                "current" -> result.success(current(context).takeIf { it != PRIMARY })
                "set" -> {
                    val name = call.argument<String>("name") ?: PRIMARY
                    if (name !in aliases) {
                        result.error("unknown_icon", "That icon isn't available.", null)
                    } else {
                        try {
                            select(context, name)
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("set_failed", "The icon couldn't be changed.", error.message)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    /** The primary alias keeps the native app's launcher activity name (AndroidManifest.xml), the others `.alias.<name>`. */
    private fun component(context: Context, alias: String) = ComponentName(
        context.packageName,
        if (alias == PRIMARY) PRIMARY_COMPONENT else "app.yorin.flutter.alias.$alias",
    )

    /** The enabled alias; the manifest enables [PRIMARY] by default, so a still-default state reads as primary. */
    private fun current(context: Context): String {
        val manager = context.packageManager
        for (alias in aliases) {
            val state = manager.getComponentEnabledSetting(component(context, alias))
            val enabled = when (state) {
                PackageManager.COMPONENT_ENABLED_STATE_ENABLED -> true
                PackageManager.COMPONENT_ENABLED_STATE_DEFAULT -> alias == PRIMARY
                else -> false
            }
            if (enabled) return alias
        }
        return PRIMARY
    }

    private fun select(context: Context, name: String) {
        val manager = context.packageManager
        // Enable the new one first so the app always has a launcher entry.
        manager.setComponentEnabledSetting(
            component(context, name),
            PackageManager.COMPONENT_ENABLED_STATE_ENABLED,
            PackageManager.DONT_KILL_APP,
        )
        for (alias in aliases) {
            if (alias == name) continue
            manager.setComponentEnabledSetting(
                component(context, alias),
                PackageManager.COMPONENT_ENABLED_STATE_DISABLED,
                PackageManager.DONT_KILL_APP,
            )
        }
    }
}
