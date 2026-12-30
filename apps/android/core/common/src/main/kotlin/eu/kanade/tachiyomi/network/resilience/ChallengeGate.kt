package eu.kanade.tachiyomi.network.resilience

import kotlin.math.ceil

/** The answers of [ChallengeGate] and [RateLimitPause]. */
sealed interface GateAnswer {
    data object Send : GateAnswer
    data object Wait : GateAnswer
    data object StartHidden : GateAnswer
    data object ShowSheet : GateAnswer
    data object None : GateAnswer
    data class Fail(val seconds: Int? = null, val pausedUntil: Double? = null) : GateAnswer
    data class Retry(val ids: List<String>) : GateAnswer
    data class FailQueued(val ids: List<String>, val cooldownUntil: Double) : GateAnswer
    data class WaitUntil(val until: Double) : GateAnswer
    data class RetryAt(val at: Double) : GateAnswer
    data object Done : GateAnswer
}

/**
 * One bot check at a time per host (`contracts/fixtures/sources/resilience`, "The challenge gate"): it only decides;
 * the caller runs the WebViews and the clock [t] is in seconds.
 */
class ChallengeGate(
    private val hiddenSeconds: Double = ResilienceTimings.HIDDEN_ATTEMPT_SECONDS,
    private val cooldownSeconds: Double = ResilienceTimings.DISMISS_COOLDOWN_SECONDS,
) {
    private enum class Phase { Idle, Hidden, Visible, Cooldown }

    private class HostState {
        var phase = Phase.Idle
        var startedAt = 0.0
        var until = 0.0
        var queue = mutableListOf<String>()
    }

    private val hosts = HashMap<String, HostState>()

    private fun state(host: String, t: Double): HostState {
        val s = hosts.getOrPut(host) { HostState() }
        if (s.phase == Phase.Cooldown && t >= s.until) {
            s.phase = Phase.Idle
            s.queue = mutableListOf()
        }
        return s
    }

    private fun cool(s: HostState, t: Double): GateAnswer {
        val ids = s.queue
        s.phase = Phase.Cooldown
        s.until = t + cooldownSeconds
        s.queue = mutableListOf()
        return GateAnswer.FailQueued(ids, s.until)
    }

    @Synchronized
    fun request(host: String, id: String, t: Double): GateAnswer {
        val s = state(host, t)
        return when (s.phase) {
            Phase.Idle -> GateAnswer.Send
            Phase.Cooldown -> GateAnswer.Fail()
            else -> {
                s.queue.add(id)
                GateAnswer.Wait
            }
        }
    }

    @Synchronized
    fun challenge(host: String, id: String, t: Double, retried: Boolean = false): GateAnswer {
        val s = state(host, t)
        if (s.phase == Phase.Cooldown) return GateAnswer.Fail()
        s.queue.add(id)
        if (retried) return cool(s, t)
        if (s.phase == Phase.Idle) {
            s.phase = Phase.Hidden
            s.startedAt = t
            return GateAnswer.StartHidden
        }
        return GateAnswer.Wait
    }

    @Synchronized
    fun tick(host: String, t: Double): GateAnswer {
        val s = state(host, t)
        if (s.phase == Phase.Hidden && t - s.startedAt >= hiddenSeconds) {
            s.phase = Phase.Visible
            return GateAnswer.ShowSheet
        }
        return GateAnswer.None
    }

    /** The clearance appeared (hidden or visible WebView, or the user's own): queued requests go out again. */
    @Synchronized
    fun cleared(host: String, t: Double): GateAnswer {
        val s = state(host, t)
        val ids = s.queue
        s.phase = Phase.Idle
        s.queue = mutableListOf()
        return GateAnswer.Retry(ids)
    }

    /** The user closed the sheet, or it ended still on a check. */
    @Synchronized
    fun dismissed(host: String, t: Double): GateAnswer {
        val s = state(host, t)
        return if (s.phase == Phase.Visible) cool(s, t) else GateAnswer.None
    }

    fun unsolved(host: String, t: Double): GateAnswer = dismissed(host, t)
}

/** The per-host pause after a rate limit (`contracts/fixtures/sources/resilience`, "Rate-limit pause"). */
class RateLimitPause {
    private val until = HashMap<String, Double>()

    private fun fail(host: String, t: Double): GateAnswer {
        val u = until.getValue(host)
        return GateAnswer.Fail(seconds = ceil(u - t).toInt(), pausedUntil = u)
    }

    @Synchronized
    fun request(host: String, download: Boolean, t: Double): GateAnswer {
        val u = until[host]
        if (u == null || t >= u) return GateAnswer.Send
        return if (download) GateAnswer.WaitUntil(u) else fail(host, t)
    }

    @Synchronized
    fun response(
        host: String,
        download: Boolean,
        attempt: Int,
        status: Int,
        headers: Map<String, String>,
        t: Double,
        nowSeconds: Long = 0,
    ): GateAnswer {
        val outcome = SourceResilience.classify(status, headers, "", nowSeconds)
        if (outcome !is ResponseOutcome.RateLimited) return GateAnswer.Done
        val next = maxOf(until[host] ?: Double.NEGATIVE_INFINITY, t + outcome.retryAfterSeconds)
        until[host] = next
        return if (download && attempt <= ResilienceTimings.DOWNLOAD_RETRIES_AFTER_PAUSE) {
            GateAnswer.RetryAt(next)
        } else {
            fail(host, t)
        }
    }
}
