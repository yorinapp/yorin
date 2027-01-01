package mihon.feature.account

import yorin.account.Recommendation

/** The type filters of Friends › For you, in the order the chips show them. */
enum class RecommendationType { ALL, ANIME, MANGA, MOVIES_TV, BOOKS }

/** What For you and Library's "From friends" show: filtered, grouped and sorted, with no UI in it. */
object RecommendationInbox {

    /** The group of [kind] (`manga`, `anime`, `movie`, `tv`, `novel`, `book`); null for one this app doesn't know. */
    fun typeOf(kind: String): RecommendationType? = when (kind.lowercase()) {
        "anime" -> RecommendationType.ANIME
        "manga" -> RecommendationType.MANGA
        "movie", "tv" -> RecommendationType.MOVIES_TV
        "novel", "novels", "book", "books" -> RecommendationType.BOOKS
        else -> null
    }

    /** Whether Add can put the title in the library: manga, anime, movies and TV; Books open the search instead. */
    fun addable(kind: String): Boolean = when (typeOf(kind)) {
        RecommendationType.ANIME, RecommendationType.MANGA, RecommendationType.MOVIES_TV -> true
        else -> false
    }

    /** [selected] if its chip is still shown, else All. */
    fun effectiveFilter(selected: RecommendationType, chips: List<RecommendationType>): RecommendationType =
        if (selected in chips) selected else RecommendationType.ALL

    /** The inbox without what the user swiped away. */
    fun visible(inbox: List<Recommendation>, dismissed: Set<String>): List<Recommendation> =
        inbox.filter { it.id !in dismissed }

    /** Newest first. */
    fun newestFirst(list: List<Recommendation>): List<Recommendation> = list.sortedByDescending { it.createdAt }

    /** Count per chip; All counts every recommendation. */
    fun counts(list: List<Recommendation>): Map<RecommendationType, Int> {
        val counts = RecommendationType.entries.associateWith { 0 }.toMutableMap()
        counts[RecommendationType.ALL] = list.size
        list.forEach { rec -> typeOf(rec.kind)?.let { counts[it] = counts.getValue(it) + 1 } }
        return counts
    }

    /** The chips to show: All, then every type that has at least one recommendation. */
    fun chips(list: List<Recommendation>): List<RecommendationType> {
        val counts = counts(list)
        return RecommendationType.entries.filter { it == RecommendationType.ALL || counts.getValue(it) > 0 }
    }

    /** [list] narrowed to [filter]. */
    fun filtered(list: List<Recommendation>, filter: RecommendationType): List<Recommendation> =
        if (filter == RecommendationType.ALL) list else list.filter { typeOf(it.kind) == filter }

    /** "New" (unseen) and "Earlier" (seen), each newest first. */
    data class Groups(val new: List<Recommendation>, val earlier: List<Recommendation>)

    fun groups(list: List<Recommendation>, filter: RecommendationType): Groups {
        val sorted = newestFirst(filtered(list, filter))
        return Groups(new = sorted.filter { !it.seen }, earlier = sorted.filter { it.seen })
    }

    /** [dismissed] without ids that left the inbox, so the stored set stays small. */
    fun pruned(dismissed: Set<String>, inbox: List<Recommendation>): Set<String> {
        val ids = inbox.mapTo(HashSet()) { it.id }
        return dismissed.filterTo(HashSet()) { it in ids }
    }
}
