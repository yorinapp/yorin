package mihon.feature.media.core

import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.runBlocking
import org.junit.jupiter.api.BeforeEach
import org.junit.jupiter.api.Test
import java.util.UUID
import java.util.concurrent.atomic.AtomicInteger

class StreamLookupTest {

    private val prefix = UUID.randomUUID().toString()

    @BeforeEach
    fun clear() = StreamLanes.clear()

    private fun stream(url: String) = MediaStream(url = url, label = url)

    private fun lane(
        name: String,
        delayMs: Long,
        timeoutMs: Long = 2_000,
        calls: AtomicInteger? = null,
        url: String? = name,
    ) = StreamLane("$prefix:$name", name, timeoutMs) {
        calls?.incrementAndGet()
        delay(delayMs)
        StreamOffer(listOfNotNull(url?.let { stream("https://$it.test/v.m3u8") }))
    }

    @Test
    fun `answers arrive one by one, a slow provider times out and can be retried`(): Unit = runBlocking {
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val lookup = StreamLookup(listOf(lane("fast", 10), lane("slow", 5_000, timeoutMs = 300)), scope)
        lookup.state.value.pending shouldBe listOf("fast", "slow")
        val first = lookup.state.first { it.offer.streams.isNotEmpty() }
        first.pending shouldBe listOf("slow")
        val done = lookup.state.first { it.complete }
        done.offer.streams.size shouldBe 1
        val failed = done.lanes.last().second
        failed.shouldBeInstanceOf<LaneState.Failed>()
        failed.timedOut shouldBe true
        lookup.retry("$prefix:slow")
        lookup.state.value.pending shouldBe listOf("slow")
        scope.cancel()
    }

    @Test
    fun `a provider asked twice runs once and its answer is remembered`(): Unit = runBlocking {
        val calls = AtomicInteger()
        val lanes = listOf(lane("addon", 100, calls = calls))
        StreamLookup.run(lanes) { it.all() }.streams.size shouldBe 1
        StreamLookup.run(lanes) { it.all() }.streams.size shouldBe 1
        calls.get() shouldBe 1
    }

    @Test
    fun `failures are not remembered`(): Unit = runBlocking {
        val calls = AtomicInteger()
        val failing = StreamLane("$prefix:bad", "bad") {
            calls.incrementAndGet()
            error("down")
        }
        val done = StreamLookup.run(listOf(failing)) { lookup -> lookup.state.first { it.complete } }
        (done.lanes.single().second as LaneState.Failed).message shouldBe "down"
        StreamLookup.run(listOf(failing)) { it.all() }
        calls.get() shouldBe 2
    }

    @Test
    fun `Play starts with the first streams after a short grace, not with every provider`(): Unit = runBlocking {
        val started = System.currentTimeMillis()
        val offer = StreamLookup.run(listOf(lane("web", 50), lane("late", 8_000, timeoutMs = 9_000))) {
            it.best(graceMs = 300)
        }
        offer.streams.size shouldBe 1
        (System.currentTimeMillis() - started < 3_000) shouldBe true
    }

    @Test
    fun `Play waits for every provider when none has a stream yet`(): Unit = runBlocking {
        val offer = StreamLookup.run(listOf(lane("empty", 20, url = null), lane("web", 200))) { it.best(graceMs = 0) }
        offer.streams.size shouldBe 1
    }

    @Test
    fun `a partial answer is shown but not remembered, the next lookup asks again`(): Unit = runBlocking {
        val calls = AtomicInteger()
        val lane = StreamLane("$prefix:engine", "engine") {
            val n = calls.incrementAndGet()
            StreamOffer(listOf(stream("https://engine$n.test/v.m3u8")), partial = n == 1)
        }
        StreamLookup.run(listOf(lane)) { it.all() }.streams.size shouldBe 1
        StreamLookup.run(listOf(lane)) { it.all() }.streams.first().url shouldBe "https://engine2.test/v.m3u8"
        // The complete answer is remembered.
        StreamLookup.run(listOf(lane)) { it.all() }
        calls.get() shouldBe 2
    }

    @Test
    fun `a lane failing with a linkage error is a failed lane, not a crash`(): Unit = runBlocking {
        val broken = StreamLane("$prefix:broken", "broken", 2_000) { throw NoSuchMethodError("get\$default") }
        val scope = CoroutineScope(SupervisorJob() + Dispatchers.Default)
        val lookup = StreamLookup(listOf(broken, lane("ok", 10)), scope)
        val done = lookup.state.first { it.complete }
        done.offer.streams.size shouldBe 1
        done.lanes.first().second.shouldBeInstanceOf<LaneState.Failed>()
        scope.cancel()
    }

    @Test
    fun `a lane's preparation has its own budget before the provider's timer starts`(): Unit = runBlocking {
        val lane = StreamLane("$prefix:ids", "ids", timeoutMs = 400, prepare = { delay(300) }) {
            delay(300)
            StreamOffer(listOf(stream("https://ids.test/v.m3u8")))
        }
        StreamLookup.run(listOf(lane)) { it.all() }.streams.size shouldBe 1
    }
}
