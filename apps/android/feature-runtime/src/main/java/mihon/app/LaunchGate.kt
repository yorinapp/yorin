package mihon.app

import android.os.SystemClock
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Work the first screen doesn't need waits here: [awaitIdle] returns about 1.5 s after the first screen was shown
 * ([firstScreenShown]), or 6 s after launch if it never was, and at once after [demand], for a screen that needs
 * the deferred work itself (Browse needs the extensions).
 */
object LaunchGate {

    private val shown = CompletableDeferred<Unit>()
    private val idle = CompletableDeferred<Unit>()

    init {
        CoroutineScope(Dispatchers.Default).launch {
            withTimeoutOrNull(FALLBACK_MS) { shown.await() }
            delay(AFTER_SHOWN_MS)
            idle.complete(Unit)
        }
    }

    /** Called where the splash screen is released. */
    fun firstScreenShown() {
        shown.complete(Unit)
    }

    /** Starts the deferred work now. */
    fun demand() {
        idle.complete(Unit)
    }

    suspend fun awaitIdle() = idle.await()

    private const val FALLBACK_MS = 6_000L
    private const val AFTER_SHOWN_MS = 1_500L
}
