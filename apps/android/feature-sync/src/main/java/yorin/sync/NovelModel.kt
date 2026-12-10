package yorin.sync

import kotlinx.serialization.json.JsonElement
import java.util.TreeMap

/*
 * What one device tells the others about its novels, web novels, light novels and books (docs/media-sync.md,
 * "Novels"). The same envelope, rules and encoding as the media snapshot; the differences are the reading position
 * (an opaque locator with its progress, last writer wins, with the device behind it) and the chapter details (name,
 * number, volume). Port of apps/desktop/crates/yorin-sync/src/novel_model.rs.
 */

/**
 * Cross-device identity of a novel: its source and url (`novel_sync_changes.key`: `source_id \n url`). A local
 * book's source is `md5("novel/local")` and its url `sha256:<hex>`, so it matches across devices too.
 */
data class NovelSyncKey(val source: Long, val url: String) : Comparable<NovelSyncKey> {
    fun stored(): String = "$source\n$url"

    override fun compareTo(other: NovelSyncKey): Int =
        source.compareTo(other.source).takeIf { it != 0 } ?: utf8Order.compare(url, other.url)
}

/** What a device needs to create a chapter it doesn't have yet. */
data class NovelSyncChapterInfo(
    val name: String,
    /** -1 when unknown. */
    val number: Double,
    /** The volume name, "" when none. */
    val volume: String,
    val dateUpload: Millis,
) {
    internal fun toJ(): J = obj {
        put("n", J.Str(name))
        put("no", J.Double(number))
        if (volume.isNotEmpty()) put("vo", J.Str(volume))
        put("d", J.Int(dateUpload))
    }

    companion object {
        internal fun fromJ(value: JsonElement): NovelSyncChapterInfo {
            val o = asObj(value, "chapter info")
            return NovelSyncChapterInfo(
                string(req(o, "n"), "n"),
                double(req(o, "no"), "no"),
                optString(o, "vo") ?: "",
                optInt(o, "d") ?: 0,
            )
        }
    }
}

/** A reading position inside a chapter: the opaque locator and its progress 0...1, always together. */
data class NovelLocator(val locator: String, val progress: Double) {
    internal fun toJ(): J = obj {
        put("l", J.Str(locator))
        put("p", J.Double(progress))
    }

    companion object {
        fun none() = NovelLocator("", 0.0)

        internal fun fromJ(value: JsonElement): NovelLocator {
            val o = asObj(value, "locator")
            return NovelLocator(string(req(o, "l"), "l"), double(req(o, "p"), "p"))
        }
    }
}

/** A chapter's read state, position and history. */
data class NovelSyncChapter(
    val url: String,
    val info: NovelSyncChapterInfo? = null,
    /** Last writer wins; on a tie read beats unread. */
    val read: Stamped<Boolean> = Stamped.unset(false),
    val bookmark: Stamped<Boolean> = Stamped.unset(false),
    /** Last writer wins, so reading a chapter again from the start lowers it everywhere. */
    val locator: Stamped<NovelLocator> = Stamped.unset(NovelLocator.none()),
    /** The device that set the locator; it travels with it. */
    val locatorDevice: SyncPositionDevice? = null,
    val lastRead: Millis = 0,
    val readMs: Millis = 0,
    val historyCleared: Millis = 0,
) {
    /** The history the merged values leave: none if it was cleared after the last read. */
    val hasHistory: Boolean get() = lastRead > 0 && lastRead > historyCleared

    internal fun toJ(): J = obj {
        put("u", J.Str(url))
        putOpt("i", info?.toJ())
        read.encodeUnless(this, "r", false)
        bookmark.encodeUnless(this, "b", false)
        locator.encodeUnless(this, "lo", NovelLocator.none())
        putOpt("ld", locatorDevice?.toJ())
        putUnlessZero(this, "h", lastRead)
        putUnlessZero(this, "ht", readMs)
        putUnlessZero(this, "hc", historyCleared)
    }

    companion object {
        internal fun fromJ(value: JsonElement): NovelSyncChapter {
            val o = asObj(value, "novel chapter")
            return NovelSyncChapter(
                url = string(req(o, "u"), "u"),
                info = opt(o, "i")?.let(NovelSyncChapterInfo::fromJ),
                read = Stamped.decodeOr(o, "r", false, boolDecoder),
                bookmark = Stamped.decodeOr(o, "b", false, boolDecoder),
                locator = Stamped.decodeOr(o, "lo", NovelLocator.none(), NovelLocator::fromJ),
                locatorDevice = SyncPositionDevice.lenient(o["ld"]),
                lastRead = optInt(o, "h") ?: 0,
                readMs = optInt(o, "ht") ?: 0,
                historyCleared = optInt(o, "hc") ?: 0,
            )
        }
    }
}

/** One novel. */
data class NovelSyncEntry(
    val key: NovelSyncKey,
    /** 0 web novel, 1 light novel, 2 book. */
    val kind: Long = 0,
    val title: String = "",
    val author: String? = null,
    val thumbnailUrl: String? = null,
    /** `novel_external_id` (anilist, mal, hardcover, openlibrary, isbn), merged as a union. */
    val externalIds: Map<String, String> = emptyMap(),
    val library: Stamped<SyncLibraryState> = SyncLibraryState.none(),
    val chapterFlags: Stamped<Long> = Stamped.unset(0L),
    val viewerFlags: Stamped<Long> = Stamped.unset(0L),
    /** Novel category ids (`novel_category.sync_uuid`), sorted. */
    val categories: Stamped<List<String>> = Stamped.unset(emptyList()),
    /** Trackers, as media ones (`novel_track`, including Hardcover 7702). */
    val tracks: List<MediaSyncTrack> = emptyList(),
    val chapters: List<NovelSyncChapter> = emptyList(),
) {
    internal fun toJ(): J = obj {
        put("s", J.Int(key.source))
        put("u", J.Str(key.url))
        if (kind != 0L) put("k", J.Int(kind))
        put("t", J.Str(title))
        putOpt("a", jStrOpt(author))
        putOpt("th", jStrOpt(thumbnailUrl))
        if (externalIds.isNotEmpty()) put("ids", J.Obj(externalIds.map { (k, v) -> k to J.Str(v) }))
        put("l", library.toJ())
        chapterFlags.encodeUnless(this, "cf", 0L)
        viewerFlags.encodeUnless(this, "v", 0L)
        categories.encodeUnless(this, "c", emptyList())
        if (tracks.isNotEmpty()) put("tr", J.Arr(tracks.map(MediaSyncTrack::toJ)))
        if (chapters.isNotEmpty()) put("ch", J.Arr(chapters.map(NovelSyncChapter::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): NovelSyncEntry {
            val o = asObj(value, "novel")
            val ids = TreeMap<String, String>(utf8Order)
            opt(o, "ids")?.let { for ((k, v) in asObj(it, "ids")) ids[k] = string(v, "ids") }
            return NovelSyncEntry(
                key = NovelSyncKey(int(req(o, "s"), "s"), string(req(o, "u"), "u")),
                kind = optInt(o, "k") ?: 0,
                title = optString(o, "t") ?: "",
                author = optString(o, "a"),
                thumbnailUrl = optString(o, "th"),
                externalIds = ids,
                library = Stamped.decodeOr(o, "l", SyncLibraryState.none().value, SyncLibraryState::fromJ),
                chapterFlags = Stamped.decodeOr(o, "cf", 0L, intDecoder),
                viewerFlags = Stamped.decodeOr(o, "v", 0L, intDecoder),
                categories = Stamped.decodeOr(o, "c", emptyList(), stringsDecoder),
                tracks = decodeList(o, "tr", MediaSyncTrack::fromJ),
                chapters = decodeList(o, "ch", NovelSyncChapter::fromJ),
            )
        }
    }
}

/** One device's novel categories and novels. */
data class NovelSyncSnapshot(
    val categories: List<SyncCategory> = emptyList(),
    val novels: List<NovelSyncEntry> = emptyList(),
) {
    fun isEmpty(): Boolean = categories.isEmpty() && novels.isEmpty()

    internal fun toJ(): J = obj {
        put("c", J.Arr(categories.map(SyncCategory::toJ)))
        put("n", J.Arr(novels.map(NovelSyncEntry::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): NovelSyncSnapshot {
            val o = asObj(value, "novel snapshot")
            return NovelSyncSnapshot(
                asArr(req(o, "c"), "c").map(SyncCategory::fromJ),
                asArr(req(o, "n"), "n").map(NovelSyncEntry::fromJ),
            )
        }
    }
}
