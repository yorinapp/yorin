package shiori.domain.library

/**
 * Pinned library titles and media category sections (`contracts/fixtures/library/README.md`): the pure rules, run
 * against `contracts/fixtures/library/cases.json` like iOS `LibraryPins` / `MediaCategorySection` and desktop
 * `library_pins`. A pin is `pinnedAt` in ms, 0 = not pinned.
 */
object LibraryPins {

    /** A stored or received pin time: negatives count as not pinned (0). */
    fun pinnedAt(raw: Long): Long = raw.coerceAtLeast(0)

    /**
     * [items] in the order the library's active sort and filters produced, with pinned titles first: most recently
     * pinned first, equal pin times in their active order. Unpinned titles keep their order.
     */
    fun <T> pinnedFirst(items: List<T>, pinnedAt: (T) -> Long): List<T> {
        val pinned = ArrayList<IndexedValue<T>>()
        val rest = ArrayList<T>(items.size)
        items.forEachIndexed { index, item ->
            if (pinnedAt(pinnedAt(item)) > 0) pinned += IndexedValue(index, item) else rest += item
        }
        if (pinned.isEmpty()) return items
        // sortedWith is stable: equal times keep their active order.
        return pinned.sortedWith(compareByDescending { pinnedAt(pinnedAt(it.value)) }).map { it.value } + rest
    }

    /** A restore's pin: the later of the device's ([local] null for a title the restore creates) and the backup's. */
    fun restored(local: Long?, backup: Long): Long = maxOf(pinnedAt(local ?: 0), pinnedAt(backup))
}

/** The library a media category belongs to; a category without one (null) is shared by both. */
enum class MediaCategorySection(val value: String) {
    ANIME("anime"),
    MOVIES("movies"),
    ;

    companion object {
        /** Exactly `anime` or `movies`; anything else (null, empty, unknown) is shared (null). */
        fun from(raw: String?): MediaCategorySection? = entries.firstOrNull { it.value == raw }

        /** Whether a category with this stored section shows in [library]. */
        fun showsIn(raw: String?, library: MediaCategorySection): Boolean =
            from(raw).let { it == null || it == library }

        /** The categories one library shows, in their order: its own and the shared ones. */
        fun <T> categoriesIn(categories: List<T>, library: MediaCategorySection, section: (T) -> String?): List<T> =
            categories.filter { showsIn(section(it), library) }

        /** A restore's section: a new or shared category takes the backup's; one with a section keeps it. */
        fun restored(local: String?, isNew: Boolean, backup: String?): MediaCategorySection? {
            val own = from(local)
            return if (!isNew && own != null) own else from(backup)
        }
    }
}
