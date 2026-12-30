package app.yorin.yorin_extensions.cloudstream

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import app.yorin.yorin_extensions.host.InstallStatusNotes
import app.yorin.yorin_extensions.host.InstallerChoice
import app.yorin.yorin_extensions.host.LegacySystemInstaller
import app.yorin.yorin_extensions.host.PackageChangeReceiver
import app.yorin.yorin_extensions.host.PackageInstallerSystemInstaller
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.util.concurrent.ExecutorService

/**
 * The CloudStream add-on's Android side behind the channel `yorin/cloudstream` (docs/cloudstream-companion.md,
 * native `CloudStreamCompanion`): finding it, its handshake, the keep-alive bind, installing it and its settings.
 * Everything else (repositories, extensions, add-ons) is HTTP to the add-on, spoken from Dart.
 *
 * Methods: `info` -> `{installed, versionName, nightly, package}`; `handshake` -> `{state, port, token, apiVersion,
 * versionName}` (state `connected`, `missing`, `denied` or `failed`); `bind`, `unbind`; `install` -> `{ok, error}`
 * while `stage` calls reach Dart (`requiredVersionCode` makes it an update of an older add-on; `error` also says `blocked`,
 * `conflict` or `cancelled`); `openInstallSettings`, `openAddonRemoval`; `openSettings` `{internalName}`. Dart hears `package` calls `{change, pkgName}`
 * when the add-on is installed, updated or removed.
 */
class CloudStreamChannel(
    private val context: Context,
    messenger: BinaryMessenger,
    private val executor: ExecutorService,
) : MethodChannel.MethodCallHandler {

    private val channel = MethodChannel(messenger, "yorin/cloudstream").also { it.setMethodCallHandler(this) }
    private val main = Handler(Looper.getMainLooper())
    private val nightly = CloudStreamContract.isNightlyApp(context.packageName)
    private val packageName = CloudStreamContract.packageName(nightly)
    private val discovery = CompanionDiscovery(
        AndroidCompanionPackages(context.packageManager),
        HandshakeQuery(::readHandshake),
    )
    private var connection: ServiceConnection? = null
    private val receiver = PackageChangeReceiver { pkg, change ->
        if (pkg == packageName) main.post { channel.invokeMethod("package", mapOf("change" to change.name.lowercase(), "pkgName" to pkg)) }
    }

    init {
        receiver.register(context)
    }

    fun detach() {
        channel.setMethodCallHandler(null)
        runCatching { context.unregisterReceiver(receiver) }
        unbind()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> run(result) {
                val version = discovery.installedVersion(nightly)
                mapOf(
                    "installed" to (version != null),
                    "versionName" to version,
                    "versionCode" to discovery.installedVersionCode(nightly),
                    "nightly" to nightly,
                    "package" to packageName,
                )
            }
            "handshake" -> run(result) {
                when (val shake = discovery.handshake(nightly)) {
                    is HandshakeResult.Connected -> mapOf(
                        "state" to "connected",
                        "port" to shake.handshake.port,
                        "token" to shake.handshake.token,
                        "apiVersion" to shake.handshake.apiVersion,
                        "versionName" to shake.handshake.versionName,
                    )
                    HandshakeResult.Missing -> mapOf("state" to "missing")
                    HandshakeResult.Denied -> mapOf("state" to "denied")
                    is HandshakeResult.Failed -> mapOf("state" to "failed", "message" to shake.message)
                }
            }
            "bind" -> main.post { bind(); result.success(connection != null) }
            "unbind" -> main.post { unbind(); result.success(true) }
            "install" -> {
                val required = (call.argument<Number>("requiredVersionCode") ?: 0).toLong()
                run(result) { install(required) }
            }
            "openInstallSettings" -> {
                val intent = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
                    .setData(android.net.Uri.parse("package:${context.packageName}"))
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                result.success(runCatching { context.startActivity(intent) }.isSuccess)
            }
            "openAddonRemoval" -> {
                val uri = android.net.Uri.parse("package:$packageName")
                val delete = Intent(Intent.ACTION_DELETE, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                val opened = runCatching { context.startActivity(delete) }.isSuccess || runCatching {
                    context.startActivity(Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                }.isSuccess
                result.success(opened)
            }
            "openSettings" -> {
                val name = call.argument<String>("internalName").orEmpty()
                val intent = Intent(CloudStreamContract.SETTINGS_ACTION)
                    .setPackage(packageName)
                    .putExtra(CloudStreamContract.EXTRA_INTERNAL_NAME, name)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                result.success(runCatching { context.startActivity(intent) }.isSuccess)
            }
            else -> result.notImplemented()
        }
    }

    /** Runs [block] off the main thread and answers with its map; a throw is an error the caller can show. */
    private fun run(result: MethodChannel.Result, block: () -> Map<String, Any?>) {
        executor.execute {
            val answer = try {
                Result.success(block())
            } catch (e: Throwable) {
                Result.failure(e)
            }
            main.post {
                answer.fold(
                    { result.success(it) },
                    { result.error("failed", "${it.javaClass.simpleName}: ${it.message}", null) },
                )
            }
        }
    }

    private fun readHandshake(uri: String): Handshake? =
        context.contentResolver.query(android.net.Uri.parse(uri), null, null, null, null)?.use { cursor ->
            if (!cursor.moveToFirst()) return null
            Handshake(
                port = cursor.getInt(cursor.getColumnIndexOrThrow("port")),
                token = cursor.getString(cursor.getColumnIndexOrThrow("token")),
                apiVersion = cursor.getInt(cursor.getColumnIndexOrThrow("apiVersion")),
                versionName = cursor.getString(cursor.getColumnIndexOrThrow("versionName")).orEmpty(),
            )
        }

    // Keep-alive: the add-on's server runs while anything is bound.

    private fun bind() {
        if (connection != null || discovery.installedVersion(nightly) == null) return
        val link = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, service: IBinder?) = Unit
            override fun onServiceDisconnected(name: ComponentName?) = Unit
        }
        val intent = Intent(CloudStreamContract.SERVICE_ACTION).setPackage(packageName)
        val bound = try {
            context.bindService(intent, link, Context.BIND_AUTO_CREATE)
        } catch (e: SecurityException) {
            false
        }
        if (bound) connection = link else runCatching { context.unbindService(link) }
    }

    private fun unbind() {
        connection?.let { runCatching { context.unbindService(it) } }
        connection = null
    }

    // Installing

    private fun install(requiredVersionCode: Long): Map<String, Any?> {
        val installer = CompanionInstaller(
            download = ::download,
            archiveSigners = ::archiveSigners,
            ownSigners = ::ownSigners,
            handToSystem = ::handToSystem,
            isInstalled = { discovery.installedVersion(it == CloudStreamContract.PACKAGE_NIGHTLY) != null },
            versionCode = { discovery.installedVersionCode(it == CloudStreamContract.PACKAGE_NIGHTLY) },
            installedSigners = ::installedSigners,
            recordedFailure = InstallStatusNotes::take,
            canInstall = { Build.VERSION.SDK_INT < Build.VERSION_CODES.O || context.packageManager.canRequestPackageInstalls() },
        )
        val outcome = installer.install(nightly, File(context.cacheDir, "yorin_extensions/system"), requiredVersionCode) { stage ->
            main.post { channel.invokeMethod("stage", mapOf("stage" to stage.wire)) }
        }
        return mapOf("ok" to outcome.ok, "error" to outcome.error)
    }

    private fun download(url: String, into: File) {
        OkHttpClient().newCall(Request.Builder().url(url).build()).execute().use { response ->
            if (!response.isSuccessful) throw java.io.IOException("HTTP ${response.code}")
            into.outputStream().use { out -> response.body.byteStream().copyTo(out) }
        }
    }

    private fun signingFlags() =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else @Suppress("DEPRECATION") PackageManager.GET_SIGNATURES

    private fun archiveSigners(apk: File): List<String>? {
        val info: PackageInfo = context.packageManager.getPackageArchiveInfo(apk.path, signingFlags()) ?: return null
        return signatures(info)
    }

    /** The signing certificates of the installed add-on; null when it isn't installed. */
    private fun installedSigners(pkg: String): Set<String>? = try {
        signatures(context.packageManager.getPackageInfo(pkg, signingFlags())).toSet()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    /** Yorin's own signing certificates, from the running app. */
    private fun ownSigners(): Set<String> =
        signatures(context.packageManager.getPackageInfo(context.packageName, signingFlags())).toSet()

    private fun handToSystem(apk: File, pkg: String) {
        val miui = runCatching { context.packageManager.getPackageInfo("com.miui.packageinstaller", 0) }.isSuccess
        val choice = InstallerChoice.of("packageInstaller", miui)
        // The session installer copies the APK before it returns; the Legacy one reads the file from Android's screen.
        val installer = if (choice == InstallerChoice.LEGACY) LegacySystemInstaller(context) else PackageInstallerSystemInstaller(context)
        installer.install(apk, pkg)
    }

    /** SHA-256 of each signing certificate, as Mihon's `ExtensionLoader.getSignatures`. */
    private fun signatures(info: PackageInfo): List<String> {
        val certificates = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            val signing = info.signingInfo
            when {
                signing == null -> null
                signing.hasMultipleSigners() -> signing.apkContentsSigners
                else -> signing.signingCertificateHistory
            }
        } else {
            @Suppress("DEPRECATION")
            info.signatures
        }
        return certificates.orEmpty().map { sig ->
            java.security.MessageDigest.getInstance("SHA-256").digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
        }
    }
}
