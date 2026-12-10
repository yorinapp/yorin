package shiori.domain.novel.model

import shiori.domain.media.model.MediaSources
import java.security.MessageDigest

/** Source ids and keys for novels (`contracts/fixtures/novels/ids.json`). */
object NovelIds {
    /** Local EPUB/PDF books. */
    val LOCAL_SOURCE_ID: Long = MediaSources.sourceId("novel/local")

    val GUTENBERG_SOURCE_ID: Long = MediaSources.sourceId("novel/gutenberg")

    /** A novel imported from an AniList/MAL list before it is matched to a source. */
    val TRACKER_SOURCE_ID: Long = MediaSources.sourceId("novel/tracker")

    /** The url of a novel imported from a tracker list: `anilist:<id>`, `mal:<id>` or `hardcover:<id>`. */
    fun trackerUrl(provider: String, remoteId: Long): String = "$provider:$remoteId"

    /** Books and tracker-list entries have no plugin: nothing to refresh, no chapters to fetch. */
    fun hasPlugin(sourceId: Long): Boolean = sourceId != LOCAL_SOURCE_ID && sourceId != TRACKER_SOURCE_ID

    /** A book (a file, whoever it came from: local, an OPDS server, Project Gutenberg) has no plugin either. */
    fun hasPlugin(novel: Novel): Boolean = !isBookEntry(novel) && hasPlugin(novel.sourceId)

    /**
     * A downloaded or imported whole book: the entry holds a file (or the hash of one that a restore has not got back
     * yet). The user's kind tag and the source never decide this: a web novel tagged "Book" is still a web novel.
     */
    fun isBookEntry(novel: Novel): Boolean = novel.fileSha256 != null || novel.filePath != null

    /**
     * The kind of a novel account sync creates from another device's library row (`contracts/fixtures/sync`): the
     * row's own `novel_kind` when it names one, else a book for a `sha256:` url and for the source ids of imported
     * books, Project Gutenberg and the device's OPDS servers ([bookSources]), else the kind the device's other novels
     * of that source have ([siblingKind]), else a web novel.
     */
    fun syncKind(
        declared: String?,
        sourceId: Long,
        url: String,
        siblingKind: NovelKind? = null,
        bookSources: Set<Long> = emptySet(),
    ): NovelKind {
        declared?.let(NovelKind::fromSyncName)?.let { return it }
        val book = url.startsWith("sha256:") || sourceId == LOCAL_SOURCE_ID || sourceId == GUTENBERG_SOURCE_ID ||
            sourceId in bookSources
        return if (book) NovelKind.BOOK else siblingKind ?: NovelKind.WEB
    }

    fun lnReaderSourceId(pluginId: String): Long = MediaSources.sourceId("lnreader|$pluginId")

    /** [serverUrl] as saved: trimmed, without a trailing slash; [user] empty when anonymous. */
    fun opdsSourceId(serverUrl: String, user: String): Long = MediaSources.sourceId("opds/$serverUrl/$user")

    /** The url of a local book: `sha256:<lowercase hex of the whole file>`. */
    fun localBookUrl(fileBytes: ByteArray): String = localBookUrl(sha256Hex(fileBytes))

    fun localBookUrl(sha256Hex: String): String = "sha256:$sha256Hex"

    fun itemKey(sourceId: Long, url: String): String = "novel:$sourceId:$url"

    fun unitKey(chapterUrl: String): String = "ch:$chapterUrl"

    /** Splits on the first two colons only, since a url may hold colons. */
    fun parseItemKey(key: String): Pair<Long, String>? {
        val parts = key.split(':', limit = 3)
        if (parts.size != 3 || parts[0] != "novel") return null
        return (parts[1].toLongOrNull() ?: return null) to parts[2]
    }

    fun sha256Hex(bytes: ByteArray): String =
        MessageDigest.getInstance("SHA-256").digest(bytes).joinToString("") { "%02x".format(it) }
}
