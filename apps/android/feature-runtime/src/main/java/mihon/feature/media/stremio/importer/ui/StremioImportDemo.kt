package mihon.feature.media.stremio.importer.ui

import android.content.Context
import mihon.app.AppBuildConfig
import mihon.feature.media.stremio.importer.StremioImporter
import java.io.File

/**
 * Debug builds only: a canned state for screenshots, named in `files/stremio-demo` (`link`, `preview`, `importing`,
 * `result`, `failed`); an empty `files/stremio-demo-tv` shows the TV layout on any device. Nothing is read from or
 * written to Stremio.
 */
internal object StremioImportDemo {
    fun apply(context: Context, importer: StremioImporter) {
        if (!AppBuildConfig.debug) return
        val state = File(context.filesDir, "stremio-demo").takeIf { it.exists() }?.readText()?.trim() ?: return
        importer.demo(state)
    }

    /** Keeps the settings row from starting a real link while a demo state is set. */
    fun active(context: Context): Boolean = AppBuildConfig.debug && File(context.filesDir, "stremio-demo").exists()

    fun forcesTv(context: Context): Boolean =
        AppBuildConfig.debug && File(context.filesDir, "stremio-demo-tv").exists()
}
