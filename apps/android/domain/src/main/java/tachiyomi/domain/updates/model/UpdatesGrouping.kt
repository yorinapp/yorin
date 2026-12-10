package tachiyomi.domain.updates.model

/** How Updates folds a manga's new chapters into one row; the names are the values synced with iOS. */
enum class UpdatesGrouping {
    BySeries,
    ByWeek,
    ByDay,
    Never,
}
