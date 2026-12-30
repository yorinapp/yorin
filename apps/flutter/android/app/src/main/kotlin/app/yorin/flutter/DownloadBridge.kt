package app.yorin.flutter

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * The native side of the `app.yorin/download_service` channel (Dart `DownloadServiceBridge`): a `dataSync` foreground
 * service that keeps the process, and so the Dart download queue, running while the app is in the background, with
 * the progress notification and its Pause / Resume / Cancel actions (as native `DownloadNotifier`). Dart owns the
 * texts and the numbers; this only shows them. The channel and notification ids are the native app's, so what the
 * user set for the channel survives the in-place update.
 */
object DownloadBridge {
    const val CHANNEL_ID = "downloader_progress_channel"
    const val NOTIFICATION_ID = -201
    const val ACTION_PAUSE = "app.yorin.flutter.download.PAUSE"
    const val ACTION_RESUME = "app.yorin.flutter.download.RESUME"
    const val ACTION_CANCEL = "app.yorin.flutter.download.CANCEL"

    private var channel: MethodChannel? = null
    private val main = Handler(Looper.getMainLooper())

    /** The last state Dart sent; the service rebuilds its notification from it. */
    @Volatile
    var state: Map<String, Any?> = emptyMap()
        private set

    fun attach(context: Context, methodChannel: MethodChannel) {
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "update" -> {
                    @Suppress("UNCHECKED_CAST")
                    state = (call.arguments as? Map<String, Any?>) ?: emptyMap()
                    result.success(startOrUpdate(context))
                }
                "stop" -> {
                    state = emptyMap()
                    context.stopService(Intent(context, DownloadService::class.java))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    /** A button of the notification, to Dart on the main thread. */
    fun action(name: String) {
        main.post { channel?.invokeMethod("action", mapOf("name" to name)) }
    }

    private fun startOrUpdate(context: Context): Boolean {
        val intent = Intent(context, DownloadService::class.java)
        return try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
            true
        } catch (error: Exception) {
            // Android 12+ refuses a foreground start from the background: the queue then runs as long as the process lives.
            false
        }
    }

    fun ensureChannel(context: Context, name: String?) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = context.getSystemService(NotificationManager::class.java)
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, name ?: "Downloader", NotificationManager.IMPORTANCE_LOW),
        )
    }
}

/** Pause, Resume and Cancel buttons of the download notification. */
class DownloadActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        DownloadBridge.action(
            when (intent.action) {
                DownloadBridge.ACTION_PAUSE -> "pause"
                DownloadBridge.ACTION_RESUME -> "resume"
                DownloadBridge.ACTION_CANCEL -> "cancel"
                else -> return
            },
        )
    }
}

class DownloadService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = build()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(DownloadBridge.NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(DownloadBridge.NOTIFICATION_ID, notification)
        }
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
            stopForeground(STOP_FOREGROUND_REMOVE)
        } else {
            @Suppress("DEPRECATION")
            stopForeground(true)
        }
        super.onDestroy()
    }

    private fun button(action: String, label: String, request: Int): Notification.Action {
        val intent = Intent(this, DownloadActionReceiver::class.java).setAction(action).setPackage(packageName)
        val pending = PendingIntent.getBroadcast(
            this,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        return Notification.Action.Builder(0, label, pending).build()
    }

    private fun build(): Notification {
        val state = DownloadBridge.state
        DownloadBridge.ensureChannel(this, state["channelName"] as? String)
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, DownloadBridge.CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val paused = state["paused"] as? Boolean ?: false
        val max = (state["max"] as? Number)?.toInt() ?: 0
        val progress = (state["progress"] as? Number)?.toInt() ?: 0
        builder
            .setSmallIcon(if (paused) android.R.drawable.ic_media_pause else android.R.drawable.stat_sys_download)
            .setContentTitle(state["title"] as? String ?: "")
            .setContentText(state["text"] as? String)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setCategory(Notification.CATEGORY_PROGRESS)
        if (max > 0 && !paused) builder.setProgress(max, progress.coerceIn(0, max), false)
        packageManager.getLaunchIntentForPackage(packageName)?.let {
            builder.setContentIntent(
                PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE),
            )
        }
        if (paused) {
            builder.addAction(button(DownloadBridge.ACTION_RESUME, state["resumeLabel"] as? String ?: "Resume", 1))
        } else {
            builder.addAction(button(DownloadBridge.ACTION_PAUSE, state["pauseLabel"] as? String ?: "Pause", 2))
        }
        builder.addAction(button(DownloadBridge.ACTION_CANCEL, state["cancelLabel"] as? String ?: "Cancel all", 3))
        return builder.build()
    }
}
