package eu.kanade.tachiyomi.util.system

import android.app.Activity
import android.content.Context
import android.content.res.Configuration
import android.os.Build
import android.util.DisplayMetrics
import android.view.View
import eu.kanade.domain.ui.UiPreferences
import eu.kanade.domain.ui.model.TabletUiMode
import tachiyomi.presentation.core.util.isTelevision
import kotlin.math.roundToInt

private const val TABLET_UI_REQUIRED_SCREEN_WIDTH_DP = 720

// some tablets have screen width like 711dp = 1600px / 2.25
private const val TABLET_UI_MIN_SCREEN_WIDTH_PORTRAIT_DP = 700

// make sure icons on the nav rail fit
private const val TABLET_UI_MIN_SCREEN_WIDTH_LANDSCAPE_DP = 600

/**
 * The 10-foot UI's reference screen: every TV size is in dp of this screen. Denser than a 1080p TV's 960 dp, as
 * Google TV's own home (six posters, four wide cards a row).
 */
private const val TV_REFERENCE_WIDTH_DP = 1120
private const val TV_REFERENCE_HEIGHT_DP = 630

/**
 * On a TV, a context whose density makes the screen [TV_REFERENCE_WIDTH_DP] wide (or [TV_REFERENCE_HEIGHT_DP] tall,
 * whichever fits first). TVs and boxes report very different dp sizes for the same picture (a 1080p box at 480 dpi
 * is 640 dp wide, one at 240 dpi 1280 dp), so without this the UI is too big on some and tiny on others. Set on
 * the activity, not in Compose, so dialogs, popups and View screens (the reader) get it too.
 */
fun Context.prepareTvContext(): Context {
    if (!isTelevision()) return this
    val configuration = resources.configuration
    val density = resources.displayMetrics.density
    val widthPx = configuration.screenWidthDp * density
    val heightPx = configuration.screenHeightDp * density
    if (widthPx <= 0f || heightPx <= 0f) return this
    val tvDensity = minOf(widthPx / TV_REFERENCE_WIDTH_DP, heightPx / TV_REFERENCE_HEIGHT_DP)
    val densityDpi = (tvDensity * DisplayMetrics.DENSITY_DEFAULT).roundToInt()
    if (densityDpi == configuration.densityDpi) return this
    val overrideConf = Configuration(configuration).apply {
        this.densityDpi = densityDpi
        screenWidthDp = (widthPx / tvDensity).roundToInt()
        screenHeightDp = (heightPx / tvDensity).roundToInt()
        smallestScreenWidthDp = minOf(screenWidthDp, screenHeightDp)
    }
    return createConfigurationContext(overrideConf)
}

fun Configuration.isTabletUi(): Boolean {
    return smallestScreenWidthDp >= TABLET_UI_REQUIRED_SCREEN_WIDTH_DP
}

// TODO: move the logic to `isTabletUi()` when main activity is rewritten in Compose
fun Context.prepareTabletUiContext(uiPreferences: UiPreferences): Context {
    val configuration = resources.configuration
    val expected = when (uiPreferences.tabletUiMode.get()) {
        TabletUiMode.AUTOMATIC ->
            configuration.smallestScreenWidthDp >= when (configuration.orientation) {
                Configuration.ORIENTATION_PORTRAIT -> TABLET_UI_MIN_SCREEN_WIDTH_PORTRAIT_DP
                else -> TABLET_UI_MIN_SCREEN_WIDTH_LANDSCAPE_DP
            }
        TabletUiMode.ALWAYS -> true
        TabletUiMode.LANDSCAPE -> configuration.orientation == Configuration.ORIENTATION_LANDSCAPE
        TabletUiMode.NEVER -> false
    }
    if (configuration.isTabletUi() != expected) {
        val overrideConf = Configuration()
        overrideConf.setTo(configuration)
        overrideConf.smallestScreenWidthDp = if (expected) {
            overrideConf.smallestScreenWidthDp.coerceAtLeast(TABLET_UI_REQUIRED_SCREEN_WIDTH_DP)
        } else {
            overrideConf.smallestScreenWidthDp.coerceAtMost(TABLET_UI_REQUIRED_SCREEN_WIDTH_DP - 1)
        }
        return createConfigurationContext(overrideConf)
    }
    return this
}

/**
 * Returns true if current context is in night mode
 */
fun Context.isNightMode(): Boolean {
    return resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK == Configuration.UI_MODE_NIGHT_YES
}

/**
 * Checks whether if the device has a display cutout (i.e. notch, camera cutout, etc.).
 *
 * Only works on Android 9+.
 */
fun Activity.hasDisplayCutout(): Boolean {
    return window.decorView.hasDisplayCutout()
}

/**
 * Checks whether if the device has a display cutout (i.e. notch, camera cutout, etc.).
 *
 * Only works on Android 9+.
 */
fun View.hasDisplayCutout(): Boolean {
    return Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && rootWindowInsets?.displayCutout != null
}

/**
 * Gets system's config_navBarNeedsScrim boolean flag added in Android 10, defaults to true.
 */
fun Context.isNavigationBarNeedsScrim(): Boolean {
    return Build.VERSION.SDK_INT < Build.VERSION_CODES.Q ||
        InternalResourceHelper.getBoolean(this, "config_navBarNeedsScrim", true)
}
