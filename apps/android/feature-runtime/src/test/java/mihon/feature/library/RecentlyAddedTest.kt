package mihon.feature.library

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import kotlin.time.Duration.Companion.days

class RecentlyAddedTest {

    private val now = 1_800_000_000_000L

    private fun daysAgo(days: Int) = now - days.days.inWholeMilliseconds

    private data class Title(val name: String, val addedAt: Long)

    private fun pick(vararg titles: Title) = RecentlyAdded.pick(titles.toList(), now) { it.addedAt }.map { it.name }

    @Test
    fun `the last 30 days, newest first`() {
        pick(
            Title("old", daysAgo(31)),
            Title("edge", daysAgo(30)),
            Title("week", daysAgo(7)),
            Title("today", daysAgo(0)),
        ) shouldBe listOf("today", "week", "edge")
    }

    @Test
    fun `a title with no recorded time or a time ahead of now`() {
        pick(Title("never", 0), Title("ahead", now + 60_000), Title("day", daysAgo(1))) shouldBe listOf("ahead", "day")
    }

    @Test
    fun `at most 20 titles and nothing when none is new`() {
        val many = (1..25).map { Title("t$it", now - it * 1000L) }
        RecentlyAdded.pick(many, now) { it.addedAt }.map { it.name } shouldBe (1..20).map { "t$it" }
        pick(Title("old", daysAgo(90))) shouldBe emptyList()
    }

    @Test
    fun `days ago counts whole days and never goes below today`() {
        RecentlyAdded.daysAgo(daysAgo(0), now) shouldBe 0
        RecentlyAdded.daysAgo(now - 23 * 3_600_000L, now) shouldBe 0
        RecentlyAdded.daysAgo(daysAgo(2) - 1000, now) shouldBe 2
        RecentlyAdded.daysAgo(now + 5000, now) shouldBe 0
    }
}
