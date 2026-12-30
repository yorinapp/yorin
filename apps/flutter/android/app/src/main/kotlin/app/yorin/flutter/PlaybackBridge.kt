package app.yorin.flutter

import android.annotation.TargetApi
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.media.MediaMetadata
import android.media.session.MediaSession
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

/**
 * The native side of the `yorin/player_background` channel (Dart `ChannelBackgroundPlayback`): a MediaSession for the
 * lock screen, headset buttons and Bluetooth, plus a `mediaPlayback` foreground service with a media-style
 * notification so the process keeps playing when the app goes to the background. Platform APIs only.
 */
object PlaybackBridge {
    private var channel: MethodChannel? = null
    private var session: MediaSession? = null
    private val main = Handler(Looper.getMainLooper())

    var title: String = ""
        private set
    var subtitle: String? = null
        private set
    var playing: Boolean = false
        private set

    fun attach(context: Context, methodChannel: MethodChannel) {
        channel = methodChannel
        methodChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> {
                    start(context)
                    result.success(null)
                }
                "update" -> {
                    update(
                        context,
                        title = call.argument<String>("title") ?: "",
                        subtitle = call.argument<String>("subtitle"),
                        durationMs = (call.argument<Number>("durationMs") ?: 0).toLong(),
                        positionMs = (call.argument<Number>("positionMs") ?: 0).toLong(),
                        playing = call.argument<Boolean>("playing") ?: false,
                        rate = (call.argument<Number>("rate") ?: 1.0).toFloat(),
                    )
                    result.success(null)
                }
                "stop" -> {
                    stop(context)
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        }
    }

    val token: MediaSession.Token? get() = session?.sessionToken

    /** A command from the notification, the lock screen or a headset, to Dart on the main thread. */
    fun command(name: String) {
        main.post { channel?.invokeMethod("command", mapOf("name" to name)) }
    }

    private fun start(context: Context) {
        if (session != null) return
        session = MediaSession(context, "Yorin").apply {
            setCallback(object : MediaSession.Callback() {
                override fun onPlay() = command("play")
                override fun onPause() = command("pause")
                override fun onSkipToNext() = command("next")
                override fun onSkipToPrevious() = command("previous")
                override fun onFastForward() = command("seekForward")
                override fun onRewind() = command("seekBack")
                override fun onSeekTo(pos: Long) {
                    main.post { channel?.invokeMethod("seek", mapOf("positionMs" to pos)) }
                }
            })
            isActive = true
        }
    }

    private fun update(
        context: Context,
        title: String,
        subtitle: String?,
        durationMs: Long,
        positionMs: Long,
        playing: Boolean,
        rate: Float,
    ) {
        val current = session ?: return
        this.title = title
        this.subtitle = subtitle
        this.playing = playing
        current.setMetadata(
            MediaMetadata.Builder()
                .putString(MediaMetadata.METADATA_KEY_TITLE, title)
                .putString(MediaMetadata.METADATA_KEY_ARTIST, subtitle ?: "")
                .putLong(MediaMetadata.METADATA_KEY_DURATION, durationMs)
                .build(),
        )
        current.setPlaybackState(
            PlaybackState.Builder()
                .setActions(
                    PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE or
                        PlaybackState.ACTION_SKIP_TO_NEXT or PlaybackState.ACTION_SKIP_TO_PREVIOUS or
                        PlaybackState.ACTION_FAST_FORWARD or PlaybackState.ACTION_REWIND or PlaybackState.ACTION_SEEK_TO,
                )
                .setState(
                    if (playing) PlaybackState.STATE_PLAYING else PlaybackState.STATE_PAUSED,
                    positionMs,
                    if (playing) rate else 0f,
                )
                .build(),
        )
        val intent = Intent(context, MediaPlaybackService::class.java)
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                context.startForegroundService(intent)
            } else {
                context.startService(intent)
            }
        } catch (error: Exception) {
            // Android 12+ refuses a foreground start from the background; the session alone still works.
        }
    }

    fun stop(context: Context) {
        context.stopService(Intent(context, MediaPlaybackService::class.java))
        session?.run {
            isActive = false
            release()
        }
        session = null
        playing = false
    }
}

/** Keeps playback alive in the background with a media-style notification. */
class MediaPlaybackService : Service() {
    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_PLAY_PAUSE -> PlaybackBridge.command(if (PlaybackBridge.playing) "pause" else "play")
            ACTION_NEXT -> PlaybackBridge.command("next")
            ACTION_PREVIOUS -> PlaybackBridge.command("previous")
        }
        val notification = buildNotification()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PLAYBACK)
        } else {
            startForeground(NOTIFICATION_ID, notification)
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

    private fun action(name: String, icon: Int, title: String, request: Int): Notification.Action {
        val intent = Intent(this, MediaPlaybackService::class.java).setAction(name)
        val pending = PendingIntent.getService(
            this,
            request,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        @Suppress("DEPRECATION")
        return Notification.Action.Builder(icon, title, pending).build()
    }

    private fun buildNotification(): Notification {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) createChannel()
        val open = packageManager.getLaunchIntentForPackage(packageName)?.let {
            PendingIntent.getActivity(this, 0, it, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(this)
        }
        val style = Notification.MediaStyle().setShowActionsInCompactView(0, 1, 2)
        PlaybackBridge.token?.let { style.setMediaSession(it) }
        return builder
            .setSmallIcon(applicationInfo.icon)
            .setContentTitle(PlaybackBridge.title)
            .setContentText(PlaybackBridge.subtitle ?: "")
            .setContentIntent(open)
            .setOngoing(PlaybackBridge.playing)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .addAction(action(ACTION_PREVIOUS, android.R.drawable.ic_media_previous, "Previous", 1))
            .addAction(
                if (PlaybackBridge.playing) {
                    action(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_pause, "Pause", 2)
                } else {
                    action(ACTION_PLAY_PAUSE, android.R.drawable.ic_media_play, "Play", 2)
                },
            )
            .addAction(action(ACTION_NEXT, android.R.drawable.ic_media_next, "Next", 3))
            .setStyle(style)
            .build()
    }

    @TargetApi(Build.VERSION_CODES.O)
    private fun createChannel() {
        val manager = getSystemService(NotificationManager::class.java) ?: return
        if (manager.getNotificationChannel(CHANNEL_ID) != null) return
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL_ID, "Playback", NotificationManager.IMPORTANCE_LOW).apply {
                description = "What is playing, with play, pause and skip"
                setShowBadge(false)
            },
        )
    }

    private companion object {
        const val CHANNEL_ID = "yorin_playback"
        const val NOTIFICATION_ID = 7710
        const val ACTION_PLAY_PAUSE = "app.yorin.flutter.PLAY_PAUSE"
        const val ACTION_NEXT = "app.yorin.flutter.NEXT"
        const val ACTION_PREVIOUS = "app.yorin.flutter.PREVIOUS"
    }
}
