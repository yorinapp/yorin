package mihon.feature.media.core

import kotlin.math.abs

/**
 * [rememberedLabel] is the stream label the user last picked for this title, [quality] a preferred height in pixels,
 * [supportsMkv] whether the playback engine can open MKV, [bingeGroup] the group of the stream the previous episode
 * played (Stremio's `behaviorHints.bingeGroup`).
 */
data class StreamPreferences(
    val kind: StreamKind? = null,
    val audioLang: String? = null,
    val rememberedLabel: String? = null,
    val quality: Int? = null,
    val supportsMkv: Boolean,
    val bingeGroup: String? = null,
    val sizePreference: SizePreference = SizePreference.LARGER,
    /** Rank Hi10p (H.264 10-bit) down: ExoPlayer can't decode it on most phones. */
    val avoidHi10p: Boolean = false,
)

/** Which file size comes first among streams of the same quality and cache state. */
enum class SizePreference { LARGER, SMALLER }

data class RankedStream(
    val stream: MediaStream,
    val supported: Boolean,
) {
    /** Autoplay and failover may pick it: supported and not an uncached debrid stream. */
    val autoplay: Boolean get() = supported && !stream.isUncachedDebrid
}

/**
 * Orders streams for autoplay and failover. Keys, most important first: uncached debrid last, engine support, plugin
 * streams after every other one (unless remembered or of the binge group), preferred kind (the title's Sub / Dub
 * choice beats a remembered server or release of the other kind), same binge group as the previous episode,
 * remembered label, preferred audio language, quality, cached debrid first, size ([StreamPreferences.sizePreference],
 * unknown last), container (HLS, MP4, MKV, unknown), then source order (`docs/streaming-reliability.md`, "Ranking").
 * The plugin and binge-group keys are Android-only (iOS and desktop order those outside their rankers) and change
 * nothing for streams without them, so the shared `logic-cases.json` cases hold here too.
 */
object StreamRanker {
    fun isSupported(container: StreamContainer, supportsMkv: Boolean): Boolean =
        container != StreamContainer.MKV || supportsMkv

    /** Height from a quality label ("1080p", "720", "4K", "2160p HDR"); null for "auto" and unreadable labels. */
    fun qualityHeight(quality: String?): Int? {
        val lower = quality?.lowercase() ?: return null
        if ("4k" in lower) return 2160
        var digits = ""
        for (char in lower) {
            if (char in '0'..'9') {
                digits += char
            } else if (digits.length in 3..4) {
                break
            } else {
                digits = ""
            }
        }
        return if (digits.length in 3..4) digits.toInt() else null
    }

    /** Adaptive streams ("auto", "adaptive", "multi"). */
    fun isAuto(quality: String?): Boolean {
        val lower = quality?.lowercase() ?: return false
        return "auto" in lower || "adaptive" in lower || "multi" in lower
    }

    fun rank(streams: List<MediaStream>, preferences: StreamPreferences): List<RankedStream> = streams
        .mapIndexed { index, stream -> sortKey(stream, preferences) + index.toLong() to stream }
        .sortedWith { lhs, rhs -> compareKeys(lhs.first, rhs.first) }
        .map { (_, stream) -> RankedStream(stream, isSupported(stream.container, preferences.supportsMkv)) }

    internal fun sortKey(stream: MediaStream, prefs: StreamPreferences): List<Long> {
        val supported = isSupported(stream.container, prefs.supportsMkv)
        val sameGroup = prefs.bingeGroup != null && stream.bingeGroup == prefs.bingeGroup
        val remembered = prefs.rememberedLabel != null && stream.label == prefs.rememberedLabel
        val kind = SubDubChoice.matchRank(stream, prefs.kind.takeIf { it != StreamKind.RAW })
        val raw = prefs.kind == StreamKind.RAW && stream.kind != StreamKind.RAW
        val lang = prefs.audioLang != null && MediaLanguage.matches(stream.audioLang, prefs.audioLang)
        val containerRank = when (stream.container) {
            StreamContainer.HLS -> 0
            StreamContainer.MP4 -> 1
            StreamContainer.MKV -> 2
            StreamContainer.UNKNOWN -> 3
        }
        // Plugin streams follow every add-on, source and server stream unless the user is already watching from one.
        val pluginLast = stream.plugin && !remembered && !sameGroup
        val hi10p = prefs.avoidHi10p && isHi10p(stream)
        val size = stream.sizeBytes
        val sizeKey = when {
            size == null -> listOf(1L, 0L)
            prefs.sizePreference == SizePreference.SMALLER -> listOf(0L, size)
            else -> listOf(0L, -size)
        }
        return listOf(
            (!stream.isUncachedDebrid).rank(),
            supported.rank(),
            (!hi10p).rank(),
            (!pluginLast).rank(),
            kind,
            (!raw).rank(),
            sameGroup.rank(),
            remembered.rank(),
            lang.rank(),
        ).map(Int::toLong) +
            qualityKey(stream.quality, prefs.quality).map(Int::toLong) +
            (stream.cached == true).rank().toLong() + sizeKey + containerRank.toLong()
    }

    /**
     * Without a preference: auto first, then higher first, unknown last. With one: closest first (higher wins a tie),
     * auto right after an exact match, unknown last.
     */
    internal fun qualityKey(quality: String?, preferred: Int?): List<Int> {
        val auto = isAuto(quality)
        val height = qualityHeight(quality)
        if (preferred == null) {
            return when {
                auto -> listOf(0, 0, 0)
                height != null -> listOf(0, 1, -height)
                else -> listOf(0, 2, 0)
            }
        }
        return when {
            height != null && !auto -> listOf(abs(height - preferred), 0, -height)
            auto -> listOf(0, 1, 0)
            else -> listOf(Int.MAX_VALUE, 2, 0)
        }
    }

    /** H.264 at 10 bits, from the stream's own text ([StreamFacts]). */
    fun isHi10p(stream: MediaStream): Boolean {
        val facts = StreamFacts.parse(null, stream.label, stream.detail, stream.file?.filename, null)
        return facts.tenBit && facts.codec == "h264"
    }

    private fun Boolean.rank() = if (this) 0 else 1

    private fun compareKeys(lhs: List<Long>, rhs: List<Long>): Int {
        for (i in 0 until minOf(lhs.size, rhs.size)) {
            val diff = lhs[i].compareTo(rhs[i])
            if (diff != 0) return diff
        }
        return lhs.size.compareTo(rhs.size)
    }
}
