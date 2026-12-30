package app.yorin.yorin_extensions.host

import android.util.Log

/**
 * An extension's failure on a thread the host did not start (a coroutine the extension launched on
 * Dispatchers.Default, a timer, an OkHttp callback) must not take the app down: native Mihon's extensions are loaded
 * the same way and a missing class there ends as an error shown for the source, not a crash. Installed once per
 * process in front of the previous handler, it swallows only throwables whose stack passes through extension code, or
 * that are linkage errors (NoClassDefFoundError, a missing method of a library the app does not carry); everything
 * else goes on to the app's own handler.
 */
object ExtensionCrashGuard {
    private val extensionPrefixes = listOf(
        "keiyoushi.",
        "eu.kanade.tachiyomi.extension.",
        "eu.kanade.tachiyomi.animeextension.",
        "eu.kanade.tachiyomi.revived.",
        "extension.",
    )

    @Volatile
    private var installed = false

    @Synchronized
    fun install() {
        if (installed) return
        installed = true
        val previous = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { thread, error ->
            if (isFromExtension(error)) {
                Log.w("YorinExtensions", "an extension failed on ${thread.name}: $error", error)
            } else {
                previous?.uncaughtException(thread, error)
            }
        }
    }

    fun isFromExtension(error: Throwable): Boolean {
        var current: Throwable? = error
        var depth = 0
        while (current != null && depth++ < 8) {
            if (current is LinkageError) return true
            if (current.stackTrace.any { frame -> extensionPrefixes.any(frame.className::startsWith) }) return true
            current = current.cause
        }
        return false
    }
}
