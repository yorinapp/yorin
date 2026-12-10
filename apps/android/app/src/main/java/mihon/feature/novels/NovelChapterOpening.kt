package mihon.feature.novels

/**
 * The chapter opening the reader draws: a small kicker ("Chapter 5") over the title. Only chapters with a number (web
 * and light novels) get one; "Chapter 5: The Stair" and "5. The Stair" become kicker "Chapter 5" and title "The
 * Stair". A book's chapters keep the title as the book wrote it (it opens with its own heading).
 */
object NovelChapterOpening {

    data class Opening(val kicker: String, val title: String)

    fun of(name: String, number: Double?, book: Boolean): Opening {
        if (book || number == null || !number.isFinite()) return Opening("", name)
        val n = NovelChapterNaming.formatNumber(number)
        val quoted = Regex.escape(n)
        val stripped = name
            .replace(
                Regex(
                    "^\\s*(?:chapter|ch\\.?|episode|ep\\.?)\\s*$quoted\\b\\s*[:.\\-–—]?\\s*",
                    RegexOption.IGNORE_CASE,
                ),
                "",
            )
            .replace(Regex("^\\s*$quoted\\s*[:.\\-–—]\\s+"), "")
            .trim()
        return Opening("Chapter $n", stripped.ifEmpty { name })
    }
}
