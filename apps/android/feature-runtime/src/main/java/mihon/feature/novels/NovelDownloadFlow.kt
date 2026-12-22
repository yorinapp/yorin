package mihon.feature.novels

import kotlinx.coroutines.CancellationException

/**
 * One user attempt at "Download" for a book file, from the press to the finished book or a per-row failure (the same
 * state machine as the desktop's `downloadFlow.ts`; docs/NOVELS_PLAN.md, "Resolving a file at download time"):
 *
 *     run -> [check at URL] -> hidden check (once per attempt) -> visible check at URL (once per attempt)
 *         -> the same download restarts -> ... -> done
 *
 * At most one hidden and one visible confirmation per attempt, so at most two automatic restarts; a restart that is
 * checked again after both were used stops with a failure the row shows with Retry. A confirmation that fails or is
 * closed without a pass stops the attempt. [cancel] ends the attempt wherever it waits and nothing restarts. There is
 * never more than one run at a time, and every attempt ends in [Outcome.Done], [Outcome.Failed] or [Outcome.Cancelled].
 *
 * Plain Kotlin: no UI, no network; the caller injects the effects.
 */
class NovelDownloadFlow<T>(private val deps: Deps<T>) {

    /** The address (and its host) that showed a browser check. */
    data class CheckTarget(val host: String, val url: String)

    /** What the row shows while the attempt waits (the download's own progress shows through while a run goes). */
    enum class Step { Running, Checking, Confirming, Restarting }

    interface Deps<T> {
        /** The download itself (resolve + native download); throws its error. */
        suspend fun run(): T

        /** Hidden browser confirmation at the failed URL: true when it passed. Never throws (a failure is false). */
        suspend fun hiddenCheck(url: String): Boolean

        /** The visible confirmation window at the failed URL: true when the user confirmed it. */
        suspend fun visibleCheck(url: String): Boolean

        /** The check a [run] error asks for, or null when the error is no browser check. */
        fun challengeOf(error: Throwable): CheckTarget?

        fun onStep(step: Step) {}

        /** Diagnostics only; never carries addresses. */
        fun trace(event: String, ok: Boolean? = null) {}
    }

    sealed interface Outcome<out T> {
        data class Done<T>(val value: T) : Outcome<T>
        data class Failed(val error: Throwable, val challenge: CheckTarget?) : Outcome<Nothing>
        data object Cancelled : Outcome<Nothing>
    }

    @Volatile
    private var cancelled = false

    @Volatile
    private var running = false

    /** Runs started so far (1 + automatic restarts). */
    var runs = 0
        private set

    /** The user's Cancel: the attempt ends, nothing restarts. The caller also cancels the run itself. */
    fun cancel() {
        cancelled = true
    }

    suspend fun run(): Outcome<T> {
        check(!running) { "A download attempt is already running." }
        running = true
        try {
            return attempt()
        } finally {
            running = false
        }
    }

    private suspend fun attempt(): Outcome<T> {
        var hidden = 0
        var visible = 0
        while (true) {
            if (cancelled) return Outcome.Cancelled
            deps.onStep(if (runs == 0) Step.Running else Step.Restarting)
            runs += 1
            val error: Throwable = try {
                val value = deps.run()
                return if (cancelled) Outcome.Cancelled else Outcome.Done(value)
            } catch (e: CancellationException) {
                return Outcome.Cancelled
            } catch (e: Throwable) {
                e
            }
            if (cancelled) return Outcome.Cancelled
            val target = deps.challengeOf(error) ?: return Outcome.Failed(error, null)

            // A browser check: keep the row, confirm at the address that showed it, then run the same download again.
            var confirmed = false
            if (hidden < MAX_HIDDEN) {
                hidden += 1
                deps.onStep(Step.Checking)
                deps.trace("hidden-check-started")
                confirmed = deps.hiddenCheck(target.url)
                deps.trace(if (confirmed) "hidden-check-passed" else "hidden-check-failed")
                if (cancelled) return Outcome.Cancelled
            }
            if (!confirmed && visible < MAX_VISIBLE) {
                visible += 1
                deps.onStep(Step.Confirming)
                deps.trace("visible-check-opened")
                confirmed = deps.visibleCheck(target.url)
                deps.trace("visible-check-closed", confirmed)
                if (cancelled) return Outcome.Cancelled
            }
            if (!confirmed) {
                deps.trace("restart-skipped", false)
                return Outcome.Failed(error, target)
            }
            deps.trace("restart")
        }
    }

    companion object {
        /** Hidden confirmations and visible windows an attempt may use. */
        const val MAX_HIDDEN = 1
        const val MAX_VISIBLE = 1

        /** The countdown to show beside a phase text ("Waiting for the download link — 12s"): 0 to 60, or none. */
        fun secondsLeft(remainingSeconds: Int?): Int? = remainingSeconds?.takeIf { it >= 0 }?.coerceAtMost(60)
    }
}
