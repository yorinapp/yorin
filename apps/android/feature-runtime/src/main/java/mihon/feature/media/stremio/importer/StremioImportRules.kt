package mihon.feature.media.stremio.importer

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.longOrNull
import mihon.feature.media.stremio.StremioSecrets
import java.io.ByteArrayOutputStream
import java.time.Instant
import java.time.format.DateTimeParseException
import java.util.Base64
import java.util.zip.DataFormatException
import java.util.zip.Inflater

/**
 * The pure rules of "Import from Stremio" (docs/stremio-import.md), pinned by `contracts/fixtures/stremio-import`:
 * library items, the watched bitfield, merging into Yorin and which add-ons to add.
 */
object StremioImportRules {

    enum class Kind(val code: String) { MOVIE("movie"), SERIES("series"), ANIME("anime") }

    enum class SkipReason(val code: String) {
        MALFORMED("malformed"),
        OTHER_TYPE("otherType"),
        REMOVED("removed"),
        UNKNOWN_ID("unknownId"),
        UNSUPPORTED_TYPE("unsupportedType"),
        NO_PROGRESS("noProgress"),
    }

    data class Resume(val videoId: String, val positionMs: Long, val durationMs: Long?)

    data class Entry(
        val kind: Kind,
        val stremioType: String,
        val imdbId: String?,
        val kitsuId: Long?,
        /** `movie/tt…` or `series/tt…`; null for Kitsu ids, which go through the Kitsu mapping. */
        val stremioUrl: String?,
        val title: String,
        val year: Int?,
        val poster: String?,
        val addedAt: Long,
        val mtime: Long,
        val lastWatched: Long?,
        /** Movies only. */
        val watched: Boolean?,
        /** Series only: Stremio's watched bitfield, decoded with [decodeWatched]. */
        val watchedField: String?,
        val resume: Resume?,
    )

    sealed interface Item {
        data class Library(val entry: Entry) : Item
        data class History(val entry: Entry) : Item
        data class Skipped(val reason: SkipReason) : Item

        val entryOrNull: Entry?
            get() = when (this) {
                is Library -> entry
                is History -> entry
                is Skipped -> null
            }
    }

    /** One `datastoreGet` library item. */
    fun classify(element: JsonElement): Item {
        val item = element as? JsonObject ?: return Item.Skipped(SkipReason.MALFORMED)
        val id = item.string("_id")?.takeIf(String::isNotEmpty)
        val type = item.string("type")?.takeIf(String::isNotEmpty)
        val mtime = item.time("_mtime")
        if (id == null || type == null || mtime == null) return Item.Skipped(SkipReason.MALFORMED)
        if (type == "other") return Item.Skipped(SkipReason.OTHER_TYPE)
        val removed = item.bool("removed")
        val temp = item.bool("temp")
        if (removed && !temp) return Item.Skipped(SkipReason.REMOVED)
        val imdbId = id.takeIf { IMDB.matches(it) }
        val kitsuId = KITSU.matchEntire(id)?.groupValues?.get(1)?.toLongOrNull()
        if (imdbId == null && kitsuId == null) return Item.Skipped(SkipReason.UNKNOWN_ID)
        if (type != "movie" && type != "series") return Item.Skipped(SkipReason.UNSUPPORTED_TYPE)

        val state = item["state"] as? JsonObject ?: JsonObject(emptyMap())
        val timesWatched = state.long("timesWatched")
        val flaggedWatched = state.long("flaggedWatched")
        val timeOffset = state.long("timeOffset")
        val watchedText = state.string("watched")?.takeIf(String::isNotEmpty)
        val videoId = state.string("video_id")?.takeIf(String::isNotEmpty)
        val movie = type == "movie"
        val entry = Entry(
            kind = when {
                kitsuId != null -> Kind.ANIME
                movie -> Kind.MOVIE
                else -> Kind.SERIES
            },
            stremioType = type,
            imdbId = imdbId,
            kitsuId = kitsuId,
            stremioUrl = imdbId?.let { "$type/$it" },
            title = item.string("name")?.trim()?.takeIf(String::isNotEmpty) ?: id,
            year = year(item["year"]),
            poster = item.string("poster")?.takeIf(String::isNotEmpty),
            addedAt = item.time("_ctime") ?: mtime,
            mtime = mtime,
            lastWatched = state.time("lastWatched"),
            watched = if (movie) timesWatched > 0 || flaggedWatched == 1L else null,
            watchedField = if (movie) null else watchedText,
            resume = if (timeOffset > 0 && videoId != null) {
                Resume(videoId, timeOffset, state.long("duration").takeIf { it > 0 })
            } else {
                null
            },
        )
        if (!removed) return Item.Library(entry)
        val progress = timesWatched > 0 || flaggedWatched == 1L || timeOffset > 0 || watchedText != null
        return if (progress) Item.History(entry) else Item.Skipped(SkipReason.NO_PROGRESS)
    }

    data class Video(val id: String, val season: Int?, val episode: Int?, val released: String?)

    /** Stremio's order: season, episode, released; no season-and-episode first, then no release date first. */
    fun sortVideos(videos: List<Video>): List<Video> = videos.sortedWith(
        compareBy<Video>(
            { it.season?.takeIf { _ -> it.episode != null } },
            { it.episode?.takeIf { _ -> it.season != null } },
            { it.released },
        ),
    )

    /**
     * The watched ids of [videos] from a `watched` field `anchorId:anchorLength:base64(zlib(bits))`, in sorted order;
     * empty when the anchor isn't in the list, null when the field is malformed.
     */
    fun decodeWatched(field: String, videos: List<Video>): List<String>? {
        val parts = field.split(':')
        if (parts.size < 3) return null
        val lengthText = parts[parts.size - 2]
        if (lengthText.isEmpty() || !lengthText.all(Char::isDigit)) return null
        val anchorLength = lengthText.toIntOrNull() ?: return null
        val anchor = parts.dropLast(2).joinToString(":")
        val bytes = inflate(parts.last()) ?: return null
        val ids = sortVideos(videos).map { it.id }
        val anchorIndex = ids.indexOf(anchor)
        if (anchorLength == 0 || anchorIndex < 0) return emptyList()
        val offset = anchorLength - anchorIndex - 1
        return ids.filterIndexed { i, _ ->
            val bit = i + offset
            bit >= 0 && bit < bytes.size * 8 && (bytes[bit / 8].toInt() shr (bit % 8)) and 1 == 1
        }
    }

    /** How many episodes a `watched` field marks (its set bits), without a video list; null when malformed. */
    fun watchedCount(field: String): Int? {
        val parts = field.split(':')
        if (parts.size < 3) return null
        return inflate(parts.last())?.sumOf { Integer.bitCount(it.toInt() and 0xff) }
    }

    private fun inflate(encoded: String): ByteArray? {
        val compressed = try {
            Base64.getDecoder().decode(encoded.padEnd((encoded.length + 3) / 4 * 4, '='))
        } catch (_: IllegalArgumentException) {
            return null
        }
        val inflater = Inflater()
        return try {
            inflater.setInput(compressed)
            val out = ByteArrayOutputStream()
            val buffer = ByteArray(256)
            while (!inflater.finished()) {
                val n = inflater.inflate(buffer)
                if (n == 0 && !inflater.finished() && (inflater.needsInput() || inflater.needsDictionary())) return null
                out.write(buffer, 0, n)
            }
            out.toByteArray()
        } catch (_: DataFormatException) {
            null
        } finally {
            inflater.end()
        }
    }

    data class LocalResume(val videoId: String, val positionMs: Long, val durationMs: Long?, val lastWatched: Long?)

    /** A title as Yorin has it; [inLibrary] is `Media.favorite`. */
    data class Local(
        val inLibrary: Boolean,
        val categories: List<String>,
        val watched: Boolean,
        val watchedVideoIds: Set<String>,
        val resume: LocalResume?,
    )

    /** A mapped [Entry] with its episodes decoded. */
    data class Imported(
        val inLibrary: Boolean,
        val watched: Boolean?,
        val watchedVideoIds: Set<String>,
        val resume: Resume?,
        val lastWatched: Long?,
        val mtime: Long,
    )

    data class Options(val library: Boolean = true, val progress: Boolean = true)

    enum class Action(val code: String) {
        ADDED("added"),
        UPDATED("updated"),
        ALREADY_THERE("alreadyThere"),
        NOT_CHANGED("notChanged"),
        NOTHING_TO_IMPORT("nothingToImport"),
    }

    data class Merge(val action: Action, val result: Local?)

    /** Behaviour 5: nothing is lost; only items changed since [lastImportMtime] are looked at. */
    fun merge(local: Local?, imported: Imported, lastImportMtime: Long?, options: Options): Merge {
        if (lastImportMtime != null && imported.mtime <= lastImportMtime) return Merge(Action.NOT_CHANGED, local)
        val inLibrary = options.library && imported.inLibrary
        val watched = options.progress && imported.watched == true
        val ids = if (options.progress) imported.watchedVideoIds else emptySet()
        val resume = imported.resume?.takeIf { options.progress }
            ?.let { LocalResume(it.videoId, it.positionMs, it.durationMs, imported.lastWatched) }
        if (local == null) {
            if (!inLibrary && !watched && ids.isEmpty() && resume == null) return Merge(Action.NOTHING_TO_IMPORT, null)
            return Merge(Action.ADDED, Local(inLibrary, emptyList(), watched, ids, resume))
        }
        val newer = resume != null && (
            local.resume == null ||
                (resume.lastWatched != null && resume.lastWatched > (local.resume.lastWatched ?: Long.MIN_VALUE))
            )
        val result = local.copy(
            inLibrary = local.inLibrary || inLibrary,
            watched = local.watched || watched,
            watchedVideoIds = local.watchedVideoIds + ids,
            resume = if (newer) resume else local.resume,
        )
        return Merge(if (result == local) Action.ALREADY_THERE else Action.UPDATED, result)
    }

    /** What a read of the library holds, for the preview. */
    class Summary(items: List<Item>) {
        var library = 0
            private set
        var history = 0
            private set
        var inProgress = 0
            private set
        val skipped = mutableMapOf<SkipReason, Int>()
        val kinds = mutableMapOf<Kind, Int>()

        init {
            items.forEach { item ->
                when (item) {
                    is Item.Library -> library++
                    is Item.History -> history++
                    is Item.Skipped -> skipped.merge(item.reason, 1, Int::plus)
                }
                item.entryOrNull?.let { entry ->
                    kinds.merge(entry.kind, 1, Int::plus)
                    if (entry.resume != null) inProgress++
                }
            }
        }

        /** Titles Yorin can't place: an id it doesn't know, a type it has no place for, or a broken item. */
        val cantPlace: Int
            get() = listOf(SkipReason.UNKNOWN_ID, SkipReason.UNSUPPORTED_TYPE, SkipReason.MALFORMED)
                .sumOf { skipped[it] ?: 0 }
    }

    /** The `lastImportMtime` saved after an import that read items changed at [mtimes]. */
    fun watermark(previous: Long?, mtimes: List<Long>): Long? = (listOfNotNull(previous) + mtimes).maxOrNull()

    data class InstalledAddon(val url: String, val manifestId: String)

    data class AddonToAdd(val url: String, val manifestId: String, val name: String, val secret: Boolean)

    enum class AddonSkip(val code: String) {
        MALFORMED("malformed"),
        PROTECTED("protected"),
        CINEMETA("cinemeta"),
        INSTALLED("installed"),
        DUPLICATE("duplicate"),
    }

    data class SkippedAddon(val url: String?, val manifestId: String?, val reason: AddonSkip)

    data class AddonPlan(val add: List<AddonToAdd>, val skip: List<SkippedAddon>)

    /** Which add-ons of an `addonCollectionGet` result to add. */
    fun addons(collection: JsonObject, installed: List<InstalledAddon>): AddonPlan {
        val add = mutableListOf<AddonToAdd>()
        val skip = mutableListOf<SkippedAddon>()
        (collection["addons"] as? JsonArray).orEmpty().forEach { element ->
            val addon = element as? JsonObject
            val manifest = addon?.get("manifest") as? JsonObject
            val url = addon?.string("transportUrl")?.takeIf(String::isNotEmpty)
            val id = manifest?.string("id")?.takeIf(String::isNotEmpty)
            val flags = addon?.get("flags") as? JsonObject
            if (addon == null || manifest == null || url == null || id == null || !isHttp(url)) {
                skip += SkippedAddon(url, id, AddonSkip.MALFORMED)
                return@forEach
            }
            val reason = when {
                flags?.bool("protected") == true -> AddonSkip.PROTECTED
                id == CINEMETA_ID -> AddonSkip.CINEMETA
                installed.any { it.manifestId == id || it.url == url } -> AddonSkip.INSTALLED
                add.any { it.manifestId == id || it.url == url } -> AddonSkip.DUPLICATE
                else -> null
            }
            if (reason != null) {
                skip += SkippedAddon(url, id, reason)
                return@forEach
            }
            val configurable = (manifest["behaviorHints"] as? JsonObject)?.bool("configurable") == true
            add += AddonToAdd(
                url = url,
                manifestId = id,
                name = manifest.string("name")?.takeIf(String::isNotEmpty) ?: addon.string("transportName") ?: id,
                secret = StremioSecrets.isConfigured(url, configurable),
            )
        }
        return AddonPlan(add, skip)
    }

    private fun isHttp(url: String): Boolean =
        url.lowercase().let { it.startsWith("http://") || it.startsWith("https://") }

    const val CINEMETA_ID = "com.linvo.cinemeta"

    private val IMDB = Regex("tt\\d+")
    private val KITSU = Regex("kitsu:(\\d+)")
    private val YEAR = Regex("^\\s*(\\d{4})")

    private fun year(element: JsonElement?): Int? {
        val primitive = element as? JsonPrimitive ?: return null
        if (primitive is JsonNull) return null
        if (!primitive.isString) return primitive.doubleOrNull?.toInt()
        return YEAR.find(primitive.content)?.groupValues?.get(1)?.toInt()
    }

    private fun JsonObject.string(key: String): String? =
        (get(key) as? JsonPrimitive)?.takeIf { it !is JsonNull && it.isString }?.content

    private fun JsonObject.bool(key: String): Boolean = (get(key) as? JsonPrimitive)?.booleanOrNull == true

    private fun JsonObject.long(key: String): Long {
        val primitive = get(key) as? JsonPrimitive ?: return 0
        return primitive.longOrNull ?: primitive.doubleOrNull?.toLong() ?: 0
    }

    private fun JsonObject.time(key: String): Long? = string(key)?.let {
        try {
            Instant.parse(it).toEpochMilli()
        } catch (_: DateTimeParseException) {
            null
        }
    }
}
