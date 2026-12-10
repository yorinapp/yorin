package yorin.sync

import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import java.util.TreeMap

/*
 * What one device tells the others in folder sync, field for field as iOS SyncModels.swift and SyncCoding.swift
 * define it (port of apps/desktop/crates/yorin-sync/src/model.rs). Short keys; a field left at its default and
 * never changed is omitted.
 */

/** Milliseconds since 1970, as iOS `Millis`. */
typealias Millis = Long

/** Encodes a syncable value (Boolean, Long, Double, String, List, null or one of the model values). */
internal fun valueToJ(value: Any?): J = when (value) {
    null -> J.Null
    is Boolean -> J.Bool(value)
    is Long -> J.Int(value)
    is Double -> J.Double(value)
    is String -> J.Str(value)
    is List<*> -> J.Arr(value.map(::valueToJ))
    is SyncLibraryState -> value.toJ()
    is SyncCustomInfo -> value.toJ()
    is SyncTrackLink -> value.toJ()
    is MediaSyncTrackLink -> value.toJ()
    is NovelLocator -> value.toJ()
    is SyncSettingValue -> value.toJ()
    else -> error("not a sync value: ${value::class}")
}

/** What `winsTie` compares: `JSONEncoder().encode([value])` with sorted keys and escaped slashes. */
private fun tieKey(value: Any?): String = encodeJson(J.Arr(listOf(valueToJ(value))), escapeSlashes = true)

private fun winsTie(a: Any?, b: Any?): Boolean {
    if (a is SyncLibraryState && b is SyncLibraryState) return a.winsTie(b)
    return utf8Order.compare(tieKey(a), tieKey(b)) > 0
}

/**
 * A value and when it last changed, in milliseconds (`Stamped`). 0 means "never changed on any device since sync
 * was set up" and loses to any real change. Encoded as `[value, time]`.
 */
data class Stamped<T>(val value: T, val updatedAt: Millis) {
    /** Last writer wins; a tie goes to the value whose encoding is larger (true beats false). */
    fun merged(other: Stamped<T>): Stamped<T> {
        if (updatedAt != other.updatedAt) return if (updatedAt > other.updatedAt) this else other
        if (value == other.value) return this
        return if (winsTie(value, other.value)) this else other
    }

    internal fun toJ(): J = J.Arr(listOf(valueToJ(value), J.Int(updatedAt)))

    /** `encode(_:forKey:unless:)`: left out when at its default and never changed. */
    internal fun encodeUnless(o: ObjBuilder, key: String, default: T) {
        if (updatedAt != 0L || value != default) o.put(key, toJ())
    }

    companion object {
        fun <T> unset(value: T): Stamped<T> = Stamped(value, 0L)

        internal fun <T> fromJ(value: JsonElement, decode: (JsonElement) -> T): Stamped<T> {
            val items = asArr(value, "stamped value")
            if (items.size < 2) fail("stamped value: expected [value, time]")
            return Stamped(decode(items[0]), int(items[1], "stamp time"))
        }

        /** An absent key is the default, never changed. */
        internal fun <T> decodeOr(obj: JsonObject, key: String, default: T, decode: (JsonElement) -> T): Stamped<T> {
            val element = opt(obj, key) ?: return unset(default)
            return wrap(key) { fromJ(element, decode) }
        }
    }
}

internal inline fun <T> wrap(key: String, block: () -> T): T = try {
    block()
} catch (e: DecodeException) {
    throw DecodeException("$key: ${e.message}")
}

internal fun <T> decodeStamped(obj: JsonObject, key: String, decode: (JsonElement) -> T): Stamped<T> =
    wrap(key) { Stamped.fromJ(req(obj, key), decode) }

internal val boolDecoder: (JsonElement) -> Boolean = { boolean(it, "bool") }
internal val intDecoder: (JsonElement) -> Long = { int(it, "int") }
internal val doubleDecoder: (JsonElement) -> Double = { double(it, "double") }
internal val stringDecoder: (JsonElement) -> String = { string(it, "string") }
internal val stringsDecoder: (JsonElement) -> List<String> = { e -> asArr(e, "array").map(stringDecoder) }
internal val intsDecoder: (JsonElement) -> List<Long> = { e -> asArr(e, "array").map(intDecoder) }
internal fun <T> optionDecoder(inner: (JsonElement) -> T): (JsonElement) -> T? =
    { if (it is JsonNull) null else inner(it) }

internal fun putUnlessZero(o: ObjBuilder, key: String, value: Long) {
    if (value != 0L) o.put(key, J.Int(value))
}

internal fun <T> decodeList(o: JsonObject, key: String, item: (JsonElement) -> T): List<T> {
    val value = opt(o, key) ?: return emptyList()
    return asArr(value, key).map(item)
}

/** Library membership (`SyncLibraryState`). A removal is `favorite == false` with a newer time: the tombstone. */
data class SyncLibraryState(val favorite: Boolean, val dateAdded: Millis) {
    internal fun toJ(): J = obj {
        put("f", J.Bool(favorite))
        put("a", J.Int(dateAdded))
    }

    /** In the library beats not in it, then the later date. */
    internal fun winsTie(other: SyncLibraryState): Boolean =
        if (favorite != other.favorite) favorite else dateAdded > other.dateAdded

    companion object {
        internal fun none(): Stamped<SyncLibraryState> = Stamped.unset(SyncLibraryState(false, 0))

        internal fun fromJ(value: JsonElement): SyncLibraryState {
            val o = asObj(value, "library")
            return SyncLibraryState(boolean(req(o, "f"), "f"), int(req(o, "a"), "a"))
        }
    }
}

/** The user's edits to a manga's details (`manga_custom_info`), without the source's values. */
data class SyncCustomInfo(
    val title: String? = null,
    val author: String? = null,
    val artist: String? = null,
    val description: String? = null,
    val genre: String? = null,
    val status: Long? = null,
) {
    internal fun toJ(): J = obj {
        putOpt("t", jStrOpt(title))
        putOpt("au", jStrOpt(author))
        putOpt("ar", jStrOpt(artist))
        putOpt("d", jStrOpt(description))
        putOpt("g", jStrOpt(genre))
        putOpt("s", jIntOpt(status))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncCustomInfo {
            val o = asObj(value, "custom info")
            return SyncCustomInfo(
                optString(o, "t"),
                optString(o, "au"),
                optString(o, "ar"),
                optString(o, "d"),
                optString(o, "g"),
                optInt(o, "s"),
            )
        }
    }
}

/** A category (`SyncCategory`); media categories use the same shape with `sort` always "". */
data class SyncCategory(
    val id: String,
    val name: Stamped<String>,
    val order: Stamped<Long> = Stamped.unset(0L),
    val flags: Stamped<Long> = Stamped.unset(0L),
    /** The category's own manga sort: J2K's one-letter code in `manga_order`, or "" for the library sort. */
    val sort: Stamped<String> = Stamped.unset(""),
    val deleted: Stamped<Boolean> = Stamped.unset(false),
) {
    internal fun toJ(): J = obj {
        put("id", J.Str(id))
        put("n", name.toJ())
        put("o", order.toJ())
        put("f", flags.toJ())
        sort.encodeUnless(this, "so", "")
        put("x", deleted.toJ())
    }

    companion object {
        /** What a category's `manga_order` syncs as: a sort code, or "" for anything else (a manual order). */
        fun syncedSort(mangaOrder: String): String =
            if (mangaOrder.codePointCount(0, mangaOrder.length) == 1) mangaOrder else ""

        internal fun fromJ(value: JsonElement): SyncCategory {
            val o = asObj(value, "category")
            return SyncCategory(
                id = string(req(o, "id"), "id"),
                name = decodeStamped(o, "n", stringDecoder),
                order = decodeStamped(o, "o", intDecoder),
                flags = decodeStamped(o, "f", intDecoder),
                sort = Stamped.decodeOr(o, "so", "", stringDecoder),
                deleted = decodeStamped(o, "x", boolDecoder),
            )
        }
    }
}

/** Which entry on a tracker; tokens never leave the device (`SyncTrackLink`). */
data class SyncTrackLink(
    val mediaId: Long,
    val libraryId: Long?,
    val title: String,
    val url: String,
    val totalChapters: Long,
    val isPrivate: Boolean,
) {
    internal fun toJ(): J = obj {
        put("m", J.Int(mediaId))
        putOpt("l", jIntOpt(libraryId))
        put("t", J.Str(title))
        put("u", J.Str(url))
        put("n", J.Int(totalChapters))
        put("p", J.Bool(isPrivate))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncTrackLink {
            val o = asObj(value, "track link")
            return SyncTrackLink(
                int(req(o, "m"), "m"),
                optInt(o, "l"),
                string(req(o, "t"), "t"),
                string(req(o, "u"), "u"),
                int(req(o, "n"), "n"),
                boolean(req(o, "p"), "p"),
            )
        }
    }
}

/** A manga tracker entry (`SyncTrack`: every key written and required). */
data class SyncTrack(
    val syncId: Long,
    val link: Stamped<SyncTrackLink>,
    val status: Stamped<Long>,
    val score: Stamped<Double>,
    val progress: Stamped<Double>,
    val deleted: Stamped<Boolean>,
) {
    internal fun toJ(): J = obj {
        put("id", J.Int(syncId))
        put("l", link.toJ())
        put("s", status.toJ())
        put("sc", score.toJ())
        put("p", progress.toJ())
        put("x", deleted.toJ())
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncTrack {
            val o = asObj(value, "track")
            return SyncTrack(
                syncId = int(req(o, "id"), "id"),
                link = decodeStamped(o, "l", SyncTrackLink::fromJ),
                status = decodeStamped(o, "s", intDecoder),
                score = decodeStamped(o, "sc", doubleDecoder),
                progress = decodeStamped(o, "p", doubleDecoder),
                deleted = decodeStamped(o, "x", boolDecoder),
            )
        }
    }
}

/** The device a position was last set on (`SyncPositionDevice`). */
data class SyncPositionDevice(val id: String, val name: String) {
    internal fun toJ(): J = obj {
        put("i", J.Str(id))
        put("n", J.Str(name))
    }

    companion object {
        /** A malformed device never costs the chapter: it only labels the position (`try?` in iOS). */
        internal fun lenient(value: JsonElement?): SyncPositionDevice? {
            val o = value as? JsonObject ?: return null
            val id = (o["i"] as? kotlinx.serialization.json.JsonPrimitive)?.takeIf { it.isString }?.content
            val name = (o["n"] as? kotlinx.serialization.json.JsonPrimitive)?.takeIf { it.isString }?.content
            return if (id != null && name != null) SyncPositionDevice(id, name) else null
        }
    }
}

/** What a device needs to create a chapter it doesn't have yet (`SyncChapterInfo`). */
data class SyncChapterInfo(
    val name: String,
    val number: Double,
    val scanlator: String?,
    val dateUpload: Millis,
    val sourceOrder: Long,
    /** When the chapter arrived as an update (after the manga was added); absent when it came with the manga. */
    val dateFetch: Millis?,
) {
    internal fun toJ(): J = obj {
        put("n", J.Str(name))
        put("c", J.Double(number))
        putOpt("s", jStrOpt(scanlator))
        put("d", J.Int(dateUpload))
        put("o", J.Int(sourceOrder))
        putOpt("f", jIntOpt(dateFetch))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncChapterInfo {
            val o = asObj(value, "chapter info")
            return SyncChapterInfo(
                string(req(o, "n"), "n"),
                double(req(o, "c"), "c"),
                optString(o, "s"),
                int(req(o, "d"), "d"),
                int(req(o, "o"), "o"),
                optInt(o, "f"),
            )
        }
    }
}

/** A chapter's read state and history (`SyncChapter`). */
data class SyncChapter(
    val url: String,
    val info: SyncChapterInfo? = null,
    val read: Stamped<Boolean> = Stamped.unset(false),
    val bookmark: Stamped<Boolean> = Stamped.unset(false),
    val lastPageRead: Stamped<Long> = Stamped.unset(0L),
    /** Where `lastPageRead` was set; it travels with it (format 3). */
    val lastPageDevice: SyncPositionDevice? = null,
    val lastRead: Millis = 0,
    val timeRead: Millis = 0,
    val historyCleared: Millis = 0,
) {
    /** The history the merged values leave: none if it was cleared after the last read. */
    val hasHistory: Boolean get() = lastRead > 0 && lastRead > historyCleared

    internal fun toJ(): J = obj {
        put("u", J.Str(url))
        putOpt("i", info?.toJ())
        read.encodeUnless(this, "r", false)
        bookmark.encodeUnless(this, "b", false)
        lastPageRead.encodeUnless(this, "p", 0L)
        putOpt("pd", lastPageDevice?.toJ())
        putUnlessZero(this, "h", lastRead)
        putUnlessZero(this, "ht", timeRead)
        putUnlessZero(this, "hc", historyCleared)
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncChapter {
            val o = asObj(value, "chapter")
            return SyncChapter(
                url = string(req(o, "u"), "u"),
                info = opt(o, "i")?.let(SyncChapterInfo::fromJ),
                read = Stamped.decodeOr(o, "r", false, boolDecoder),
                bookmark = Stamped.decodeOr(o, "b", false, boolDecoder),
                lastPageRead = Stamped.decodeOr(o, "p", 0L, intDecoder),
                lastPageDevice = SyncPositionDevice.lenient(o["pd"]),
                lastRead = optInt(o, "h") ?: 0,
                timeRead = optInt(o, "ht") ?: 0,
                historyCleared = optInt(o, "hc") ?: 0,
            )
        }
    }
}

/** Cross-device identity of a manga: its source and URL (`SyncMangaKey`). Ordered as `(source, url)`. */
data class SyncMangaKey(val source: Long, val url: String) : Comparable<SyncMangaKey> {
    /** As `sync_changes.key` stores it: `source \n url`. */
    fun stored(): String = "$source\n$url"

    override fun compareTo(other: SyncMangaKey): Int =
        source.compareTo(other.source).takeIf { it != 0 } ?: utf8Order.compare(url, other.url)
}

/** One manga (`SyncManga`). */
data class SyncManga(
    val key: SyncMangaKey,
    val title: String = "",
    val author: String? = null,
    val artist: String? = null,
    val genre: String? = null,
    val status: Long = 0,
    val thumbnailUrl: String? = null,
    val sourceName: String? = null,
    val library: Stamped<SyncLibraryState> = SyncLibraryState.none(),
    /** Per-series reader settings (`mangas.viewer`). */
    val viewerFlags: Stamped<Long> = Stamped.unset(0L),
    /** Chapter sort, filter and display (`mangas.chapter_flags`). */
    val chapterFlags: Stamped<Long> = Stamped.unset(0L),
    /** Scanlators hidden from the chapters (`mangas.filtered_scanlators`), sorted. */
    val excludedScanlators: Stamped<List<String>> = Stamped.unset(emptyList()),
    /** Category ids (`SyncCategory.id`), sorted. */
    val categories: Stamped<List<String>> = Stamped.unset(emptyList()),
    val customInfo: Stamped<SyncCustomInfo?> = Stamped.unset(null),
    val tracks: List<SyncTrack> = emptyList(),
    val chapters: List<SyncChapter> = emptyList(),
) {
    internal fun toJ(): J = obj {
        put("s", J.Int(key.source))
        put("u", J.Str(key.url))
        put("t", J.Str(title))
        putOpt("au", jStrOpt(author))
        putOpt("ar", jStrOpt(artist))
        putOpt("g", jStrOpt(genre))
        if (status != 0L) put("st", J.Int(status))
        putOpt("th", jStrOpt(thumbnailUrl))
        putOpt("sn", jStrOpt(sourceName))
        put("l", library.toJ())
        viewerFlags.encodeUnless(this, "v", 0L)
        chapterFlags.encodeUnless(this, "cf", 0L)
        excludedScanlators.encodeUnless(this, "xs", emptyList())
        categories.encodeUnless(this, "c", emptyList())
        customInfo.encodeUnless(this, "e", null)
        if (tracks.isNotEmpty()) put("tr", J.Arr(tracks.map(SyncTrack::toJ)))
        if (chapters.isNotEmpty()) put("ch", J.Arr(chapters.map(SyncChapter::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncManga {
            val o = asObj(value, "manga")
            return SyncManga(
                key = SyncMangaKey(int(req(o, "s"), "s"), string(req(o, "u"), "u")),
                title = optString(o, "t") ?: "",
                author = optString(o, "au"),
                artist = optString(o, "ar"),
                genre = optString(o, "g"),
                status = optInt(o, "st") ?: 0,
                thumbnailUrl = optString(o, "th"),
                sourceName = optString(o, "sn"),
                library = Stamped.decodeOr(o, "l", SyncLibraryState.none().value, SyncLibraryState::fromJ),
                viewerFlags = Stamped.decodeOr(o, "v", 0L, intDecoder),
                chapterFlags = Stamped.decodeOr(o, "cf", 0L, intDecoder),
                excludedScanlators = Stamped.decodeOr(o, "xs", emptyList(), stringsDecoder),
                categories = Stamped.decodeOr(o, "c", emptyList(), stringsDecoder),
                customInfo = Stamped.decodeOr(o, "e", null, optionDecoder(SyncCustomInfo::fromJ)),
                tracks = decodeList(o, "tr", SyncTrack::fromJ),
                chapters = decodeList(o, "ch", SyncChapter::fromJ),
            )
        }
    }
}

/** One device's categories and manga (`SyncSnapshot`; both keys required). */
data class SyncSnapshot(
    val categories: List<SyncCategory> = emptyList(),
    val manga: List<SyncManga> = emptyList(),
) {
    internal fun toJ(): J = obj {
        put("c", J.Arr(categories.map(SyncCategory::toJ)))
        put("m", J.Arr(manga.map(SyncManga::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): SyncSnapshot {
            val o = asObj(value, "snapshot")
            return SyncSnapshot(
                asArr(req(o, "c"), "c").map(SyncCategory::fromJ),
                asArr(req(o, "m"), "m").map(SyncManga::fromJ),
            )
        }
    }
}

// Extras

/** A setting's value (`SyncSettingValue`), tagged in JSON (`{"i": 2}`). */
sealed interface SyncSettingValue {
    data class Bool(val value: Boolean) : SyncSettingValue
    data class Int(val value: Long) : SyncSettingValue
    data class Double(val value: kotlin.Double) : SyncSettingValue
    data class Str(val value: String) : SyncSettingValue
    data class Strings(val value: List<String>) : SyncSettingValue

    fun toJ(): J = obj {
        when (val v = this@SyncSettingValue) {
            is Bool -> put("b", J.Bool(v.value))
            is Int -> put("i", J.Int(v.value))
            is Double -> put("d", J.Double(v.value))
            is Str -> put("s", J.Str(v.value))
            is Strings -> put("a", J.Arr(v.value.map(::jStr)))
        }
    }

    companion object {
        /** Tags are tried in iOS's order (b, i, d, s, a); an unknown tag makes the entry unreadable. */
        internal fun fromJ(value: JsonElement): SyncSettingValue {
            val o = asObj(value, "setting")
            opt(o, "b")?.let { return Bool(boolean(it, "b")) }
            opt(o, "i")?.let { return Int(int(it, "i")) }
            opt(o, "d")?.let { return Double(double(it, "d")) }
            opt(o, "s")?.let { return Str(string(it, "s")) }
            opt(o, "a")?.let { return Strings(stringsDecoder(it)) }
            fail("unknown setting value")
        }
    }
}

/**
 * Settings by key, and custom covers by manga key (`source \n url`): a cover is the name of a small JPEG in
 * `covers/<name>.jpg`, null once it was reset (`SyncExtras`). Android publishes none and passes others' through.
 */
data class SyncExtras(
    val settings: Map<String, Stamped<SyncSettingValue>> = emptyMap(),
    val covers: Map<String, Stamped<String?>> = emptyMap(),
) {
    fun isEmpty(): Boolean = settings.isEmpty() && covers.isEmpty()

    internal fun toJ(): J = obj {
        if (settings.isNotEmpty()) put("st", J.Obj(settings.map { (k, v) -> k to v.toJ() }))
        if (covers.isNotEmpty()) put("cv", J.Obj(covers.map { (k, v) -> k to v.toJ() }))
    }

    companion object {
        /** Per key, the latest change wins; the same result in any order. */
        fun merge(all: Iterable<SyncExtras>): SyncExtras {
            val settings = TreeMap<String, Stamped<SyncSettingValue>>(utf8Order)
            val covers = TreeMap<String, Stamped<String?>>(utf8Order)
            for (extras in all) {
                for ((key, value) in extras.settings) {
                    settings[key] = settings[key]?.merged(value) ?: value
                }
                for ((key, value) in extras.covers) {
                    covers[key] = covers[key]?.merged(value) ?: value
                }
            }
            return SyncExtras(settings, covers)
        }

        /** A manga key (`source \n url`) back as source and URL. */
        fun mangaKey(key: String): SyncMangaKey? {
            val i = key.indexOf('\n')
            if (i < 0) return null
            val source = key.substring(0, i).toLongOrNull() ?: return null
            return SyncMangaKey(source, key.substring(i + 1))
        }

        /** Entries this build cannot read (a value type added later) are skipped, not fatal. */
        internal fun fromJ(value: JsonElement): SyncExtras {
            val o = asObj(value, "extras")
            val settings = TreeMap<String, Stamped<SyncSettingValue>>(utf8Order)
            val covers = TreeMap<String, Stamped<String?>>(utf8Order)
            opt(o, "st")?.let { st ->
                for ((key, v) in asObj(st, "st")) {
                    runCatching { Stamped.fromJ(v, SyncSettingValue::fromJ) }.getOrNull()?.let { settings[key] = it }
                }
            }
            opt(o, "cv")?.let { cv ->
                for ((key, v) in asObj(cv, "cv")) {
                    runCatching { Stamped.fromJ(v, optionDecoder(stringDecoder)) }.getOrNull()
                        ?.let { covers[key] = it }
                }
            }
            return SyncExtras(settings, covers)
        }
    }
}
