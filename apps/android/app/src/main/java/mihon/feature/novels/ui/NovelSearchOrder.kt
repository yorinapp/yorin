package mihon.feature.novels.ui

import mihon.feature.novels.runtime.NovelRuntimeException

/** What a source's row in the Novels search shows, in the order the rows are listed. */
enum class SearchRowKind { RESULTS, LOADING, CHECK, FAILED, EMPTY }

object NovelSearchOrder {

    fun kind(loading: Boolean, itemCount: Int, error: Throwable?): SearchRowKind = when {
        loading -> SearchRowKind.LOADING
        error is NovelRuntimeException.Challenge -> SearchRowKind.CHECK
        error != null -> SearchRowKind.FAILED
        itemCount > 0 -> SearchRowKind.RESULTS
        else -> SearchRowKind.EMPTY
    }

    /**
     * Sources with results first, in the order they answered, then the ones still loading, the ones that need a quick
     * check, the failures, and the sources with no results last. Rows of one kind keep their arrival order.
     */
    fun <T> order(rows: List<T>, kind: (T) -> SearchRowKind, arrival: (T) -> Long): List<T> =
        rows.sortedWith(compareBy<T>({ kind(it).ordinal }, { arrival(it) }))
}
