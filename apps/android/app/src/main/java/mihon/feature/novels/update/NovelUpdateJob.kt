package mihon.feature.novels.update

import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkerParameters
import androidx.work.workDataOf
import eu.kanade.tachiyomi.R
import eu.kanade.tachiyomi.data.notification.Notifications
import eu.kanade.tachiyomi.ui.main.MainActivity
import eu.kanade.tachiyomi.util.system.notificationBuilder
import eu.kanade.tachiyomi.util.system.notify
import eu.kanade.tachiyomi.util.system.workManager
import mihon.app.di.appGraph
import mihon.feature.updateerrors.UpdateErrorNotifier
import shiori.domain.novel.model.Novel
import tachiyomi.core.common.Constants
import tachiyomi.core.common.i18n.pluralStringResource
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.domain.library.service.LibraryPreferences.Companion.DEVICE_CHARGING
import tachiyomi.domain.library.service.LibraryPreferences.Companion.DEVICE_NETWORK_NOT_METERED
import tachiyomi.domain.library.service.LibraryPreferences.Companion.DEVICE_ONLY_ON_WIFI
import tachiyomi.i18n.MR
import java.util.concurrent.TimeUnit

/**
 * Checks the plugin novels of the library for new chapters, on the manga library's schedule and restrictions. New
 * chapters (never those of a novel's first sync) feed Recents › Updates and, when the new-chapter notification
 * channel is on, a notification. Books (EPUB imports) have no source and are skipped.
 */
class NovelUpdateJob(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {

    override suspend fun doWork(): Result {
        val graph = applicationContext.appGraph
        if (!graph.mediaPreferences.novelsEnabled.get()) return Result.success()
        val fresh = graph.novelSync.refreshLibraryByNovel(inputData.getLongArray(KEY_NOVEL_IDS)?.toSet())
        if (fresh.isNotEmpty() && notificationsOn()) notify(fresh)
        UpdateErrorNotifier.show(applicationContext, graph.updateErrorStore.log.value.errors.size)
        return Result.success()
    }

    /** Novels follow the manga "new chapters" switch: the same channel, so one toggle covers both. */
    private fun notificationsOn(): Boolean {
        val manager = NotificationManagerCompat.from(applicationContext)
        if (!manager.areNotificationsEnabled()) return false
        val channel = manager.getNotificationChannel(Notifications.CHANNEL_NEW_CHAPTERS) ?: return true
        return channel.importance != NotificationManager.IMPORTANCE_NONE
    }

    private fun notify(updates: List<Pair<Novel, Int>>) {
        val context = applicationContext
        val hide = context.appGraph.securityPreferences.hideNotificationContent.get()
        val total = updates.sumOf { it.second }
        context.notify(ID_NEW_CHAPTERS, Notifications.CHANNEL_NEW_CHAPTERS) {
            setContentTitle(context.stringResource(MR.strings.novel_notification_new_chapters))
            setContentText(
                if (updates.size == 1 && !hide) {
                    updates.first().first.title
                } else {
                    context.pluralStringResource(MR.plurals.novel_notification_new_chapters_summary, total, total)
                },
            )
            if (!hide && updates.size > 1) {
                setStyle(NotificationCompat.BigTextStyle().bigText(updates.joinToString("\n") { it.first.title }))
            }
            setSmallIcon(R.drawable.ic_shiori)
            setGroup(GROUP_NEW_CHAPTERS)
            setGroupSummary(true)
            setGroupAlertBehavior(NotificationCompat.GROUP_ALERT_SUMMARY)
            priority = NotificationCompat.PRIORITY_HIGH
            setContentIntent(openIntent())
            setAutoCancel(true)
        }
        if (hide) return
        updates.forEach { (novel, count) ->
            val notification = context.notificationBuilder(Notifications.CHANNEL_NEW_CHAPTERS) {
                setContentTitle(novel.title)
                setContentText(context.pluralStringResource(MR.plurals.novel_notification_chapters, count, count))
                setSmallIcon(R.drawable.ic_shiori)
                setGroup(GROUP_NEW_CHAPTERS)
                setContentIntent(openIntent())
                setAutoCancel(true)
            }.build()
            context.notify("novel-${novel.id}".hashCode(), notification)
        }
    }

    private fun openIntent(): PendingIntent {
        val intent = Intent(applicationContext, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            action = Constants.SHORTCUT_UPDATES
        }
        return PendingIntent.getActivity(
            applicationContext,
            ID_NEW_CHAPTERS,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    companion object {
        private const val TAG = "NovelUpdate"
        private const val WORK_NAME_AUTO = "NovelUpdate-auto"
        private const val WORK_NAME_RETRY = "NovelUpdate-retry"
        private const val KEY_NOVEL_IDS = "novel_ids"
        private const val ID_NEW_CHAPTERS = -303
        private const val GROUP_NEW_CHAPTERS = "eu.kanade.tachiyomi.NEW_NOVEL_CHAPTERS"

        /** Schedules (or cancels) the periodic run from the manga library's interval and restrictions. */
        fun setupTask(context: Context) {
            val graph = context.appGraph
            val preferences = graph.libraryPreferences
            val interval = preferences.autoUpdateInterval.get()
            if (interval <= 0 || !graph.mediaPreferences.novelsEnabled.get()) {
                context.workManager.cancelUniqueWork(WORK_NAME_AUTO)
                return
            }
            val restrictions = preferences.autoUpdateDeviceRestrictions.get()
            val networkType = if (DEVICE_NETWORK_NOT_METERED in restrictions) {
                NetworkType.UNMETERED
            } else {
                NetworkType.CONNECTED
            }
            val networkRequest = NetworkRequest.Builder().apply {
                removeCapability(NetworkCapabilities.NET_CAPABILITY_NOT_VPN)
                if (DEVICE_ONLY_ON_WIFI in restrictions) addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
                if (DEVICE_NETWORK_NOT_METERED in restrictions) {
                    addCapability(NetworkCapabilities.NET_CAPABILITY_NOT_METERED)
                }
            }.build()
            val constraints = Constraints.Builder()
                .setRequiredNetworkRequest(networkRequest, networkType)
                .setRequiresCharging(DEVICE_CHARGING in restrictions)
                .setRequiresBatteryNotLow(true)
                .build()
            val request = PeriodicWorkRequestBuilder<NovelUpdateJob>(
                interval.toLong(),
                TimeUnit.HOURS,
                10,
                TimeUnit.MINUTES,
            )
                .addTag(TAG)
                .addTag(WORK_NAME_AUTO)
                .setConstraints(constraints)
                .setBackoffCriteria(BackoffPolicy.LINEAR, 10, TimeUnit.MINUTES)
                .build()
            context.workManager.enqueueUniquePeriodicWork(WORK_NAME_AUTO, ExistingPeriodicWorkPolicy.UPDATE, request)
        }

        /** Updates only the novels [novelIds] again, after the ones running or waiting. */
        fun retry(context: Context, novelIds: LongArray) {
            val request = OneTimeWorkRequestBuilder<NovelUpdateJob>()
                .addTag(TAG)
                .setInputData(workDataOf(KEY_NOVEL_IDS to novelIds))
                .build()
            context.workManager.enqueueUniqueWork(WORK_NAME_RETRY, ExistingWorkPolicy.APPEND_OR_REPLACE, request)
        }
    }
}
