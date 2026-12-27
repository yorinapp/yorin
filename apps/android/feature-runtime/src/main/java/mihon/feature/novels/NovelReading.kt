package mihon.feature.novels

import kotlin.math.roundToInt

/** Reading-time arithmetic shared by the title page, the library badges and the reader (iOS `NovelReadingMath`). */
object NovelReadingMath {
    const val DEFAULT_WORDS_PER_MINUTE = 230.0

    /** Reading time needed before the measured speed replaces the default. */
    const val MEASURED_AFTER_MS = 10 * 60 * 1000L

    private val SPEED_RANGE = 80.0..600.0

    /** Words in a chapter nothing is known about (about 9 minutes at 230 wpm). */
    const val FALLBACK_CHAPTER_WORDS = 2070

    /** The measured speed after 10 minutes of reading, else the default. */
    fun wordsPerMinute(wordsRead: Double, readMs: Long): Double {
        if (readMs < MEASURED_AFTER_MS || wordsRead <= 0) return DEFAULT_WORDS_PER_MINUTE
        return (wordsRead / (readMs / 60000.0)).coerceIn(SPEED_RANGE)
    }

    /** Words in a chapter's HTML: tags dropped, entities left as they are (the count is an estimate). */
    fun wordCount(html: String): Int {
        var count = 0
        var inTag = false
        var inWord = false
        for (char in html) {
            when {
                char == '<' -> {
                    inTag = true
                    inWord = false
                }
                char == '>' -> inTag = false
                inTag -> Unit
                char.isWhitespace() -> inWord = false
                !inWord -> {
                    inWord = true
                    count++
                }
            }
        }
        return count
    }

    fun minutes(words: Double, wordsPerMinute: Double = DEFAULT_WORDS_PER_MINUTE): Double =
        maxOf(0.0, words) / maxOf(1.0, wordsPerMinute)

    /** What "time left" says; the screens turn it into text. */
    sealed interface TimeLeft {
        data object None : TimeLeft
        data object UnderMinute : TimeLeft
        data class Minutes(val minutes: Int) : TimeLeft
        data class Hours(val hours: Int, val minutes: Int, val about: Boolean) : TimeLeft
    }

    fun timeLeft(minutes: Double): TimeLeft {
        val rounded = minutes.roundToInt()
        if (minutes <= 0.05 || rounded <= 0) return if (minutes > 0) TimeLeft.UnderMinute else TimeLeft.None
        if (rounded < 60) return TimeLeft.Minutes(rounded)
        val hours = rounded / 60
        val rest = rounded % 60
        return when {
            hours >= 10 || rest == 0 -> TimeLeft.Hours(hours + if (rest >= 30 && hours >= 10) 1 else 0, 0, true)
            rest < 5 -> TimeLeft.Hours(hours, 0, true)
            else -> TimeLeft.Hours(hours, rest, false)
        }
    }

    fun percent(progress: Double): Int = (progress.coerceIn(0.0, 1.0) * 100).roundToInt()
}

/** Volume and number from a plugin's chapter name ("Vol. 3 Ch. 12", "Volume 2 - Chapter 7.5"). */
object NovelChapterNaming {
    private val VOLUME = Regex("""\bvol(?:ume)?\.?\s*(\d+(?:\.\d+)?)""", RegexOption.IGNORE_CASE)
    private val CHAPTER = Regex("""\b(?:ch(?:apter)?|ep(?:isode)?)\.?\s*(\d+(?:\.\d+)?)""", RegexOption.IGNORE_CASE)

    fun volume(name: String): Double? = VOLUME.find(name)?.groupValues?.get(1)?.toDoubleOrNull()

    fun chapterNumber(name: String): Double? = CHAPTER.find(name)?.groupValues?.get(1)?.toDoubleOrNull()

    /**
     * The number a chapter is shown by ("48"), or null to show its name: a book's chapters are titled sections, so
     * "Ch. 3" would hide what they are called.
     */
    fun displayNumber(number: Double, isBook: Boolean): String? =
        number.takeIf { it >= 0 && !isBook }?.let(::formatNumber)

    /** "48", or "7.5". */
    fun formatNumber(number: Double): String =
        if (number == number.toLong().toDouble()) number.toLong().toString() else number.toString()
}

/** Chapters of one volume; [volume] is null for chapters with none. */
data class NovelVolumeGroup<T>(val volume: Double?, val items: List<T>)

object NovelChapterGrouping {
    /**
     * Groups in the order of first appearance. A book with no volumes at all gives one group with a null volume,
     * which the screens show without a header.
     */
    fun <T> groups(items: List<T>, volume: (T) -> Double): List<NovelVolumeGroup<T>> {
        val buckets = LinkedHashMap<Double?, MutableList<T>>()
        items.forEach { item ->
            val value = volume(item)
            buckets.getOrPut(value.takeIf { it >= 0 }) { ArrayList() } += item
        }
        return buckets.map { (key, list) -> NovelVolumeGroup(key, list) }
    }
}

/** A plugin's status words and the stored code (the same codes as manga: 1 ongoing, 2 completed, ...). */
object NovelStatus {
    fun code(text: String?): Long? = when (text?.trim()?.lowercase()) {
        "ongoing" -> 1
        "completed" -> 2
        "licensed" -> 3
        "cancelled", "canceled" -> 5
        "on hiatus", "hiatus" -> 6
        "unknown" -> 0
        else -> null
    }
}
