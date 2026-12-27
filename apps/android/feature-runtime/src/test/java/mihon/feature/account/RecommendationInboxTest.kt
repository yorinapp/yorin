package mihon.feature.account

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import yorin.account.Recommendation
import yorin.account.SharedItem

class RecommendationInboxTest {

    private fun rec(id: String, kind: String, at: Long, seen: Boolean = false) =
        Recommendation(id, "ana", kind, SharedItem(id), "", seen, at)

    private val inbox = listOf(
        rec("a", "manga", 10),
        rec("b", "movie", 50),
        rec("c", "anime", 30, seen = true),
        rec("d", "tv", 40, seen = true),
        rec("e", "anime", 20),
        rec("f", "novel", 5, seen = true),
    )

    @Test
    fun `counts per type with all first`() {
        val counts = RecommendationInbox.counts(inbox)
        counts[RecommendationType.ALL] shouldBe 6
        counts[RecommendationType.ANIME] shouldBe 2
        counts[RecommendationType.MANGA] shouldBe 1
        counts[RecommendationType.MOVIES_TV] shouldBe 2
        counts[RecommendationType.BOOKS] shouldBe 1
    }

    @Test
    fun `a chip with no recommendations is hidden`() {
        RecommendationInbox.chips(inbox.filter { it.kind == "manga" }) shouldBe
            listOf(RecommendationType.ALL, RecommendationType.MANGA)
        RecommendationInbox.chips(emptyList()) shouldBe listOf(RecommendationType.ALL)
    }

    @Test
    fun `groups split unseen from seen and sort newest first`() {
        val groups = RecommendationInbox.groups(inbox, RecommendationType.ALL)
        groups.new.map { it.id } shouldBe listOf("b", "e", "a")
        groups.earlier.map { it.id } shouldBe listOf("d", "c", "f")
    }

    @Test
    fun `a filter narrows both groups`() {
        val groups = RecommendationInbox.groups(inbox, RecommendationType.MOVIES_TV)
        groups.new.map { it.id } shouldBe listOf("b")
        groups.earlier.map { it.id } shouldBe listOf("d")
    }

    @Test
    fun `dismissed ones are not visible and are pruned once gone`() {
        RecommendationInbox.visible(inbox, setOf("a", "f")).map { it.id } shouldBe listOf("b", "c", "d", "e")
        RecommendationInbox.pruned(setOf("a", "zzz"), inbox) shouldBe setOf("a")
    }

    @Test
    fun `unknown kinds count only under all`() {
        val list = listOf(rec("x", "podcast", 1))
        RecommendationInbox.counts(list)[RecommendationType.ALL] shouldBe 1
        RecommendationInbox.groups(list, RecommendationType.ALL).new.size shouldBe 1
        RecommendationInbox.groups(list, RecommendationType.MANGA).new.size shouldBe 0
    }

    @Test
    fun `books and unknown kinds can't be added`() {
        RecommendationInbox.addable("manga") shouldBe true
        RecommendationInbox.addable("tv") shouldBe true
        RecommendationInbox.addable("novel") shouldBe false
        RecommendationInbox.addable("podcast") shouldBe false
    }

    @Test
    fun `a selected chip that disappeared falls back to all`() {
        val chips = listOf(RecommendationType.ALL, RecommendationType.MANGA)
        RecommendationInbox.effectiveFilter(RecommendationType.ANIME, chips) shouldBe RecommendationType.ALL
        RecommendationInbox.effectiveFilter(RecommendationType.MANGA, chips) shouldBe RecommendationType.MANGA
    }
}
