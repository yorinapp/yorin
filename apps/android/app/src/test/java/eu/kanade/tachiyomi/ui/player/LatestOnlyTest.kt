package eu.kanade.tachiyomi.ui.player

import org.junit.jupiter.api.Assertions.assertFalse
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test

class LatestOnlyTest {
    @Test
    fun `the newest ticket is current and an older one is not`() {
        val gate = LatestOnly()
        val first = gate.begin()
        assertTrue(gate.isCurrent(first))
        val second = gate.begin()
        assertFalse(gate.isCurrent(first))
        assertTrue(gate.isCurrent(second))
    }

    @Test
    fun `cancel makes the ticket in flight stale`() {
        val gate = LatestOnly()
        val ticket = gate.begin()
        gate.cancel()
        assertFalse(gate.isCurrent(ticket))
    }
}
