package mihon.feature.media.ui.search

import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import java.io.IOException

/** A search source that gave no answer within [SearchTimeout.MILLIS]; shown as that source's failure. */
class SearchTimedOutException : IOException("Timed out")

/**
 * One timeout for every source search (as on iOS), so a source that hangs fails alone instead of keeping its
 * spinner, or the whole search, running forever.
 */
object SearchTimeout {
    const val MILLIS = 25_000L

    /**
     * Runs [block]; after [millis] it throws [SearchTimedOutException]. That is a plain exception, unlike the
     * coroutine timeout, so the callers' "failed source" handling catches it instead of rethrowing it as a cancel.
     */
    suspend fun <T> run(millis: Long = MILLIS, block: suspend () -> T): T = try {
        withTimeout(millis) { block() }
    } catch (e: TimeoutCancellationException) {
        throw SearchTimedOutException().apply { initCause(e) }
    }
}
