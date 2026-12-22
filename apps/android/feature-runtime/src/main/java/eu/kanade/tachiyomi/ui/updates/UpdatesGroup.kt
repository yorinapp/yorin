package eu.kanade.tachiyomi.ui.updates

import eu.kanade.tachiyomi.util.lang.toLocalDate
import kotlinx.datetime.DatePeriod
import kotlinx.datetime.DayOfWeek
import kotlinx.datetime.LocalDate
import kotlinx.datetime.isoDayNumber
import kotlinx.datetime.minus
import tachiyomi.domain.updates.model.UpdatesGrouping

/**
 * One Updates row: the newest chapter of a manga in a period, with the period's other chapters of the same
 * manga folded under it (iOS `RecentsLogic.updateSections`). [date] is the day the row's chapter was fetched.
 */
data class UpdatesGroup(
    val head: UpdatesItem,
    val extra: List<UpdatesItem>,
    val date: LocalDate,
    val period: String,
) {
    val key: String = "${head.update.mangaId}-$period"
    val all: List<UpdatesItem> get() = listOf(head) + extra
}

/**
 * Groups updates per manga and period: a day, a week starting on [firstDayOfWeek], the whole series, or not at
 * all. The list arrives newest fetch first; each group takes the place of its first chapter, and that chapter is
 * the row, as iOS puts the newest chapter on top.
 */
fun groupUpdates(
    items: List<UpdatesItem>,
    grouping: UpdatesGrouping = UpdatesGrouping.ByDay,
    firstDayOfWeek: DayOfWeek = DayOfWeek.MONDAY,
): List<UpdatesGroup> {
    val byKey = LinkedHashMap<Pair<Long, String>, MutableList<UpdatesItem>>()
    for (item in items) {
        val day = item.update.dateFetch.toLocalDate()
        val period = when (grouping) {
            UpdatesGrouping.BySeries -> "series"
            UpdatesGrouping.ByWeek -> {
                val back = (day.dayOfWeek.isoDayNumber - firstDayOfWeek.isoDayNumber + 7) % 7
                "week-${day.minus(DatePeriod(days = back))}"
            }
            UpdatesGrouping.ByDay -> "day-$day"
            UpdatesGrouping.Never -> "chapter-${item.update.chapterId}"
        }
        byKey.getOrPut(item.update.mangaId to period) { mutableListOf() }.add(item)
    }
    return byKey.map { (key, group) ->
        UpdatesGroup(group.first(), group.drop(1), group.first().update.dateFetch.toLocalDate(), key.second)
    }
}
