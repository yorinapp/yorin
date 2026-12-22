package mihon.feature.sources.browse

import mihon.feature.sources.AvailableSource
import mihon.feature.sources.SourceGrouping
import mihon.feature.sources.SourceKind

/** An installed source as Browse lists it, whatever the mode. */
interface Listed {
    val key: String
    val name: String

    /** A language code, `suwayomi:<server>` for a server's sources, or empty when it has none. */
    val lang: String
    val pinned: Boolean
    val lastUsed: Boolean
}

/** The four switches of "Show in Sources". */
data class ViewOptions(
    val lastUsed: Boolean = true,
    val pinned: Boolean = true,
    val groupByLanguage: Boolean = true,
    val getMore: Boolean = true,
)

/** Installed sources sharing a language (or a server). */
data class LangGroup<T : Listed>(val lang: String, val rows: List<T>)

/** What Browse › Sources shows of the installed sources, in order. */
data class BrowsePlan<T : Listed>(
    val lastUsed: List<T>,
    val pinned: List<T>,
    /** Language groups; empty when [flat] is used. */
    val groups: List<LangGroup<T>>,
    /** The one A–Z list ("Sources · N") when grouping is off. */
    val flat: List<T>?,
) {
    val isEmpty: Boolean get() = lastUsed.isEmpty() && pinned.isEmpty() && groups.isEmpty() && flat.isNullOrEmpty()
}

/** One repository's card in Get more. */
data class RepoCard(
    val repoUrl: String,
    val notInstalled: Int,
    /** Language codes of what it offers, yours first. */
    val languages: List<String>,
    /** The first sources, for the expanded card; empty on the others. */
    val shown: List<AvailableSource>,
    val expanded: Boolean,
)

/** Grouping, ordering and Get more selection of Browse › Sources (`docs/design/browse-sources`). */
object BrowseSourcesPlanner {

    /** Sources the first Get more card shows before "Show all". */
    const val CARD_ROWS = 3

    private const val SERVER_PREFIX = "suwayomi:"

    private fun rank(lang: String) = when {
        lang.startsWith(SERVER_PREFIX) -> 0
        lang.isEmpty() -> 2
        else -> 1
    }

    private val groupOrder: Comparator<String> = compareBy<String>(::rank).thenBy { it }

    private fun <T : Listed> byName(): Comparator<T> = compareBy<T>({ it.name.lowercase() }, { it.key })

    /**
     * Last used first, then Pinned, then the rest by language (or one A–Z list). A source shows once: where its
     * section is on, the first of Last used, Pinned and the rest that applies.
     */
    fun <T : Listed> plan(sources: List<T>, query: String, options: ViewOptions): BrowsePlan<T> {
        val text = query.trim()
        val matching = if (text.isEmpty()) sources else sources.filter { it.matches(text) }
        val used = if (options.lastUsed) matching.filter { it.lastUsed } else emptyList()
        val rest1 = matching - used.toSet()
        val pinned = if (options.pinned) rest1.filter { it.pinned } else emptyList()
        val rest = rest1 - pinned.toSet()
        val sortedUsed = used.sortedWith(byName())
        val sortedPinned = pinned.sortedWith(byName())
        if (!options.groupByLanguage) {
            return BrowsePlan(sortedUsed, sortedPinned, emptyList(), rest.sortedWith(byName()))
        }
        val groups = rest.groupBy { it.lang }
            .toSortedMap(groupOrder)
            .map { (lang, rows) -> LangGroup(lang, rows.sortedWith(byName())) }
        return BrowsePlan(sortedUsed, sortedPinned, groups, null)
    }

    private fun Listed.matches(text: String) = name.contains(text, ignoreCase = true)

    /** The kinds [kind] reads from the repositories: books are the LNReader plugins. */
    private fun offers(kind: SourceKind): Set<SourceKind> = when (kind) {
        SourceKind.NOVELS, SourceKind.BOOKS -> setOf(SourceKind.NOVELS)
        SourceKind.ALL -> SourceKind.entries.toSet()
        else -> setOf(kind)
    }

    /**
     * One card per repository with uninstalled sources of [kind] in your [languages]. The most to install comes
     * first and is [RepoCard.expanded] with its first [CARD_ROWS] sources. [query] filters by name.
     */
    fun getMore(
        available: List<AvailableSource>,
        kind: SourceKind,
        languages: List<String>,
        query: String = "",
    ): List<RepoCard> {
        val kinds = offers(kind)
        val text = query.trim()
        val inKind = available.filter { it.kind in kinds && (text.isEmpty() || it.name.contains(text, true)) }
        val cards = inKind.groupBy { it.repoUrl }.mapNotNull { (url, offered) ->
            val grouped = SourceGrouping.group(offered, languages)
            val own = grouped.sections.filter { it.open }
            val count = own.sumOf { it.count }
            if (count == 0) {
                null
            } else {
                Triple(url, count, own)
            }
        }.sortedWith(compareBy({ -it.second }, { it.first }))
        return cards.mapIndexed { index, (url, count, own) ->
            RepoCard(
                repoUrl = url,
                notInstalled = count,
                languages = own.map { it.lang },
                shown = if (index == 0) own.flatMap { it.sources }.take(CARD_ROWS) else emptyList(),
                expanded = index == 0,
            )
        }
    }

    /** How many uninstalled sources [kind] offers in your languages, over every repository. */
    fun installable(
        available: List<AvailableSource>,
        kind: SourceKind,
        languages: List<String>,
    ): List<AvailableSource> =
        SourceGrouping.group(available.filter { it.kind in offers(kind) }, languages)
            .sections.filter { it.open }.flatMap { it.sources }
}
