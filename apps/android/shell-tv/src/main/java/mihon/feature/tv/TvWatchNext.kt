package mihon.feature.tv

import android.content.BroadcastReceiver
import android.content.ContentUris
import android.content.ContentValues
import android.content.Context
import android.content.Intent
import android.media.tv.TvContract
import android.media.tv.TvContract.WatchNextPrograms
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesBinding
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import logcat.LogPriority
import mihon.app.di.appGraph
import mihon.feature.account.continueon.WatchNextPublisher
import tachiyomi.core.common.util.system.logcat
import yorin.account.NowPlayingRecord
import yorin.core.capabilities.DeviceCapabilities
import java.util.concurrent.Executors
import eu.kanade.tachiyomi.ui.main.AppIntents as MainActivity

@Inject
@SingleIn(AppScope::class)
@ContributesBinding(AppScope::class)
class TvWatchNextPublisher(
    private val context: Context,
    private val capabilities: DeviceCapabilities,
) : WatchNextPublisher {
    override val active: Boolean = capabilities.isDpad

    private val writes = Executors.newSingleThreadExecutor()
    private val dismissed by lazy { context.getSharedPreferences("watch_next_dismissed", Context.MODE_PRIVATE) }

    override fun publish(record: NowPlayingRecord) {
        if (!active) return
        writes.execute {
            try {
                val key = record.itemKey
                if (record.state == NowPlayingRecord.State.FINISHED) {
                    deletePrograms(findIds(key))
                    if (dismissed.contains(key)) {
                        check(dismissed.edit().remove(key).commit()) { "Could not clear Watch Next dismissal" }
                    }
                } else if (!dismissed.contains(key)) {
                    upsert(record)
                }
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Watch Next: publish failed" }
            }
        }
    }

    override fun onProgramDismissed(programId: Long, onComplete: () -> Unit) {
        writes.execute {
            try {
                val uri = ContentUris.withAppendedId(WatchNextPrograms.CONTENT_URI, programId)
                val cursor = context.contentResolver.query(
                    uri,
                    arrayOf(WatchNextPrograms.COLUMN_INTERNAL_PROVIDER_ID),
                    null,
                    null,
                    null,
                )
                val key = checkNotNull(cursor) { "Watch Next query failed" }.use {
                    if (!it.moveToFirst()) return@execute
                    it.getString(0)
                }
                check(!key.isNullOrBlank()) { "Watch Next program lacks item key" }
                check(dismissed.edit().putBoolean(key, true).commit()) { "Could not save Watch Next dismissal" }
                context.contentResolver.delete(uri, null, null)
                deletePrograms(findIds(key))
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Watch Next: dismiss failed" }
            } finally {
                onComplete()
            }
        }
    }

    private fun upsert(record: NowPlayingRecord) {
        val resolver = context.contentResolver
        val existing = findIds(record.itemKey)
        val values = toContentValues(context, record)
        if (existing.isNotEmpty()) {
            val updated = resolver.update(
                ContentUris.withAppendedId(WatchNextPrograms.CONTENT_URI, existing.first()),
                values,
                null,
                null,
            )
            check(updated == 1) { "Watch Next update failed for program ${existing.first()}" }
            deletePrograms(existing.drop(1))
        } else {
            checkNotNull(resolver.insert(WatchNextPrograms.CONTENT_URI, values)) { "Watch Next insert failed" }
        }
    }

    private fun deletePrograms(ids: List<Long>) {
        for (id in ids) {
            context.contentResolver.delete(
                ContentUris.withAppendedId(WatchNextPrograms.CONTENT_URI, id),
                null,
                null,
            )
        }
    }

    private fun findIds(itemKey: String): List<Long> = buildList {
        val projection = arrayOf(
            WatchNextPrograms._ID,
            WatchNextPrograms.COLUMN_INTERNAL_PROVIDER_ID,
        )
        val rows = context.contentResolver.query(
            WatchNextPrograms.CONTENT_URI,
            projection,
            null,
            null,
            null,
        )
        checkNotNull(rows) { "Watch Next query failed" }.use { cursor ->
            while (cursor.moveToNext()) {
                if (cursor.getString(1) == itemKey) add(cursor.getLong(0))
            }
        }
    }

    companion object {
        private fun launchUri(context: Context, record: NowPlayingRecord, cover: String?): String =
            context.appGraph.routerIntentFactory.routerIntent(context).apply {
                action = MainActivity.INTENT_WATCH_NEXT
                putExtra(MainActivity.INTENT_WN_KIND, record.kind.name)
                putExtra(MainActivity.INTENT_WN_ITEM_KEY, record.itemKey)
                putExtra(MainActivity.INTENT_WN_UNIT_KEY, record.unitKey)
                putExtra(MainActivity.INTENT_WN_POSITION, record.position)
                putExtra(MainActivity.INTENT_WN_LENGTH, record.length)
                putExtra(MainActivity.INTENT_WN_TITLE, record.title)
                putExtra(MainActivity.INTENT_WN_COVER, cover)
                putExtra(MainActivity.INTENT_WN_UNIT_LABEL, record.unitLabel)
                putExtra(MainActivity.INTENT_WN_SOURCE_NAME, record.source?.name)
                addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            }.toUri(Intent.URI_INTENT_SCHEME)

        private fun toContentValues(context: Context, record: NowPlayingRecord): ContentValues {
            val isMedia = record.kind == NowPlayingRecord.Kind.MEDIA
            val type = if (isMedia) {
                WatchNextPrograms.TYPE_TV_EPISODE
            } else {
                WatchNextPrograms.TYPE_TV_SERIES
            }
            val cover = record.cover?.takeIf { it.startsWith("https://") || it.startsWith("http://") }
            val duration = record.length.takeIf { isMedia && it > 0 }?.coerceAtMost(Int.MAX_VALUE.toLong())
            return ContentValues().apply {
                put(WatchNextPrograms.COLUMN_TYPE, type)
                put(
                    WatchNextPrograms.COLUMN_WATCH_NEXT_TYPE,
                    WatchNextPrograms.WATCH_NEXT_TYPE_CONTINUE,
                )
                put(WatchNextPrograms.COLUMN_LAST_ENGAGEMENT_TIME_UTC_MILLIS, System.currentTimeMillis())
                put(WatchNextPrograms.COLUMN_TITLE, record.title ?: "")
                put(WatchNextPrograms.COLUMN_SHORT_DESCRIPTION, record.unitLabel)
                // The launcher cannot open private covers and renders a blank tile without artwork.
                put(
                    WatchNextPrograms.COLUMN_POSTER_ART_URI,
                    cover ?: "android.resource://${context.packageName}/mipmap/ic_local_source",
                )
                put(
                    WatchNextPrograms.COLUMN_POSTER_ART_ASPECT_RATIO,
                    if (cover == null) WatchNextPrograms.ASPECT_RATIO_1_1 else WatchNextPrograms.ASPECT_RATIO_2_3,
                )
                put(WatchNextPrograms.COLUMN_INTERNAL_PROVIDER_ID, record.itemKey)
                put(WatchNextPrograms.COLUMN_INTENT_URI, launchUri(context, record, cover))
                put(WatchNextPrograms.COLUMN_DURATION_MILLIS, duration?.toInt())
                put(
                    WatchNextPrograms.COLUMN_LAST_PLAYBACK_POSITION_MILLIS,
                    duration?.let { record.position.coerceIn(0L, it).toInt() },
                )
            }
        }
    }
}

/** Respects manual removal from the Android TV launcher's Play Next row. */
class TvWatchNextReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (intent.action != TvContract.ACTION_WATCH_NEXT_PROGRAM_BROWSABLE_DISABLED) return
        val id = intent.getLongExtra(TvContract.EXTRA_WATCH_NEXT_PROGRAM_ID, -1L)
        if (id <= 0L) return
        val publisher = context.appGraph.watchNextPublisher
        if (!publisher.active) return
        publisher.onProgramDismissed(id, goAsync()::finish)
    }
}
