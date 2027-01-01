package mihon.feature.media.core

/**
 * Which season each episode of an anime source's flat list belongs to (iOS `EpisodeSeasonInference`, desktop
 * `episode_seasons`, checked against `contracts/fixtures/episode-seasons`), so the title opens in the same seasons
 * layout as a Movies & TV show. A source that gives season numbers is trusted; otherwise "S2E5" / "Season 2" / "2x05"
 * in the names, then a restart in the numbering (12, 11 … 1, 12, 11 … 1). Nothing found, or a single season, gives
 * [UNSET] for every episode, so a plain list stays exactly as it is.
 */
object EpisodeSeasonInference {

    /** The stored value of "no season" (`media_episode.season_number`). */
    const val UNSET = -1.0

    /** One episode of the source's list; [season] is the season the source itself gave, if any. */
    data class Entry(val title: String?, val number: Double, val season: Double? = null)

    /** One season number per entry, in the same order ([UNSET] when the list is one season). */
    fun seasons(entries: List<Entry>): List<Double> {
        val none = List(entries.size) { UNSET }
        if (entries.size <= 1) return none
        val found = fromSource(entries) ?: fromNames(entries) ?: fromRestarts(entries)
        return found?.takeIf { it.toSet().size > 1 } ?: none
    }

    private fun fromSource(entries: List<Entry>): List<Double>? {
        if (entries.none { (it.season ?: -1.0) >= 0 }) return null
        return entries.map { entry -> entry.season?.takeIf { it >= 0 } ?: 1.0 }
    }

    private val patterns = listOf(
        Regex("""\bS(\d{1,2})\s*[ .·:-]?\s*E(?:P)?\s*\d""", RegexOption.IGNORE_CASE),
        Regex("""\bseason\s*(\d{1,2})\b""", RegexOption.IGNORE_CASE),
        Regex("""\b(\d{1,2})x\d{1,3}\b"""),
    )

    /** The season a name gives ("S2E5", "Season 2", "2x05"), if any. */
    fun seasonNamed(title: String): Double? =
        patterns.firstNotNullOfOrNull { it.find(title)?.groupValues?.get(1)?.toDoubleOrNull() }

    /** Every episode must say its season, or follow one that does (the list's first or last must). */
    private fun fromNames(entries: List<Entry>): List<Double>? {
        val named = entries.map { entry -> entry.title?.let(::seasonNamed) }
        if (named.first() == null && named.last() == null) return null
        if (named.count { it != null } * 2 < entries.size) return null
        // Names that start late: the leading ones belong to the first season named.
        val first = named.firstNotNullOfOrNull { it } ?: 1.0
        var previous: Double? = null
        return named.map { value ->
            previous = value ?: previous
            previous ?: first
        }
    }

    /**
     * A numbering that starts over. Lists run oldest or newest first; each run needs three episodes, and a list that
     * has Sub and Dub copies of the same episodes is not seasons.
     */
    private fun fromRestarts(entries: List<Entry>): List<Double>? {
        val titles = entries.mapNotNull { it.title }.joinToString(" ").lowercase()
        if ("dub" in titles || "(sub" in titles) return null
        val numbers = entries.map { it.number }
        val steps = numbers.zipWithNext()
        val ascending = steps.count { (a, b) -> b > a } >= steps.count { (a, b) -> b < a }
        val runs = mutableListOf(mutableListOf(0))
        for (index in 1 until numbers.size) {
            val restart = if (ascending) {
                numbers[index] <= numbers[index - 1]
            } else {
                numbers[index] >= numbers[index - 1]
            }
            if (restart) runs += mutableListOf(index) else runs.last() += index
        }
        if (runs.size < 2 || runs.any { it.size < 3 }) return null
        val result = MutableList(entries.size) { UNSET }
        runs.forEachIndexed { position, run ->
            val season = (if (ascending) position + 1 else runs.size - position).toDouble()
            run.forEach { result[it] = season }
        }
        return result
    }
}
