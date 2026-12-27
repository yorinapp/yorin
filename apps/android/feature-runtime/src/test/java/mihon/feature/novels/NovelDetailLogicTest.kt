package mihon.feature.novels

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelChapter

class NovelDetailLogicTest {

    private fun chapter(
        id: Long,
        order: Long = id,
        read: Boolean = false,
        progress: Double = 0.0,
        lastRead: Long = 0,
        downloaded: Boolean = false,
        name: String = "Chapter $id",
    ) = NovelChapter.create("c$id", name).copy(
        id = id,
        sourceOrder = order,
        read = read,
        progress = progress,
        lastRead = lastRead,
        downloaded = downloaded,
    )

    @Test
    fun `continue opens the chapter in progress, else the next unread`() {
        val chapters = listOf(chapter(1, read = true), chapter(2, progress = 0.4, lastRead = 5), chapter(3))
        NovelDetailLogic.resume(chapters)?.id shouldBe 2
        NovelDetailLogic.resume(listOf(chapter(1, read = true), chapter(2), chapter(3)))?.id shouldBe 2
        NovelDetailLogic.resume(listOf(chapter(1), chapter(2, read = true), chapter(3)))?.id shouldBe 3
        NovelDetailLogic.resume(listOf(chapter(1, read = true), chapter(2, read = true)))?.id shouldBe 1
        NovelDetailLogic.resume(emptyList()) shouldBe null
    }

    @Test
    fun `progress counts read chapters and partial ones`() {
        NovelDetailLogic.progress(
            listOf(chapter(1, read = true), chapter(2, progress = 0.5), chapter(3), chapter(4)),
        ) shouldBe
            0.375
    }

    @Test
    fun `time left uses the default chapter length`() {
        val chapters = listOf(chapter(1, read = true), chapter(2, progress = 0.5))
        NovelDetailLogic.minutesLeft(chapters, 230.0, chapterWords = 2300) shouldBe 5.0
    }

    @Test
    fun `visible chapters filter, sort and flip`() {
        val chapters =
            listOf(chapter(2, downloaded = true), chapter(1, name = "Prologue"), chapter(3, downloaded = true))
        NovelDetailLogic.visible(chapters, "", true, false).map { it.id } shouldBe listOf(1L, 2L, 3L)
        NovelDetailLogic.visible(chapters, "", false, false).map { it.id } shouldBe listOf(3L, 2L, 1L)
        NovelDetailLogic.visible(chapters, "prolog", true, false).map { it.id } shouldBe listOf(1L)
        NovelDetailLogic.visible(chapters, "", true, true).map { it.id } shouldBe listOf(2L, 3L)
    }

    @Test
    fun `mark previous and download next skip what is done`() {
        val chapters =
            listOf(chapter(1), chapter(2, read = true), chapter(3, downloaded = true), chapter(4), chapter(5))
        NovelDetailLogic.previousIds(chapters, chapters[3]) shouldBe listOf(1L, 2L, 3L)
        NovelDetailLogic.nextToDownload(chapters, chapters[1], 2).map { it.id } shouldBe listOf(4L, 5L)
    }

    @Test
    fun `the download percent needs a known size and stays within 0 to 100`() {
        NovelDetailLogic.downloadPercent(50, null) shouldBe null
        NovelDetailLogic.downloadPercent(50, 0) shouldBe null
        NovelDetailLogic.downloadPercent(0, 200) shouldBe 0
        NovelDetailLogic.downloadPercent(50, 200) shouldBe 25
        NovelDetailLogic.downloadPercent(300, 200) shouldBe 100
    }
}
