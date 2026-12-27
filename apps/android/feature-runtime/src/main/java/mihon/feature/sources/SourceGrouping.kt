package mihon.feature.sources

/** A source a repository offers, as grouping reads it. */
interface Offered {
    val id: String
    val name: String

    /** A language code (`en`, `pt-BR`); `multi`, `all` and an empty code are one: `all`. */
    val lang: String
    val popular: Boolean
    val runnable: Boolean
    val installed: Boolean

    /** Seconds of the last update, for Newest. */
    val updated: Long
}

enum class SourceOrder { POPULAR, AZ, NEWEST }

data class LanguageSection<T : Offered>(
    val lang: String,
    /** One of your languages: open. */
    val open: Boolean,
    val count: Int,
    val sources: List<T>,
) {
    /** Rows shown first: [VISIBLE_ROWS] for an open section, none for a folded one. */
    val visible: Int get() = if (open) minOf(VISIBLE_ROWS, count) else 0
    val more: Int get() = count - visible
}

data class GroupedSources<T : Offered>(
    val sections: List<LanguageSection<T>>,
    /** Sources left out because the device can't run them. */
    val leftOut: Int,
    val total: Int,
) {
    /** The popular sources of the open sections: the ones the Add sheet ticks first. */
    val ticked: List<String>
        get() = sections.filter { it.open }.flatMap { s -> s.sources.filter { it.popular }.map { it.id } }
}

const val VISIBLE_ROWS = 5

/** Get more, the Add sheet's pick list and the big-repo page (`contracts/fixtures/sources/group-cases.json`). */
object SourceGrouping {

    private fun normalize(lang: String): String {
        val l = lang.trim().lowercase()
        return if (l.isEmpty() || l == "multi" || l == "all") "all" else l
    }

    private fun <T : Offered> comparator(order: SourceOrder): Comparator<T> = Comparator { a, b ->
        val lead = when (order) {
            SourceOrder.POPULAR -> b.popular.compareTo(a.popular)
            SourceOrder.NEWEST -> b.updated.compareTo(a.updated)
            SourceOrder.AZ -> 0
        }
        if (lead != 0) return@Comparator lead
        val byName = a.name.lowercase().compareTo(b.name.lowercase())
        if (byName != 0) byName else a.id.compareTo(b.id)
    }

    /** [keepInstalled]: the big-repo page lists installed sources too (marked); Get more and Add skip them. */
    fun <T : Offered> group(
        sources: List<T>,
        languages: List<String>,
        order: SourceOrder = SourceOrder.POPULAR,
        keepInstalled: Boolean = false,
        showEvery: Boolean = false,
    ): GroupedSources<T> {
        val offered = if (keepInstalled) sources else sources.filterNot { it.installed }
        val runnable = offered.filter { it.runnable }
        val byLang = runnable.groupBy { normalize(it.lang) }
        val sort = comparator<T>(order)
        fun make(
            lang: String,
            list: List<T>,
            open: Boolean,
        ) = LanguageSection(lang, open, list.size, list.sortedWith(sort))

        val sections = mutableListOf<LanguageSection<T>>()
        val taken = HashSet<String>()
        for (picked in languages) {
            val key = normalize(picked)
            val list = byLang[key]
            if (list == null || !taken.add(key)) continue
            sections += make(if (key == "all") "all" else picked, list, open = true)
        }
        byLang.entries.filter { it.key !in taken }
            .sortedWith(compareBy<Map.Entry<String, List<T>>>({ -it.value.size }, { it.key }))
            .forEach { sections += make(it.key, it.value, open = showEvery) }
        return GroupedSources(sections, offered.size - runnable.size, runnable.size)
    }
}
