package mihon.feature.sources

import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

class RunUpdatesTest {

    @Test
    fun `one run updates every extension and ends each done`() = runTest {
        val steps = mutableMapOf<String, InstallStep>()
        val updated = mutableListOf<String>()
        runUpdates(listOf("a", "b", "c"), { key, step -> steps[key] = step }) { updated += it }
        assertEquals(listOf("a", "b", "c"), updated)
        assertEquals(InstallStep.DONE, steps["a"])
        assertEquals(InstallStep.DONE, steps["b"])
        assertEquals(InstallStep.DONE, steps["c"])
    }

    @Test
    fun `a failure marks its row and the rest still update`() = runTest {
        val steps = mutableMapOf<String, InstallStep>()
        val updated = mutableListOf<String>()
        runUpdates(listOf("a", "b", "c"), { key, step -> steps[key] = step }) {
            updated += it
            if (it == "a") error("no")
        }
        assertEquals(listOf("a", "b", "c"), updated)
        assertEquals(InstallStep.FAILED, steps["a"])
        assertEquals(InstallStep.DONE, steps["c"])
    }

    @Test
    fun `every row waits at once before the first one starts`() = runTest {
        val seen = mutableListOf<Pair<String, InstallStep>>()
        runUpdates(listOf("a", "b"), { key, step -> seen += key to step }) {}
        assertEquals(listOf("a" to InstallStep.QUEUED, "b" to InstallStep.QUEUED), seen.take(2))
    }
}
