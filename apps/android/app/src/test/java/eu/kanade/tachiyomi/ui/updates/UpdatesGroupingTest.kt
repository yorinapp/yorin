package eu.kanade.tachiyomi.ui.updates

import eu.kanade.tachiyomi.data.download.model.Download
import io.kotest.matchers.shouldBe
import kotlinx.datetime.DayOfWeek
import kotlinx.datetime.LocalDate
import kotlinx.datetime.TimeZone
import kotlinx.datetime.toInstant
import org.junit.jupiter.api.Test
import tachiyomi.domain.manga.model.MangaCover
import tachiyomi.domain.updates.model.UpdatesGrouping
import tachiyomi.domain.updates.model.UpdatesWithRelations
import kotlin.time.Instant

class UpdatesGroupingTest {

    private fun item(chapterId: Long, mangaId: Long, fetched: Instant) = UpdatesItem(
        update = UpdatesWithRelations(
            mangaId = mangaId,
            mangaTitle = "Manga $mangaId",
            chapterId = chapterId,
            chapterName = "Chapter $chapterId",
            scanlator = null,
            chapterUrl = "/$chapterId",
            read = false,
            bookmark = false,
            lastPageRead = 0,
            sourceId = 1,
            dateFetch = fetched,
            coverData = MangaCover(mangaId, 1, true, null, null),
        ),
        downloadStateProvider = { Download.State.NOT_DOWNLOADED },
        downloadProgressProvider = { 0 },
    )

    private fun at(day: Int, hour: Int) =
        kotlinx.datetime.LocalDateTime(2026, 12, day, hour, 0).toInstant(TimeZone.currentSystemDefault())

    @Test
    fun `chapters of one manga fetched on one day fold under the first`() {
        val groups = groupUpdates(
            listOf(item(4, 1, at(8, 12)), item(3, 1, at(8, 12)), item(2, 1, at(8, 9)), item(1, 1, at(8, 8))),
        )
        groups.size shouldBe 1
        groups[0].head.update.chapterId shouldBe 4
        groups[0].extra.map { it.update.chapterId } shouldBe listOf(3L, 2L, 1L)
    }

    @Test
    fun `another day or another manga starts its own group, in list order`() {
        val groups = groupUpdates(
            listOf(item(5, 1, at(8, 12)), item(9, 2, at(8, 11)), item(4, 1, at(8, 10)), item(3, 1, at(7, 20))),
        )
        groups.map { it.head.update.chapterId } shouldBe listOf(5L, 9L, 3L)
        groups[0].extra.map { it.update.chapterId } shouldBe listOf(4L)
        groups[2].extra shouldBe emptyList()
    }

    private val week = listOf(
        item(6, 1, at(10, 9)), // Thursday
        item(5, 1, at(9, 9)), // Wednesday
        item(4, 2, at(8, 9)),
        item(3, 1, at(6, 9)), // Sunday, the week before
        item(2, 1, at(5, 9)),
    )

    @Test
    fun `by day groups per manga and fetch day`() {
        groupUpdates(week, UpdatesGrouping.ByDay).map { it.head.update.chapterId } shouldBe listOf(6L, 5L, 4L, 3L, 2L)
    }

    @Test
    fun `by week groups per manga and week from the first day of the week`() {
        val monday = groupUpdates(week, UpdatesGrouping.ByWeek, DayOfWeek.MONDAY)
        monday.map { it.head.update.chapterId } shouldBe listOf(6L, 4L, 3L)
        monday[0].extra.map { it.update.chapterId } shouldBe listOf(5L)
        monday[2].extra.map { it.update.chapterId } shouldBe listOf(2L)
        // With Sunday first, the Sunday joins the week after it
        val sunday = groupUpdates(week, UpdatesGrouping.ByWeek, DayOfWeek.SUNDAY)
        sunday.map { it.head.update.chapterId } shouldBe listOf(6L, 4L, 2L)
        sunday[0].extra.map { it.update.chapterId } shouldBe listOf(5L, 3L)
    }

    @Test
    fun `by series gives one row per manga dated by its newest chapter`() {
        val groups = groupUpdates(week, UpdatesGrouping.BySeries)
        groups.map { it.head.update.chapterId } shouldBe listOf(6L, 4L)
        groups[0].extra.map { it.update.chapterId } shouldBe listOf(5L, 3L, 2L)
        groups[0].date shouldBe LocalDate(2026, 12, 10)
    }

    @Test
    fun `never keeps every chapter on its own row`() {
        val groups = groupUpdates(week, UpdatesGrouping.Never)
        groups.map { it.head.update.chapterId } shouldBe listOf(6L, 5L, 4L, 3L, 2L)
        groups.all { it.extra.isEmpty() } shouldBe true
    }
}
