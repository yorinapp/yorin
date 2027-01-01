package mihon.feature.novels

import io.kotest.matchers.shouldBe
import mihon.feature.novels.runtime.PluginChapter
import org.junit.jupiter.api.Test

class NovelSyncTest {

    @Test
    fun `chapters are deduplicated and numbered from the plugin or the name`() {
        val rows = NovelSync.toChapters(
            listOf(
                PluginChapter(name = "Vol. 2 Ch. 12", path = "/a", chapterNumber = null),
                PluginChapter(name = "Vol. 2 Ch. 12 (again)", path = "/a"),
                PluginChapter(name = "Interlude", path = "/b", chapterNumber = 12.5),
            ),
        )
        rows.map { it.url } shouldBe listOf("/a", "/b")
        rows[0].number shouldBe 12.0
        rows[0].volume shouldBe 2.0
        rows[1].number shouldBe 12.5
        rows[1].volume shouldBe -1.0
    }

    @Test
    fun `release times understand dates and date-times`() {
        NovelSync.parseTime("2026-11-02") shouldBe 1_793_577_600_000L
        NovelSync.parseTime("2026-11-02T00:00:00Z") shouldBe 1_793_577_600_000L
        NovelSync.parseTime("yesterday") shouldBe 0L
        NovelSync.parseTime(null) shouldBe 0L
    }
}
