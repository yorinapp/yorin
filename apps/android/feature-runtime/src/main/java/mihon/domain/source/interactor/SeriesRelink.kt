package mihon.domain.source.interactor

import eu.kanade.tachiyomi.network.HttpException
import eu.kanade.tachiyomi.source.model.SManga

/** When a stored series can't be found at its source any more, and how to find it again from the source's own list. */
object SeriesRelink {

    /**
     * Whether [error] looks like the source not finding the series from what is stored: the site answering 404 or
     * 410 for it, or the extension missing a value it keeps in the series' memo. A site that is down or refusing us
     * says nothing about the stored series.
     */
    fun isStaleLink(error: Throwable): Boolean = generateSequence(error) { it.cause }.take(MAX_CAUSES).any {
        (it is HttpException && (it.code == 404 || it.code == 410)) || it is NullPointerException
    }

    /**
     * The one result titled like [title] (ignoring case and spacing); null for none or several. When [author] is
     * known, a result that names a different author isn't it, and it settles several results of the same title.
     */
    fun match(title: String, results: List<SManga>, author: String? = null): SManga? {
        val wanted = normalized(title)
        if (wanted.isEmpty()) return null
        val titled = results.filter { runCatching { normalized(it.title) }.getOrDefault("") == wanted }
            .distinctBy { it.url }
        val wantedAuthor = author?.let(::normalized).orEmpty()
        val candidates = if (wantedAuthor.isEmpty()) {
            titled
        } else {
            titled.filter {
                val theirs = runCatching { it.author }.getOrNull()?.let(::normalized).orEmpty()
                theirs.isEmpty() || theirs == wantedAuthor
            }
        }
        return candidates.singleOrNull()
    }

    private fun normalized(title: String) = title.trim().replace(Regex("\\s+"), " ").lowercase()

    private const val MAX_CAUSES = 8
}
