package mihon.feature.yorinserver.ui

import android.content.Context
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import mihon.feature.yorinserver.FoundServer
import mihon.feature.yorinserver.YorinServerConnections
import mihon.feature.yorinserver.YorinServerDiscovery
import mihon.feature.yorinserver.YorinServerRecord
import mihon.feature.yorinserver.YorinServerRules
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR

/** The state of the Connect screen (phone) and dialog (TV): what is found, typed or scanned, and the last error. */
@Stable
class YorinServerConnectModel(
    private val context: Context,
    private val connections: YorinServerConnections,
    private val scope: CoroutineScope,
    private val onConnected: (YorinServerRecord) -> Unit,
) {
    var address by mutableStateOf("")
    var key by mutableStateOf("")
    var busy by mutableStateOf(false)
        private set
    var error by mutableStateOf<String?>(null)
        private set
    var searching by mutableStateOf(true)
        private set
    val found = mutableStateListOf<FoundServer>()

    private val demo = YorinServerDemo.found(context)
    private val discovery = YorinServerDiscovery(context) { host, port, service ->
        scope.launch {
            val base = "http://${if (':' in host) "[$host]" else host}:$port"
            if (found.any { it.baseUrl == base }) return@launch
            val info = runCatching { connections.peek(base) }.getOrNull() ?: return@launch
            if (found.none { it.baseUrl == base }) {
                found += FoundServer(base, info.name.ifBlank { service }, info.engineLabels)
            }
        }
    }

    fun start() {
        if (demo != null) {
            found.clear()
            found += demo
            return
        }
        discovery.start()
    }

    fun stop() {
        discovery.stop()
        searching = false
    }

    /** A tap on a found server: its address is filled in and the access key is asked next. */
    fun pick(server: FoundServer) {
        address = server.baseUrl
        error = null
    }

    /** What the QR scanner read. */
    fun scanned(text: String) {
        address = text
        key = ""
        connect()
    }

    fun connect() {
        if (busy) return
        val pairing = YorinServerRules.parsePairing(address)
        if (pairing !is YorinServerRules.Pairing.Address) {
            error = context.stringResource((pairing as YorinServerRules.Pairing.Invalid).error.message())
            return
        }
        val token = pairing.token ?: YorinServerRules.token(key)
        if (token == null) {
            val state = if (key.isBlank()) YorinServerRules.State.NEEDS_TOKEN else null
            error = context.stringResource(state?.message() ?: MR.strings.yorin_server_error_bad_token)
            return
        }
        if (demo != null) {
            onConnected(YorinServerDemo.server(context, YorinServerDemo.SERVER_ID)!!.record)
            return
        }
        busy = true
        error = null
        scope.launch {
            try {
                onConnected(connections.connect(pairing, token))
            } catch (e: CancellationException) {
                throw e
            } catch (e: YorinServerConnections.ConnectException) {
                error = context.stringResource(e.state.message())
            } catch (e: Exception) {
                error = context.stringResource(YorinServerRules.State.UNREACHABLE.message())
            }
            busy = false
        }
    }
}
