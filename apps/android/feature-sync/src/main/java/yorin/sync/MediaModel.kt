package yorin.sync

import kotlinx.serialization.json.JsonElement
import java.util.TreeMap

/*
 * What one device tells the others about watching (anime, TV, movies), as iOS MediaSyncModels.swift and
 * docs/media-sync.md define it. Port of apps/desktop/crates/yorin-sync/src/media_model.rs.
 */

/** Cross-device identity of a media entry: its source and URL (`MediaSyncKey`). */
data class MediaSyncKey(val source: Long, val url: String) : Comparable<MediaSyncKey> {
    /** As `media_sync_changes.key` stores it: `source_id \n url`. */
    fun stored(): String = "$source\n$url"

    override fun compareTo(other: MediaSyncKey): Int =
        source.compareTo(other.source).takeIf { it != 0 } ?: utf8Order.compare(url, other.url)
}

/** What a device needs to create an episode it doesn't have yet (every key required). */
data class MediaSyncEpisodeInfo(
    val name: String,
    val number: Double,
    val season: Double,
    val sourceOrder: Long,
    val dateUpload: Millis,
) {
    internal fun toJ(): J = obj {
        put("n", J.Str(name))
        put("e", J.Double(number))
        put("s", J.Double(season))
        put("o", J.Int(sourceOrder))
        put("d", J.Int(dateUpload))
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncEpisodeInfo {
            val o = asObj(value, "episode info")
            return MediaSyncEpisodeInfo(
                string(req(o, "n"), "n"),
                double(req(o, "e"), "e"),
                double(req(o, "s"), "s"),
                int(req(o, "o"), "o"),
                int(req(o, "d"), "d"),
            )
        }
    }
}

/** An episode's watch state and history (`MediaSyncEpisode`). */
data class MediaSyncEpisode(
    val url: String,
    val info: MediaSyncEpisodeInfo? = null,
    /** Last writer wins; on a tie seen beats unseen. */
    val seen: Stamped<Boolean> = Stamped.unset(false),
    val bookmark: Stamped<Boolean> = Stamped.unset(false),
    /** Milliseconds into the episode. */
    val position: Stamped<Long> = Stamped.unset(0L),
    /** Where `position` was set; it travels with it. */
    val positionDevice: SyncPositionDevice? = null,
    /** Episode length in milliseconds, the largest any device measured (0 unknown). */
    val durationMs: Millis = 0,
    val lastSeen: Millis = 0,
    val watchMs: Millis = 0,
    val historyCleared: Millis = 0,
) {
    val hasHistory: Boolean get() = lastSeen > 0 && lastSeen > historyCleared

    internal fun toJ(): J = obj {
        put("u", J.Str(url))
        putOpt("i", info?.toJ())
        seen.encodeUnless(this, "w", false)
        bookmark.encodeUnless(this, "b", false)
        position.encodeUnless(this, "p", 0L)
        putOpt("pd", positionDevice?.toJ())
        putUnlessZero(this, "du", durationMs)
        putUnlessZero(this, "h", lastSeen)
        putUnlessZero(this, "ht", watchMs)
        putUnlessZero(this, "hc", historyCleared)
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncEpisode {
            val o = asObj(value, "episode")
            return MediaSyncEpisode(
                url = string(req(o, "u"), "u"),
                info = opt(o, "i")?.let(MediaSyncEpisodeInfo::fromJ),
                seen = Stamped.decodeOr(o, "w", false, boolDecoder),
                bookmark = Stamped.decodeOr(o, "b", false, boolDecoder),
                position = Stamped.decodeOr(o, "p", 0L, intDecoder),
                positionDevice = SyncPositionDevice.lenient(o["pd"]),
                durationMs = optInt(o, "du") ?: 0,
                lastSeen = optInt(o, "h") ?: 0,
                watchMs = optInt(o, "ht") ?: 0,
                historyCleared = optInt(o, "hc") ?: 0,
            )
        }
    }
}

/** Which entry on a tracker; tokens never leave the device (`MediaSyncTrackLink`). */
data class MediaSyncTrackLink(
    val remoteId: Long,
    val libraryId: Long?,
    val title: String,
    val url: String,
    val totalEpisodes: Long,
    val isPrivate: Boolean,
) {
    internal fun toJ(): J = obj {
        put("r", J.Int(remoteId))
        putOpt("l", jIntOpt(libraryId))
        put("t", J.Str(title))
        put("u", J.Str(url))
        put("n", J.Int(totalEpisodes))
        put("p", J.Bool(isPrivate))
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncTrackLink {
            val o = asObj(value, "media track link")
            return MediaSyncTrackLink(
                int(req(o, "r"), "r"),
                optInt(o, "l"),
                string(req(o, "t"), "t"),
                string(req(o, "u"), "u"),
                int(req(o, "n"), "n"),
                boolean(req(o, "p"), "p"),
            )
        }
    }
}

/** A media tracker entry (`media_track`), by tracker id (every key required). */
data class MediaSyncTrack(
    val trackerId: Long,
    val link: Stamped<MediaSyncTrackLink>,
    val status: Stamped<Long>,
    val score: Stamped<Double>,
    val progress: Stamped<Double>,
    /** Start and finish dates in milliseconds, as `[start, finish]`. */
    val dates: Stamped<List<Long>>,
    val deleted: Stamped<Boolean>,
) {
    internal fun toJ(): J = obj {
        put("id", J.Int(trackerId))
        put("l", link.toJ())
        put("s", status.toJ())
        put("sc", score.toJ())
        put("p", progress.toJ())
        put("d", dates.toJ())
        put("x", deleted.toJ())
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncTrack {
            val o = asObj(value, "media track")
            return MediaSyncTrack(
                trackerId = int(req(o, "id"), "id"),
                link = decodeStamped(o, "l", MediaSyncTrackLink::fromJ),
                status = decodeStamped(o, "s", intDecoder),
                score = decodeStamped(o, "sc", doubleDecoder),
                progress = decodeStamped(o, "p", doubleDecoder),
                dates = decodeStamped(o, "d", intsDecoder),
                deleted = decodeStamped(o, "x", boolDecoder),
            )
        }
    }
}

/** One media entry (`MediaSyncEntry`). */
data class MediaSyncEntry(
    val key: MediaSyncKey,
    /** 0 anime, 1 TV, 2 movie, 3 other. */
    val kind: Long = 0,
    val title: String = "",
    val thumbnailUrl: String? = null,
    val backgroundUrl: String? = null,
    val year: Long? = null,
    /** `media_external_id` (mal, anilist, imdb, tmdb, ...), merged as a union. */
    val externalIds: Map<String, String> = emptyMap(),
    val library: Stamped<SyncLibraryState> = SyncLibraryState.none(),
    val episodeFlags: Stamped<Long> = Stamped.unset(0L),
    val viewerFlags: Stamped<Long> = Stamped.unset(0L),
    /** Media category ids (`media_category.sync_uuid`), sorted. */
    val categories: Stamped<List<String>> = Stamped.unset(emptyList()),
    val tracks: List<MediaSyncTrack> = emptyList(),
    val episodes: List<MediaSyncEpisode> = emptyList(),
) {
    internal fun toJ(): J = obj {
        put("s", J.Int(key.source))
        put("u", J.Str(key.url))
        if (kind != 0L) put("k", J.Int(kind))
        put("t", J.Str(title))
        putOpt("th", jStrOpt(thumbnailUrl))
        putOpt("bg", jStrOpt(backgroundUrl))
        putOpt("y", jIntOpt(year))
        if (externalIds.isNotEmpty()) put("ids", J.Obj(externalIds.map { (k, v) -> k to J.Str(v) }))
        put("l", library.toJ())
        episodeFlags.encodeUnless(this, "ef", 0L)
        viewerFlags.encodeUnless(this, "v", 0L)
        categories.encodeUnless(this, "c", emptyList())
        if (tracks.isNotEmpty()) put("tr", J.Arr(tracks.map(MediaSyncTrack::toJ)))
        if (episodes.isNotEmpty()) put("ep", J.Arr(episodes.map(MediaSyncEpisode::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncEntry {
            val o = asObj(value, "media")
            val ids = TreeMap<String, String>(utf8Order)
            opt(o, "ids")?.let { for ((k, v) in asObj(it, "ids")) ids[k] = string(v, "ids") }
            return MediaSyncEntry(
                key = MediaSyncKey(int(req(o, "s"), "s"), string(req(o, "u"), "u")),
                kind = optInt(o, "k") ?: 0,
                title = optString(o, "t") ?: "",
                thumbnailUrl = optString(o, "th"),
                backgroundUrl = optString(o, "bg"),
                year = optInt(o, "y"),
                externalIds = ids,
                library = Stamped.decodeOr(o, "l", SyncLibraryState.none().value, SyncLibraryState::fromJ),
                episodeFlags = Stamped.decodeOr(o, "ef", 0L, intDecoder),
                viewerFlags = Stamped.decodeOr(o, "v", 0L, intDecoder),
                categories = Stamped.decodeOr(o, "c", emptyList(), stringsDecoder),
                tracks = decodeList(o, "tr", MediaSyncTrack::fromJ),
                episodes = decodeList(o, "ep", MediaSyncEpisode::fromJ),
            )
        }
    }
}

/** One device's media categories and entries (`MediaSyncSnapshot`). */
data class MediaSyncSnapshot(
    /** Media categories; `sort` is unused (always ""). */
    val categories: List<SyncCategory> = emptyList(),
    val media: List<MediaSyncEntry> = emptyList(),
) {
    fun isEmpty(): Boolean = categories.isEmpty() && media.isEmpty()

    internal fun toJ(): J = obj {
        put("c", J.Arr(categories.map(SyncCategory::toJ)))
        put("m", J.Arr(media.map(MediaSyncEntry::toJ)))
    }

    companion object {
        internal fun fromJ(value: JsonElement): MediaSyncSnapshot {
            val o = asObj(value, "media snapshot")
            return MediaSyncSnapshot(
                asArr(req(o, "c"), "c").map(SyncCategory::fromJ),
                asArr(req(o, "m"), "m").map(MediaSyncEntry::fromJ),
            )
        }
    }
}
