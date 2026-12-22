package mihon.feature.novels

/** Continuous scroll: which chapter the reader should be holding below the one being read, and what crossing means. */
object NovelContinuous {

    /**
     * The chapter (by index in reading order) to append next: always one past the active chapter, so the next one
     * is there before the reader gets to it. Null when it is already appended or the book ends.
     */
    fun nextToAppend(count: Int, active: Int, last: Int): Int? {
        val wanted = active + 1
        return if (wanted in 0 until count && wanted > last) last + 1 else null
    }

    /** The chapter to put above the first one held when the one being read is that first one; null at the book's start. */
    fun previousToPrepend(active: Int, first: Int): Int? = if (active == first && first > 0) first - 1 else null

    /** Moving to a later chapter means the one left was read to its end; moving back marks nothing. */
    fun finishedLeaving(from: Int, to: Int): Boolean = to > from

    /** The index of the chapter [id] among [ids], or -1. */
    fun indexOf(ids: List<Long>, id: Long): Int = ids.indexOf(id)
}

/** The auto-scroll speed: steps of the stored setting (0 = off), and the speed a first start uses. */
object NovelAutoScroll {
    const val MIN = 1
    const val MAX = 10
    const val DEFAULT = 3

    fun clamp(speed: Int): Int = speed.coerceIn(MIN, MAX)

    /** The speed one step faster or slower, kept in range. */
    fun step(speed: Int, faster: Boolean): Int = clamp(if (speed <= 0) DEFAULT else speed + if (faster) 1 else -1)

    /** The stored speed to resume with: the last one, or [DEFAULT] when none was ever chosen. */
    fun resume(stored: Int): Int = if (stored <= 0) DEFAULT else clamp(stored)
}
