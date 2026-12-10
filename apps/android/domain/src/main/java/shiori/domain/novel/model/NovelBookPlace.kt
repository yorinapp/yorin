package shiori.domain.novel.model

/**
 * The book takes the page's place (docs/NOVELS_PLAN.md, "Book files" > "Import"; fixture
 * `contracts/fixtures/novels/download/replace-cases.json`): after a book file is downloaded from a plugin entry that has
 * no chapters of its own, the book entry replaces it in the library (categories, date added, tracks, the `details`
 * link) and the entry leaves. A web novel with chapters keeps everything. The same rules run once at startup over books
 * downloaded before this existed.
 */
object NovelBookPlace {

    /** `novel_external_id` provider of the catalog details link. */
    const val DETAILS_PROVIDER = "details"

    /** What the rules look at in one `novel` row. */
    data class Entry(
        val id: Long,
        val sourceId: Long,
        val url: String,
        /** The row holds a stored book file. */
        val downloaded: Boolean,
        val chapterCount: Long,
        val favorite: Boolean,
        val dateAdded: Long,
        /** Sorted ascending. */
        val categories: List<Long>,
        /** Sorted by tracker. */
        val tracks: List<Track>,
        /** The `details` link row's value, if any. */
        val details: String?,
    )

    data class Track(val tracker: Long, val remoteId: Long)

    /** Where the title page goes after a download. */
    enum class Navigate {
        /** The book opens in the entry's place in the navigation history. */
        REPLACE,

        /** The entry's page stays. */
        STAY,
    }

    /** No stored file and no chapters: a catalogue entry that only offers files (its page's reader is `none`). */
    fun filesOnly(entry: Entry): Boolean = !entry.downloaded && entry.chapterCount == 0L

    /** Whether [book] was downloaded from [web]: same source, a stored file, url `<web url>#file:...`. */
    fun isFileOf(web: Entry, book: Entry): Boolean =
        book.id != web.id && book.sourceId == web.sourceId && book.downloaded &&
            book.url.startsWith(web.url + "#file:")

    /** The books take [web]'s place (the fixture's `takePlace`); returns the entry and the books after. */
    fun takePlace(web: Entry, books: List<Entry>): Pair<Entry, List<Entry>> {
        val after = books.sortedBy { it.id }.map { b ->
            var next = b.copy(favorite = true)
            if (web.favorite) {
                next =
                    next.copy(
                        categories = (b.categories + web.categories).distinct().sorted(),
                        dateAdded = web.dateAdded,
                    )
            }
            if (next.details == null) next = next.copy(details = web.details)
            next
        }.toMutableList()
        val kept = mutableListOf<Track>()
        web.tracks.sortedBy { it.tracker }.forEach { track ->
            val index = after.indexOfFirst { b -> b.tracks.none { it.tracker == track.tracker } }
            if (index >= 0) {
                after[index] = after[index].copy(tracks = (after[index].tracks + track).sortedBy { it.tracker })
            } else {
                kept += track
            }
        }
        var webAfter = web.copy(tracks = kept)
        if (web.favorite) webAfter = webAfter.copy(favorite = false, categories = emptyList())
        return webAfter to after
    }

    /**
     * After [book] was downloaded from [web]'s page at [now]: the book is in the library, and it takes a files-only
     * entry's place. Returns the entry, the book and where the page goes.
     */
    fun afterDownload(web: Entry, book: Entry, now: Long): Triple<Entry, Entry, Navigate> {
        val inLibrary = if (book.favorite) book else book.copy(favorite = true, dateAdded = now)
        if (!filesOnly(web)) return Triple(web, inLibrary, Navigate.STAY)
        val (webAfter, books) = takePlace(web, listOf(inLibrary))
        return Triple(webAfter, books.single(), Navigate.REPLACE)
    }

    /** The startup pass: every files-only entry in the library with downloaded books gives them its place. */
    fun cleanup(entries: List<Entry>): List<Entry> {
        val all = entries.sortedBy { it.id }.toMutableList()
        for (i in all.indices) {
            val web = all[i]
            if (!web.favorite || !filesOnly(web)) continue
            val books = all.filter { isFileOf(web, it) }
            if (books.isEmpty()) continue
            val (webAfter, booksAfter) = takePlace(web, books)
            all[i] = webAfter
            booksAfter.forEach { b -> all[all.indexOfFirst { it.id == b.id }] = b }
        }
        return all
    }
}
