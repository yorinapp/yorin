package eu.kanade.tachiyomi.network.resilience

import eu.kanade.tachiyomi.network.interceptor.CloudflareBypassException
import java.io.IOException
import java.util.concurrent.CompletableFuture
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.TimeUnit
import java.util.concurrent.TimeoutException
import java.util.concurrent.atomic.AtomicLong

/** What ends a visible check. */
enum class SheetResult { Cleared, Dismissed, Unsolved }

/** The WebViews behind the gate; the app's implementation uses the real ones, a test a fake. */
interface ChallengeEnvironment {
    /** Unix seconds. */
    fun nowSeconds(): Long

    /** Monotonic seconds, for the gate's timings. */
    fun clock(): Double

    /** The `cf_clearance` the app holds for [url]'s host, null for none. */
    fun clearance(url: String): String?

    /** True when [url]'s host now has a clearance other than [before] (`challengeSolved`). */
    fun solved(url: String, before: String?): Boolean

    /**
     * Tries the check in a hidden WebView with the request's [userAgent]; returns when solved or after [seconds].
     * True when the check is over without a new clearance too (the page loaded and showed no check).
     */
    fun hidden(
        url: String,
        userAgent: String?,
        headers: Map<String, String>,
        seconds: Double,
        solved: () -> Boolean,
    ): Boolean

    /** Shows the check in a visible WebView until [solved], the user closing it, or a timeout. */
    fun sheet(url: String, userAgent: String?, headers: Map<String, String>, solved: () -> Boolean): SheetResult
}

/** The user-facing errors; the messages come from the app's strings. */
interface ResilienceMessages {
    fun blocked(host: String): String
    fun rateLimited(seconds: Int): String
    fun challengeDismissed(host: String): String
}

/** A check the user did not (or could not) pass; its cause marks it as a Cloudflare bypass failure. */
class ChallengeDismissedException(message: String, cause: Throwable? = null) : IOException(message, cause)

/** The site blocks the app's network: a check cannot help. */
class SourceBlockedException(message: String) : IOException(message)

/** The host asked the app to slow down; [seconds] is what is left of the pause. */
class SourceRateLimitedException(val seconds: Int, message: String) : IOException(message)

/**
 * Runs the [ChallengeGate] for blocking callers: one thread per host drives the hidden attempt and then the sheet,
 * the rest wait on their id and either go out again or fail fast.
 */
class ChallengeCoordinator(
    private val env: ChallengeEnvironment,
    private val messages: ResilienceMessages,
    private val gate: ChallengeGate = ChallengeGate(),
    private val waitSeconds: Long = 600,
) {
    private val futures = ConcurrentHashMap<String, CompletableFuture<Boolean>>()
    private val counter = AtomicLong()

    fun newId(): String = "r${counter.incrementAndGet()}"

    /** Before a request goes out: waits while the host is being checked, fails fast in the cooldown. */
    fun beforeRequest(host: String, id: String) {
        val future = register(id)
        when (gate.request(host, id, env.clock())) {
            GateAnswer.Send -> futures.remove(id)
            GateAnswer.Wait -> await(host, id, future)
            else -> {
                futures.remove(id)
                throw dismissed(host)
            }
        }
    }

    /**
     * An answer was classified as a check. Returns when the request should go out again; throws
     * [ChallengeDismissedException] when it should fail.
     */
    fun onChallenge(
        host: String,
        id: String,
        url: String,
        userAgent: String?,
        headers: Map<String, String>,
        retried: Boolean,
    ) {
        val future = register(id)
        when (val answer = gate.challenge(host, id, env.clock(), retried)) {
            GateAnswer.StartHidden -> {
                drive(host, url, userAgent, headers)
                await(host, id, future)
            }
            GateAnswer.Wait -> await(host, id, future)
            is GateAnswer.FailQueued -> {
                complete(answer.ids, false)
                futures.remove(id)
                throw dismissed(host)
            }
            else -> {
                futures.remove(id)
                throw dismissed(host)
            }
        }
    }

    /** A clearance appeared outside the gate (the user's own WebView): waiting requests go out again. */
    fun cleared(host: String) = apply(gate.cleared(host, env.clock()))

    private fun drive(host: String, url: String, userAgent: String?, headers: Map<String, String>) {
        val before = env.clearance(url)
        val solved = { env.solved(url, before) }
        val over = try {
            env.hidden(url, userAgent, headers, ResilienceTimings.HIDDEN_ATTEMPT_SECONDS, solved)
        } catch (_: Exception) {
            // A hidden WebView that fails counts as not solved
            false
        }
        if (over || solved()) return apply(gate.cleared(host, env.clock()))
        if (gate.tick(host, env.clock()) != GateAnswer.ShowSheet) {
            gate.tick(host, env.clock() + ResilienceTimings.HIDDEN_ATTEMPT_SECONDS)
        }
        val result = try {
            env.sheet(url, userAgent, headers, solved)
        } catch (_: Exception) {
            SheetResult.Unsolved
        }
        apply(
            when {
                solved() || result == SheetResult.Cleared -> gate.cleared(host, env.clock())
                result == SheetResult.Dismissed -> gate.dismissed(host, env.clock())
                else -> gate.unsolved(host, env.clock())
            },
        )
    }

    private fun apply(answer: GateAnswer) {
        when (answer) {
            is GateAnswer.Retry -> complete(answer.ids, true)
            is GateAnswer.FailQueued -> complete(answer.ids, false)
            else -> Unit
        }
    }

    private fun complete(ids: List<String>, retry: Boolean) = ids.forEach { futures[it]?.complete(retry) }

    private fun register(id: String) = CompletableFuture<Boolean>().also { futures[id] = it }

    private fun await(host: String, id: String, future: CompletableFuture<Boolean>) {
        val retry = try {
            future.get(waitSeconds, TimeUnit.SECONDS)
        } catch (e: TimeoutException) {
            false
        } catch (e: InterruptedException) {
            Thread.currentThread().interrupt()
            throw IOException("Interrupted while waiting for a site check", e)
        } finally {
            futures.remove(id)
        }
        if (!retry) throw dismissed(host)
    }

    private fun dismissed(host: String) = ChallengeDismissedException(
        messages.challengeDismissed(host),
        CloudflareBypassException(),
    )
}
