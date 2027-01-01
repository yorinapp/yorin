package mihon.feature.updateerrors

import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import eu.kanade.tachiyomi.data.notification.NotificationReceiver
import eu.kanade.tachiyomi.data.notification.Notifications
import eu.kanade.tachiyomi.runtime.R
import eu.kanade.tachiyomi.util.system.notify
import mihon.app.di.appGraph
import tachiyomi.core.common.Constants
import tachiyomi.core.common.i18n.pluralStringResource
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR

/** The notification after an update with failures: View opens the "Update errors" screen, Retry all updates them again. */
object UpdateErrorNotifier {

    fun show(context: Context, failed: Int) {
        if (failed == 0) return
        val open = openScreen(context)
        context.notify(Notifications.ID_LIBRARY_ERROR, Notifications.CHANNEL_LIBRARY_ERROR) {
            setContentTitle(context.pluralStringResource(MR.plurals.notification_update_error, failed, failed))
            setContentText(context.pluralStringResource(MR.plurals.update_errors_count, failed, failed))
            setSmallIcon(R.drawable.ic_shiori)
            setContentIntent(open)
            setAutoCancel(true)
            addAction(0, context.stringResource(MR.strings.update_errors_view), open)
            addAction(
                0,
                context.stringResource(MR.strings.update_errors_retry_all),
                NotificationReceiver.retryUpdateErrorsPendingBroadcast(context),
            )
        }
    }

    private fun openScreen(context: Context): PendingIntent {
        val intent = context.appGraph.routerIntentFactory.routerIntent(context).apply {
            flags = Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
            action = Constants.SHORTCUT_UPDATE_ERRORS
        }
        return PendingIntent.getActivity(
            context,
            0,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }
}
