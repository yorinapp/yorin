package mihon.feature.media.ui.search

import io.kotest.matchers.shouldBe
import io.kotest.matchers.types.shouldBeInstanceOf
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.awaitCancellation
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.currentTime
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test

class SearchTimeoutTest {

    /** Mirrors the view models: a failed source becomes an outcome, cancellation is rethrown. */
    private suspend fun outcome(block: suspend () -> List<String>): Any = try {
        SearchTimeout.run(block = block)
    } catch (e: CancellationException) {
        throw e
    } catch (e: Exception) {
        e
    }

    @Test
    fun `a source that never answers fails after the timeout instead of hanging`() = runTest {
        val result = outcome { awaitCancellation() }
        result.shouldBeInstanceOf<SearchTimedOutException>()
        currentTime shouldBe SearchTimeout.MILLIS
    }

    @Test
    fun `a hung source does not hold back the others, and every source ends with an outcome`() = runTest {
        val outcomes = listOf<suspend () -> List<String>>(
            { awaitCancellation() },
            {
                delay(1_000)
                listOf("a")
            },
            { throw IllegalStateException("boom") },
        ).map { source -> async { outcome(source) } }.awaitAll()

        outcomes[0].shouldBeInstanceOf<SearchTimedOutException>()
        outcomes[1] shouldBe listOf("a")
        outcomes[2].shouldBeInstanceOf<IllegalStateException>()
    }

    @Test
    fun `a source answering in time returns its result`() = runTest {
        SearchTimeout.run {
            delay(SearchTimeout.MILLIS - 1)
            "ok"
        } shouldBe "ok"
    }
}
