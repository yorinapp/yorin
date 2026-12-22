package eu.kanade.tachiyomi.ui.player

import android.app.PendingIntent
import android.content.Intent
import androidx.annotation.OptIn
import androidx.media3.common.ForwardingSimpleBasePlayer
import androidx.media3.common.Player
import androidx.media3.common.util.UnstableApi
import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService
import com.google.common.util.concurrent.Futures
import com.google.common.util.concurrent.ListenableFuture
import java.lang.ref.WeakReference

/**
 * Lock screen / notification controls for the player, and what keeps playback alive in the background. It wraps the
 * player [PlayerActivity] owns (handed over with [attach]); the activity connects a controller while it is open,
 * and Media3 posts the media notification and moves the service in and out of the foreground itself.
 *
 * Nothing here blocks: callbacks only build or swap the session. A service the system restarts after process death
 * has no player to wrap and stops at once.
 */
@OptIn(UnstableApi::class)
class PlaybackService : MediaSessionService() {

    private var session: MediaSession? = null

    override fun onCreate() {
        super.onCreate()
        val player = current
        if (player == null) {
            stopSelf()
            return
        }
        session = buildSession(player)
        running = WeakReference(this)
    }

    private fun buildSession(player: Player): MediaSession {
        return MediaSession.Builder(this, player).setSessionActivity(openIntent()).build()
    }

    private fun openIntent(): PendingIntent {
        val intent = Intent(this, PlayerActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .apply { currentSessionKey?.let { putExtra(PlaybackSessionHolder.EXTRA_KEY, it) } }
        return PendingIntent.getActivity(
            this,
            0,
            intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
    }

    /** A new player for the same service (another title opened in the running player). */
    private fun swap(player: Player?) {
        val session = session ?: return
        if (player == null) {
            release()
            stopSelf()
        } else {
            if (session.player !== player) session.player = player
            session.setSessionActivity(openIntent())
        }
    }

    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? = session

    override fun onTaskRemoved(rootIntent: Intent?) {
        pauseAllPlayersAndStopSelf()
    }

    override fun onDestroy() {
        release()
        super.onDestroy()
    }

    private fun release() {
        session?.let {
            removeSession(it)
            it.release()
        }
        session = null
        if (running?.get() === this) running = null
    }

    companion object {
        @Volatile
        private var current: Player? = null

        @Volatile
        private var currentSessionKey: String? = null

        private var running: WeakReference<PlaybackService>? = null

        /** Main thread: hands [player] to the service (or the one that starts when a controller connects). */
        fun attach(player: Player, sessionKey: String?) {
            current = player
            currentSessionKey = sessionKey
            running?.get()?.swap(player)
        }

        /**
         * Main thread, before the player is released: drops the session and stops the service, so no notification
         * or controller is left on a dead player.
         */
        fun detach(player: Player) {
            if (current !== player) return
            current = null
            currentSessionKey = null
            running?.get()?.swap(null)
        }
    }
}

@OptIn(UnstableApi::class)
internal class EpisodeSessionPlayer(
    player: Player,
    private val requestPlayback: (Boolean) -> Unit,
) : ForwardingSimpleBasePlayer(player) {
    private var onNext: (() -> Unit)? = null
    private var onPrevious: (() -> Unit)? = null

    fun setNavigation(next: (() -> Unit)?, previous: (() -> Unit)?) {
        onNext = next
        onPrevious = previous
        invalidateState()
    }

    override fun getState(): State {
        val state = super.getState()
        val commands = state.availableCommands.buildUpon()
            // Media3's Play prepares an idle player first, which would reopen the old episode during resolution.
            .removeAll(
                Player.COMMAND_PREPARE,
                Player.COMMAND_SEEK_TO_NEXT,
                Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
            )
            .addIf(Player.COMMAND_SEEK_TO_NEXT, onNext != null)
            .addIf(Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM, onNext != null)
            .addIf(Player.COMMAND_SEEK_TO_PREVIOUS, onPrevious != null)
            .addIf(Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM, onPrevious != null)
            .build()
        return state.buildUpon().setAvailableCommands(commands).build()
    }

    override fun handleSetPlayWhenReady(playWhenReady: Boolean): ListenableFuture<*> {
        requestPlayback(playWhenReady)
        return Futures.immediateVoidFuture()
    }

    override fun handleStop(): ListenableFuture<*> {
        requestPlayback(false)
        return super.handleStop()
    }

    override fun handleSeek(mediaItemIndex: Int, positionMs: Long, seekCommand: Int): ListenableFuture<*> {
        when (seekCommand) {
            Player.COMMAND_SEEK_TO_NEXT, Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM -> onNext?.invoke()
            Player.COMMAND_SEEK_TO_PREVIOUS, Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM -> onPrevious?.invoke()
            else -> return super.handleSeek(mediaItemIndex, positionMs, seekCommand)
        }
        return Futures.immediateVoidFuture()
    }
}
