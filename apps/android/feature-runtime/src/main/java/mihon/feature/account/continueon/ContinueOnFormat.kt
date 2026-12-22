package mihon.feature.account.continueon

import yorin.account.NowPlayingRecord

/** How a record's position reads on a card. */
object ContinueOnFormat {

    /** `23:41`, or `1:12:05` from an hour on. */
    fun clock(ms: Long): String {
        val total = maxOf(0, ms) / 1000
        val hours = total / 3600
        val minutes = total % 3600 / 60
        val seconds = total % 60
        return if (hours > 0) "%d:%02d:%02d".format(hours, minutes, seconds) else "%d:%02d".format(minutes, seconds)
    }

    /** How far along the record is, 0..1; 0 when its length is unknown. */
    fun fraction(record: NowPlayingRecord, position: Long): Float {
        if (record.length <= 0) return 0f
        val done = if (record.kind == NowPlayingRecord.Kind.MEDIA) position else position + 1
        return (done.toFloat() / record.length).coerceIn(0f, 1f)
    }

    /** The 1-based page a reading record is on. */
    fun page(record: NowPlayingRecord): Int = record.position.toInt() + 1
}
