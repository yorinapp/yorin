// Ported from apps/android/app/src/main/java/eu/kanade/tachiyomi/extension/util/ExtensionInstallReceiver.kt (Mihon,
// Apache-2.0).
package app.yorin.yorin_extensions.host

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.Build
import java.util.concurrent.Executors

/**
 * Listens for apps installed, updated or removed on the device, so shared extensions come and go while Yorin runs.
 * Events are handled one at a time in arrival order, so a quick removal can't overtake the load of an earlier
 * install (as native's channel).
 */
class PackageChangeReceiver(private val onChange: (pkgName: String, change: Change) -> Unit) : BroadcastReceiver() {

    enum class Change { INSTALLED, REMOVED }

    private val worker = Executors.newSingleThreadExecutor { r -> Thread(r, "yorin-extension-packages").apply { isDaemon = true } }

    fun register(context: Context) {
        val filter = IntentFilter().apply {
            addAction(Intent.ACTION_PACKAGE_ADDED)
            addAction(Intent.ACTION_PACKAGE_REPLACED)
            addAction(Intent.ACTION_PACKAGE_REMOVED)
            addDataScheme("package")
        }
        // System package broadcasts reach a receiver that isn't exported (native registers it the same way).
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            context.registerReceiver(this, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            context.registerReceiver(this, filter)
        }
    }

    override fun onReceive(context: Context, intent: Intent?) {
        if (intent == null) return
        val pkgName = intent.data?.encodedSchemeSpecificPart ?: return
        val change = classify(intent.action, intent.getBooleanExtra(Intent.EXTRA_REPLACING, false)) ?: return
        worker.execute { onChange(pkgName, change) }
    }

    companion object {
        /**
         * Native `onReceive`: an update sends REMOVED and ADDED with `EXTRA_REPLACING` and then REPLACED; only the
         * REPLACED one counts, so the extension is never briefly gone.
         */
        fun classify(action: String?, replacing: Boolean): Change? = when (action) {
            Intent.ACTION_PACKAGE_ADDED -> Change.INSTALLED.takeUnless { replacing }
            Intent.ACTION_PACKAGE_REPLACED -> Change.INSTALLED
            Intent.ACTION_PACKAGE_REMOVED -> Change.REMOVED.takeUnless { replacing }
            else -> null
        }
    }
}
