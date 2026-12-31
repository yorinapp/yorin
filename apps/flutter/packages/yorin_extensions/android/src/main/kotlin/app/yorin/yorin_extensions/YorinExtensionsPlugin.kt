package app.yorin.yorin_extensions

import android.app.Application
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.Settings
import android.os.Handler
import android.os.Looper
import app.yorin.yorin_extensions.aidoku.AidokuChannel
import app.yorin.yorin_extensions.cloudstream.CloudStreamChannel
import app.yorin.yorin_extensions.host.ApkExtensionRegistry
import app.yorin.yorin_extensions.host.ExtensionHost
import app.yorin.yorin_extensions.host.HostJson
import app.yorin.yorin_extensions.host.HostServices
import app.yorin.yorin_extensions.host.ImageFiles
import app.yorin.yorin_extensions.host.HostHttp
import app.yorin.yorin_extensions.host.PreferencesJson
import app.yorin.yorin_extensions.hosted.CompositeRegistry
import app.yorin.yorin_extensions.hosted.HostedSources
import app.yorin.yorin_extensions.host.SourcePreferenceFiles
import io.flutter.embedding.engine.plugins.FlutterPlugin
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlinx.serialization.json.put
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.io.File
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException

/**
 * The Mihon extension host behind two channels: `yorin/extensions` (method `call`, arguments `{method, json}`,
 * answering the host's JSON string, [ExtensionHost]) and `yorin/extensions/events` (JSON strings: install progress
 * and log lines). Calls run on a small pool: extensions block on the network.
 *
 * The host is one per process, whatever the number of Flutter engines: extensions are loaded once, into one class
 * loader each, and Injekt is process-wide.
 */
class YorinExtensionsPlugin : FlutterPlugin, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private lateinit var channel: MethodChannel
    private lateinit var eventChannel: EventChannel
    private lateinit var executor: ExecutorService
    private lateinit var networkExecutor: ExecutorService
    private val main = Handler(Looper.getMainLooper())
    private var sink: EventChannel.EventSink? = null
    private lateinit var application: Application
    private var cloudStream: CloudStreamChannel? = null
    private var aidoku: AidokuChannel? = null

    override fun onAttachedToEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        application = binding.applicationContext as Application
        app.yorin.yorin_extensions.host.ExtensionCrashGuard.install()
        executor = Executors.newFixedThreadPool(4)
        // Calls that wait on the network (requests, covers, an extension's own calls, installs): a challenged site holds
        // its thread for the 20 s the WebView solver takes, which must not keep the listing calls above from running.
        networkExecutor = Executors.newCachedThreadPool { runnable -> Thread(runnable, "yorin-extensions-net").apply { isDaemon = true } }
        channel = MethodChannel(binding.binaryMessenger, "yorin/extensions").also { it.setMethodCallHandler(this) }
        eventChannel = EventChannel(binding.binaryMessenger, "yorin/extensions/events").also { it.setStreamHandler(this) }
        // The CloudStream add-on (docs/cloudstream-companion.md): its own channel, apart from the extension host.
        cloudStream = CloudStreamChannel(application, binding.binaryMessenger, networkExecutor)
        // Aidoku sources (`yorin/aix`, the contract packages/yorin_aix answers on iOS): the engine is libyorin_aidoku_jni.so.
        aidoku = AidokuChannel(application, binding.binaryMessenger, networkExecutor)
    }

    override fun onDetachedFromEngine(binding: FlutterPlugin.FlutterPluginBinding) {
        channel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        cloudStream?.detach()
        cloudStream = null
        aidoku?.detach()
        aidoku = null
        detach(emitter)
        sink = null
        executor.shutdown()
        networkExecutor.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "call") return result.notImplemented()
        val method = call.argument<String>("method") ?: return result.error("badRequest", "missing method", null)
        val json = call.argument<String>("json").orEmpty()
        // Android's "Install unknown apps" for this app: native's extension list warns when an installer that needs it is
        // chosen and it is off (`rememberRequestPackageInstallsPermissionState`, `launchRequestPackageInstallsPermission`).
        when (method) {
            "canInstallPackages" -> return result.success(
                HostJson.result(JsonPrimitive(Build.VERSION.SDK_INT < Build.VERSION_CODES.O || application.packageManager.canRequestPackageInstalls())),
            )
            "openInstallPermission" -> return try {
                application.startActivity(
                    Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:${application.packageName}"))
                        .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK),
                )
                result.success(HostJson.result(JsonPrimitive(true)))
            } catch (e: Throwable) {
                result.success(HostJson.error("failed", "${e.javaClass.simpleName}: ${e.message}"))
            }
        }
        try {
            (if (method in LISTING_CALLS) executor else networkExecutor).execute {
                // ExtensionHost.call never throws, but starting the host can: the call must still be answered.
                val answer = try {
                    host(application, emitter).call(method, json)
                } catch (e: Throwable) {
                    HostJson.error("failed", "the extension host did not start: ${e.javaClass.simpleName}: ${e.message}")
                }
                main.post { result.success(answer) }
            }
        } catch (_: RejectedExecutionException) {
            result.success(HostJson.error("failed", "the extension host is shutting down"))
        }
    }

    private val emitter: (JsonObject) -> Unit = ::emit

    private fun emit(event: JsonObject) {
        val text = event.toString()
        main.post { sink?.success(text) }
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    private companion object {
        /** Calls that only read or change what is installed; the others may wait on the network. */
        private val LISTING_CALLS = setOf(
            "configure", "installed", "sources", "trust", "uninstall", "appInfo", "sourceSettings", "restoreSourcePreferences",
            "clearCookies",
        )

        private var host: ExtensionHost? = null
        private val listeners = mutableListOf<(JsonObject) -> Unit>()

        /** The process's host, started by the first call; [emit] receives its events while its engine is attached. */
        @Synchronized
        fun host(application: Application, emit: (JsonObject) -> Unit): ExtensionHost {
            if (emit !in listeners) listeners += emit
            return host ?: run {
                val network = HostServices.install(application)
                val images = ImageFiles(File(application.cacheDir, "yorin_extensions/images"))
                images.trim(IMAGE_CACHE_BYTES)
                // Kotatsu parsers, Shosetsu and IReader extensions (step 4) join the APK extensions as one registry.
                val hosted = HostedSources(application, network) { event -> broadcast(event) }
                ExtensionHost(
                    registry = CompositeRegistry(ApkExtensionRegistry(application, network, events = { event -> broadcast(event) }), hosted),
                    images = images,
                    settings = PreferencesJson(application),
                    sourceFiles = SourcePreferenceFiles(application),
                    http = HostHttp(network),
                    hosted = hosted::call,
                    warn = { message ->
                        broadcast(buildJsonObject { put("type", "log"); put("level", "warn"); put("message", message) })
                    },
                ).also { host = it }
            }
        }

        @Synchronized
        fun detach(emit: (JsonObject) -> Unit) {
            listeners.remove(emit)
        }

        private fun broadcast(event: JsonObject) {
            val targets = synchronized(this) { listeners.toList() }
            targets.forEach { it(event) }
        }

        /** Page and cover files kept between launches; older ones are removed when the host starts. */
        const val IMAGE_CACHE_BYTES = 256L * 1024 * 1024
    }
}
