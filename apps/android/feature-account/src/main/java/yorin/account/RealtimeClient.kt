package yorin.account

import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.channels.BufferOverflow
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.Response
import okhttp3.WebSocket
import okhttp3.WebSocketListener
import java.util.concurrent.atomic.AtomicBoolean
import kotlin.random.Random

/**
 * A Supabase Realtime socket on the account's private now-playing topic: joins, heartbeats every 25 s, hands the
 * channel a fresh access token when [token] returns a new one, and reconnects with backoff until [stop]. Tokens are
 * never logged. Nothing here runs unless [start] was called, so apps start it in the foreground only.
 */
class RealtimeClient(
    private val client: OkHttpClient,
    private val scope: CoroutineScope,
    private val userId: String,
    private val token: suspend () -> String,
    private val base: String = AccountConfig.URL,
    private val key: String = AccountConfig.KEY,
) {
    private val _events = MutableSharedFlow<RealtimeEvent>(
        extraBufferCapacity = 64,
        onBufferOverflow = BufferOverflow.DROP_OLDEST,
    )
    val events: SharedFlow<RealtimeEvent> = _events.asSharedFlow()

    private var job: Job? = null

    fun start() {
        if (job?.isActive == true) return
        job = scope.launch {
            var attempt = 0
            while (isActive) {
                val joined = runCatching { connectOnce() }.getOrDefault(false)
                _events.tryEmit(RealtimeEvent.Disconnected)
                attempt = if (joined) 0 else attempt + 1
                delay((RealtimeProtocol.backoffSeconds(attempt - 1, Random.nextDouble()) * 1000).toLong())
            }
        }
    }

    fun stop() {
        job?.cancel()
        job = null
    }

    /** Runs one socket to its end; true when the channel was joined. */
    private suspend fun connectOnce(): Boolean {
        val topic = RealtimeProtocol.nowPlayingTopic(userId)
        var sent = token()
        val closed = CompletableDeferred<Unit>()
        val joined = AtomicBoolean(false)
        var ref = 1
        val request = Request.Builder().url(RealtimeProtocol.socketUrl(base, key)).build()
        val socket = client.newWebSocket(
            request,
            object : WebSocketListener() {
                override fun onOpen(webSocket: WebSocket, response: Response) {
                    webSocket.send(RealtimeProtocol.join(topic, sent, ref++))
                }

                override fun onMessage(webSocket: WebSocket, text: String) {
                    val event = RealtimeProtocol.decode(text, topic)
                    if (event is RealtimeEvent.Joined) joined.set(event.ok)
                    if (event !is RealtimeEvent.Other) _events.tryEmit(event)
                    if (event == RealtimeEvent.ChannelClosed) webSocket.close(1000, null)
                }

                override fun onClosed(webSocket: WebSocket, code: Int, reason: String) {
                    closed.complete(Unit)
                }

                override fun onFailure(webSocket: WebSocket, t: Throwable, response: Response?) {
                    closed.complete(Unit)
                }
            },
        )
        val beat = scope.launch {
            while (isActive) {
                delay(RealtimeProtocol.HEARTBEAT_MS)
                socket.send(RealtimeProtocol.heartbeat(ref++))
                val fresh = runCatching { token() }.getOrNull()
                if (fresh != null && fresh != sent) {
                    sent = fresh
                    socket.send(RealtimeProtocol.accessToken(topic, fresh, ref++, joinRef = 1))
                }
            }
        }
        try {
            closed.await()
        } finally {
            beat.cancel()
            socket.cancel()
        }
        return joined.get()
    }
}
