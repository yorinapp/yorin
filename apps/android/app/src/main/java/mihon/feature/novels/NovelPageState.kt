package mihon.feature.novels

import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelIds

/**
 * What a novel's title page offers, from the entry's own fields only (`contracts/fixtures/novels/page/page-states.json`).
 * A book entry is `sha256:<hex>` with a stored format; anything else is a web novel, whatever its source name or
 * the user's kind tag say. [Input.hasBookFiles] only adds the "Book files" action to a web novel.
 */
object NovelPageState {

    enum class Entry { WEB, BOOK }

    enum class Primary { READ_CHAPTERS, OPEN_EPUB, OPEN_PDF, OPEN_EXTERNAL, BOOK_FILES, IMPORT_AGAIN, NONE }

    /** What the Contents section lists (`contents` in the fixture). */
    enum class Contents { TOC, CHAPTERS, OUTLINE, NONE }

    enum class Reader { CHAPTERS, EPUB, PDF, EXTERNAL, NONE }

    data class Input(
        val url: String,
        val fileFormat: String?,
        val hasBookFiles: Boolean,
        val chapterCount: Int,
        val fileMissing: Boolean,
    )

    data class State(
        val entry: Entry,
        val primary: Primary,
        val reader: Reader,
        val chapterList: Boolean,
        val contents: Contents,
        val updates: Boolean,
        val bookFilesAction: Boolean,
        val badge: String?,
    ) {
        val isBook: Boolean get() = entry == Entry.BOOK
    }

    fun of(input: Input): State {
        val format = input.fileFormat?.lowercase()
        if (format != null && input.url.startsWith("sha256:")) {
            val (primary, reader) = when {
                input.fileMissing -> Primary.IMPORT_AGAIN to Reader.NONE
                format == "epub" -> Primary.OPEN_EPUB to Reader.EPUB
                format == "pdf" -> Primary.OPEN_PDF to Reader.PDF
                else -> Primary.OPEN_EXTERNAL to Reader.EXTERNAL
            }
            val epubChapters = reader == Reader.EPUB && input.chapterCount > 0
            val contents = when {
                epubChapters -> Contents.TOC
                reader == Reader.PDF -> Contents.OUTLINE
                else -> Contents.NONE
            }
            return State(Entry.BOOK, primary, reader, epubChapters, contents, false, false, format.uppercase())
        }
        // Files only (no chapters): the chapter list is not shown, "Book files" is the way in.
        val chapters = input.chapterCount > 0 || !input.hasBookFiles
        val primary = when {
            input.chapterCount > 0 -> Primary.READ_CHAPTERS
            input.hasBookFiles -> Primary.BOOK_FILES
            else -> Primary.NONE
        }
        return State(
            Entry.WEB,
            primary,
            if (chapters) Reader.CHAPTERS else Reader.NONE,
            chapters,
            if (chapters) Contents.CHAPTERS else Contents.NONE,
            true,
            input.hasBookFiles,
            null,
        )
    }

    /** The stored format of a book: its file's extension (`fb2.zip` stays whole), `epub` when only the hash is known. */
    fun storedFormat(novel: Novel): String? {
        if (!NovelIds.isBookEntry(novel)) return null
        return novel.filePath?.substringAfterLast('/')?.substringAfter('.', "")?.lowercase()
            ?.takeIf { it.isNotEmpty() } ?: "epub"
    }

    private fun bookSha(novel: Novel): String? =
        novel.fileSha256 ?: novel.filePath?.substringAfterLast('/')?.substringBefore('.')?.takeIf { it.isNotEmpty() }

    /** The entry's page state; [fileMissing] is whether a book's file is gone from this device. */
    fun of(novel: Novel, hasBookFiles: Boolean, chapterCount: Int, fileMissing: Boolean): State = of(
        Input(
            url = bookSha(novel)?.let { "sha256:$it" } ?: novel.url,
            fileFormat = storedFormat(novel),
            hasBookFiles = hasBookFiles,
            chapterCount = chapterCount,
            fileMissing = fileMissing,
        ),
    )
}
