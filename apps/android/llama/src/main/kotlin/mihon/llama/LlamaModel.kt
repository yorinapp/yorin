package mihon.llama

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.launch
import kotlinx.coroutines.runInterruptible
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import java.util.concurrent.atomic.AtomicBoolean

/** One loaded GGUF model. [complete] runs on a background thread; one call at a time. */
class LlamaModel private constructor(private var handle: Long) {
    private val lock = Mutex()

    /**
     * The reply to a chat ([turns] are role to text pairs) with the model's chat template, sampled greedily with
     * [repeatPenalty] over the last [penaltyWindow] tokens; null when cancelled.
     */
    suspend fun complete(
        turns: List<Pair<String, String>>,
        maxTokens: Int,
        repeatPenalty: Float,
        penaltyWindow: Int,
    ): String? = lock.withLock {
        withContext(Dispatchers.Default) {
            val h = handle
            check(h != 0L) { "The model is unloaded" }
            // Reset before the watcher below exists, so a cancel that lands after it is never lost.
            LlamaNative.nativeReset(h)
            coroutineScope {
                val finished = AtomicBoolean(false)
                val watcher = launch(start = CoroutineStart.UNDISPATCHED) {
                    try {
                        awaitCancellation()
                    } catch (e: CancellationException) {
                        if (!finished.get()) LlamaNative.nativeCancel(h)
                        throw e
                    }
                }
                try {
                    runInterruptible {
                        LlamaNative.nativeComplete(
                            h,
                            Array(turns.size) { turns[it].first.toByteArray(Charsets.UTF_8) },
                            Array(turns.size) { turns[it].second.toByteArray(Charsets.UTF_8) },
                            maxTokens,
                            repeatPenalty,
                            penaltyWindow,
                        )
                    }?.toString(Charsets.UTF_8)
                } finally {
                    finished.set(true)
                    watcher.cancel()
                }
            }
        }
    }

    fun cancel() {
        if (handle != 0L) LlamaNative.nativeCancel(handle)
    }

    /** Frees the model; waits for a running completion to stop first. */
    suspend fun close() {
        cancel()
        lock.withLock {
            if (handle != 0L) LlamaNative.nativeFree(handle)
            handle = 0L
        }
    }

    companion object {
        val available: Boolean get() = LlamaNative.available

        /** Loads [path]; throws when the file is unreadable or memory is short. */
        suspend fun load(path: String, context: Int): LlamaModel = withContext(Dispatchers.IO) {
            check(LlamaNative.available) { "On-device AI is not available on this device" }
            val threads = (Runtime.getRuntime().availableProcessors() - 2).coerceIn(2, 4)
            LlamaModel(LlamaNative.nativeLoad(path.toByteArray(Charsets.UTF_8), context, threads))
        }
    }
}
