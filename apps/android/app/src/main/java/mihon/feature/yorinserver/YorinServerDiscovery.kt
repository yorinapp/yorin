package mihon.feature.yorinserver

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import java.net.Inet4Address
import java.util.ArrayDeque

/** A Yorin server announced on the network (`_yorin._tcp`). */
data class FoundServer(val baseUrl: String, val name: String, val engineLabels: List<String>)

/**
 * Finds servers with Bonjour (NSD). Each hit is resolved to an address, one at a time (Android takes one resolve at a
 * time), then [onFound] reads its `yorin.json` for the name and engines.
 */
class YorinServerDiscovery(
    context: Context,
    private val onFound: (host: String, port: Int, serviceName: String) -> Unit,
) {
    private val manager = context.applicationContext.getSystemService(Context.NSD_SERVICE) as? NsdManager
    private val queue = ArrayDeque<NsdServiceInfo>()
    private var resolving = false
    private var listener: NsdManager.DiscoveryListener? = null

    @Synchronized
    fun start() {
        val nsd = manager ?: return
        if (listener != null) return
        val discovery = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(serviceType: String) = Unit
            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) = Unit
            override fun onDiscoveryStopped(serviceType: String) = Unit
            override fun onServiceLost(service: NsdServiceInfo) = Unit
            override fun onServiceFound(service: NsdServiceInfo) = enqueue(service)
        }
        listener = discovery
        runCatching { nsd.discoverServices(SERVICE_TYPE, NsdManager.PROTOCOL_DNS_SD, discovery) }
    }

    @Synchronized
    fun stop() {
        val nsd = manager ?: return
        listener?.let { runCatching { nsd.stopServiceDiscovery(it) } }
        listener = null
        queue.clear()
    }

    @Synchronized
    private fun enqueue(service: NsdServiceInfo) {
        queue.add(service)
        next()
    }

    @Synchronized
    private fun next() {
        if (resolving) return
        val service = queue.poll() ?: return
        val nsd = manager ?: return
        resolving = true
        @Suppress("DEPRECATION")
        nsd.resolveService(
            service,
            object : NsdManager.ResolveListener {
                override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) = done()

                override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
                    @Suppress("DEPRECATION")
                    val host = serviceInfo.host
                    // An IPv4 address is what a phone on the same Wi-Fi can reach and the user can read
                    if (host is Inet4Address) {
                        onFound(
                            host.hostAddress.orEmpty(),
                            serviceInfo.port,
                            serviceInfo.serviceName,
                        )
                    }
                    done()
                }

                private fun done() {
                    synchronized(this@YorinServerDiscovery) { resolving = false }
                    next()
                }
            },
        )
    }

    private companion object {
        const val SERVICE_TYPE = "_yorin._tcp."
    }
}
