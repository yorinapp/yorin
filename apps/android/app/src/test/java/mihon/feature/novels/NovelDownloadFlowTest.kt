package mihon.feature.novels

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import mihon.feature.novels.NovelDownloadFlow.CheckTarget
import mihon.feature.novels.NovelDownloadFlow.Outcome
import mihon.feature.novels.NovelDownloadFlow.Step
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.assertThrows

/** The same cases as the desktop's `downloadFlow.test.ts`. */
class NovelDownloadFlowTest {

    private val check = CheckTarget("files.example", "https://files.example/dl/new")

    private class Boom(message: String, val challenge: CheckTarget? = null) : Exception(message)

    /** A flow whose runs answer from a script (a value, or an error) and whose checks answer from lists. */
    private class Setup(
        private val runs: ArrayDeque<Any>,
        private val hidden: ArrayDeque<Boolean>,
        private val visible: ArrayDeque<Boolean>,
    ) : NovelDownloadFlow.Deps<String> {
        val log = mutableListOf<String>()
        val steps = mutableListOf<Step>()
        val traces = mutableListOf<String>()
        var live = 0
        var maxLive = 0
        var hiddenOverride: (suspend (String) -> Boolean)? = null
        var visibleOverride: (suspend (String) -> Boolean)? = null

        override suspend fun run(): String {
            live += 1
            maxLive = maxOf(maxLive, live)
            log += "run"
            try {
                return when (val next = runs.removeFirstOrNull() ?: "book") {
                    is Boom -> throw next
                    is CompletableDeferred<*> -> next.await() as String
                    else -> next as String
                }
            } finally {
                live -= 1
            }
        }

        override suspend fun hiddenCheck(url: String): Boolean {
            log += "hidden $url"
            return hiddenOverride?.invoke(url) ?: (hidden.removeFirstOrNull() ?: false)
        }

        override suspend fun visibleCheck(url: String): Boolean {
            log += "visible $url"
            return visibleOverride?.invoke(url) ?: (visible.removeFirstOrNull() ?: false)
        }

        override fun challengeOf(error: Throwable) = (error as? Boom)?.challenge
        override fun onStep(step: Step) {
            steps += step
        }

        override fun trace(event: String, ok: Boolean?) {
            traces += if (ok == null) event else "$event:$ok"
        }
    }

    private fun setup(runs: List<Any>, hidden: List<Boolean> = emptyList(), visible: List<Boolean> = emptyList()) =
        Setup(ArrayDeque(runs), ArrayDeque(hidden), ArrayDeque(visible))

    private fun failed(outcome: Outcome<String>) = outcome as Outcome.Failed

    @Test
    fun `a download without a check is one run`() = runBlocking<Unit> {
        val t = setup(listOf("book"))
        val flow = NovelDownloadFlow(t)
        flow.run() shouldBe Outcome.Done("book")
        t.log shouldBe listOf("run")
        flow.runs shouldBe 1
    }

    @Test
    fun `a check the hidden confirmation passes restarts exactly once, then downloads`() = runBlocking<Unit> {
        val t = setup(listOf(Boom("check", check), "book"), hidden = listOf(true))
        NovelDownloadFlow(t).run() shouldBe Outcome.Done("book")
        t.log shouldBe listOf("run", "hidden ${check.url}", "run")
        t.steps shouldBe listOf(Step.Running, Step.Checking, Step.Restarting)
        t.maxLive shouldBe 1
    }

    @Test
    fun `a check the hidden one cannot pass opens the visible one at the failed address, then restarts once`() =
        runBlocking<Unit> {
            val t = setup(listOf(Boom("check", check), "book"), hidden = listOf(false), visible = listOf(true))
            NovelDownloadFlow(t).run() shouldBe Outcome.Done("book")
            t.log shouldBe listOf("run", "hidden ${check.url}", "visible ${check.url}", "run")
            t.steps shouldBe listOf(Step.Running, Step.Checking, Step.Confirming, Step.Restarting)
            t.traces shouldBe listOf(
                "hidden-check-started",
                "hidden-check-failed",
                "visible-check-opened",
                "visible-check-closed:true",
                "restart",
            )
        }

    @Test
    fun `the restart is checked too, at most one visible window per attempt, then a failure with Retry`() =
        runBlocking<Unit> {
            val again = Boom("check again", check)
            val t = setup(listOf(Boom("check", check), again, "never"), hidden = listOf(false), visible = listOf(true))
            val outcome = failed(NovelDownloadFlow(t).run())
            outcome.error shouldBe again
            outcome.challenge shouldBe check
            t.log shouldBe listOf("run", "hidden ${check.url}", "visible ${check.url}", "run")
        }

    @Test
    fun `a hidden pass whose restart is checked gets the visible window once, then stops`() = runBlocking<Unit> {
        val third = Boom("c3", check)
        val t = setup(
            listOf(Boom("c1", check), Boom("c2", check), third, "never"),
            hidden = listOf(true),
            visible = listOf(true),
        )
        val flow = NovelDownloadFlow(t)
        failed(flow.run()).error shouldBe third
        flow.runs shouldBe 3
        t.log.count { it.startsWith("visible") } shouldBe 1
        t.log.count { it.startsWith("hidden") } shouldBe 1
    }

    @Test
    fun `a visible window closed without a pass stops the attempt with the check as the failure`() =
        runBlocking<Unit> {
            val boom = Boom("check", check)
            val t = setup(listOf(boom, "never"), hidden = listOf(false), visible = listOf(false))
            val outcome = failed(NovelDownloadFlow(t).run())
            outcome.error shouldBe boom
            outcome.challenge shouldBe check
            t.log shouldBe listOf("run", "hidden ${check.url}", "visible ${check.url}")
        }

    @Test
    fun `a failure that is no check is the row failure at once`() = runBlocking<Unit> {
        val boom = Boom("example.test answered with HTTP 404.")
        val t = setup(listOf(boom))
        val outcome = failed(NovelDownloadFlow(t).run())
        outcome.error shouldBe boom
        outcome.challenge shouldBe null
        t.log shouldBe listOf("run")
    }

    @Test
    fun `a cancelled run ends the attempt`() = runBlocking<Unit> {
        val t = setup(listOf(CompletableDeferred<String>().also { it.cancel() }))
        NovelDownloadFlow(t).run() shouldBe Outcome.Cancelled
    }

    @Test
    fun `cancel while the hidden confirmation waits gives no restart and no visible window`() = runBlocking<Unit> {
        val release = CompletableDeferred<Boolean>()
        val t = setup(listOf(Boom("check", check), "never"), visible = listOf(true))
        t.hiddenOverride = { release.await() }
        val flow = NovelDownloadFlow(t)
        val pending = async(start = CoroutineStart.UNDISPATCHED) { flow.run() }
        flow.cancel()
        release.complete(true)
        pending.await() shouldBe Outcome.Cancelled
        t.log shouldBe listOf("run", "hidden ${check.url}")
    }

    @Test
    fun `cancel during the visible window ignores the confirmation`() = runBlocking<Unit> {
        val release = CompletableDeferred<Boolean>()
        val t = setup(listOf(Boom("check", check), "never"), hidden = listOf(false))
        t.visibleOverride = { release.await() }
        val flow = NovelDownloadFlow(t)
        val pending = async(start = CoroutineStart.UNDISPATCHED) { flow.run() }
        flow.cancel()
        release.complete(true)
        pending.await() shouldBe Outcome.Cancelled
        t.log.count { it == "run" } shouldBe 1
    }

    @Test
    fun `cancel during the run, even a late success is not reported as done`() = runBlocking<Unit> {
        val gate = CompletableDeferred<String>()
        val t = setup(listOf(gate))
        val flow = NovelDownloadFlow(t)
        val pending = async(start = CoroutineStart.UNDISPATCHED) { flow.run() }
        flow.cancel()
        gate.complete("book")
        pending.await() shouldBe Outcome.Cancelled
    }

    @Test
    fun `one flow never runs twice at the same time`() = runBlocking<Unit> {
        val gate = CompletableDeferred<String>()
        val flow = NovelDownloadFlow(setup(listOf(gate)))
        val first = async(start = CoroutineStart.UNDISPATCHED) { flow.run() }
        assertThrows<IllegalStateException> { flow.run() }
        gate.complete("book")
        first.await() shouldBe Outcome.Done("book")
    }

    @Test
    fun `the countdown is clamped to 0 to 60`() {
        NovelDownloadFlow.secondsLeft(12) shouldBe 12
        NovelDownloadFlow.secondsLeft(400) shouldBe 60
        NovelDownloadFlow.secondsLeft(-1) shouldBe null
        NovelDownloadFlow.secondsLeft(null) shouldBe null
    }
}
