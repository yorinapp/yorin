package app.yorin.yorin_extensions.host

import android.annotation.SuppressLint
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageInstaller
import android.os.Build
import androidx.core.content.ContextCompat
import java.io.File

/**
 * Where an extension APK goes once it has passed the checks. Native `ExtensionInstaller.installApk`: an update of an
 * extension that is installed as its own app (a shared one) goes through Android's installer, so the copy the system
 * and every other Tachiyomi fork use is the one that is updated; only an update of a private copy is kept private.
 */
interface SystemInstaller {
    /** Hands [apk] to Android's package installer (the system's confirmation shows when it needs one). */
    fun install(apk: File, pkgName: String)
}

/**
 * What Android's installer said about a failed install, by package, for a caller that waits for the package to appear
 * (the CloudStream add-on's install) to end at once with the reason instead of waiting out its time limit. The codes are
 * the ones of `CompanionInstallResult.error`: `blocked`, `conflict`, `cancelled`, `install`.
 */
object InstallStatusNotes {
    private val noted = java.util.concurrent.ConcurrentHashMap<String, String>()

    fun note(pkg: String, code: String) {
        noted[pkg] = code
    }

    fun take(pkg: String): String? = noted.remove(pkg)

    /** The code for a `PackageInstaller` failure [status] with its [message]. */
    fun codeOf(status: Int, message: String?): String = when {
        status == STATUS_FAILURE_BLOCKED -> "blocked"
        status == STATUS_FAILURE_CONFLICT || status == STATUS_FAILURE_INCOMPATIBLE -> "conflict"
        message != null && ("UPDATE_INCOMPATIBLE" in message || "INCONSISTENT_CERTIFICATES" in message || "SIGNATURES_DO_NOT_MATCH" in message) -> "conflict"
        status == STATUS_FAILURE_ABORTED -> "cancelled"
        else -> "install"
    }

    // PackageInstaller's constants, copied so this stays plain Kotlin.
    private const val STATUS_FAILURE_BLOCKED = 2
    private const val STATUS_FAILURE_ABORTED = 3
    private const val STATUS_FAILURE_CONFLICT = 5
    private const val STATUS_FAILURE_INCOMPATIBLE = 7
}

/** What an install of a downloaded extension does with it. */
enum class InstallRoute { PRIVATE_COPY, SYSTEM_INSTALLER }

/** Native `BasePreferences.ExtensionInstaller` (the Shizuku installer is not offered here). */
enum class InstallerChoice(val wire: String) {
    LEGACY("legacy"),
    PACKAGE_INSTALLER("packageInstaller"),
    PRIVATE("private"),
    ;

    companion object {
        /** An absent choice is the private install, which is what the account's silent restore uses. */
        fun of(wire: String?, miuiPackageInstaller: Boolean): InstallerChoice {
            val choice = entries.firstOrNull { it.wire == wire } ?: PRIVATE
            // Native `ExtensionInstallerPreference.check`: MIUI's package installer can't take sessions.
            return if (choice == PACKAGE_INSTALLER && miuiPackageInstaller) LEGACY else choice
        }
    }
}

object InstallRoutes {
    /**
     * Native `ExtensionInstaller.installApk`: the update of an extension that is not shared
     * (`isUpdateForPrivatelyInstalled`) is kept as a private copy; a shared one goes through Android's installer;
     * a new install follows the installer preference (Private keeps a private copy, the others hand the APK to Android).
     */
    fun of(installedAsSharedApp: Boolean, hasPrivateCopy: Boolean = false, choice: InstallerChoice = InstallerChoice.PRIVATE): InstallRoute = when {
        installedAsSharedApp -> InstallRoute.SYSTEM_INSTALLER
        hasPrivateCopy -> InstallRoute.PRIVATE_COPY
        choice == InstallerChoice.PRIVATE -> InstallRoute.PRIVATE_COPY
        else -> InstallRoute.SYSTEM_INSTALLER
    }
}

/**
 * Native `ExtensionInstallActivity` (the Legacy installer): the system's install screen is opened for the APK with
 * `ACTION_INSTALL_PACKAGE`, which every device has, MIUI's included.
 */
class LegacySystemInstaller(private val context: Context) : SystemInstaller {
    override fun install(apk: File, pkgName: String) {
        val uri = androidx.core.content.FileProvider.getUriForFile(context, "${context.packageName}.yorin_extensions.files", apk)
        @Suppress("DEPRECATION")
        val intent = Intent(Intent.ACTION_INSTALL_PACKAGE)
            .setDataAndType(uri, "application/vnd.android.package-archive")
            .putExtra(Intent.EXTRA_RETURN_RESULT, true)
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        context.startActivity(intent)
    }
}

/**
 * Native `PackageInstallerInstaller`: a [PackageInstaller] session is written and committed; when Android asks the
 * user to confirm, its confirmation screen is started. The package broadcast then reloads the extension.
 */
class PackageInstallerSystemInstaller(private val context: Context) : SystemInstaller {

    private val receiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            val status = intent.getIntExtra(PackageInstaller.EXTRA_STATUS, PackageInstaller.STATUS_FAILURE)
            if (status == PackageInstaller.STATUS_PENDING_USER_ACTION) {
                @Suppress("DEPRECATION")
                val confirm = intent.getParcelableExtra<Intent>(Intent.EXTRA_INTENT) ?: return
                confirm.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                try {
                    context.startActivity(confirm)
                } catch (_: Exception) {
                    // Some devices have no confirmation screen; the session stays unconfirmed and expires.
                }
            } else if (status != PackageInstaller.STATUS_SUCCESS) {
                val pkg = intent.getStringExtra(PackageInstaller.EXTRA_PACKAGE_NAME)
                if (pkg != null) {
                    InstallStatusNotes.note(pkg, InstallStatusNotes.codeOf(status, intent.getStringExtra(PackageInstaller.EXTRA_STATUS_MESSAGE)))
                }
            }
        }
    }

    @Volatile
    private var registered = false

    @Synchronized
    private fun register() {
        if (registered) return
        ContextCompat.registerReceiver(context, receiver, IntentFilter(ACTION), ContextCompat.RECEIVER_NOT_EXPORTED)
        registered = true
    }

    @SuppressLint("RequestInstallPackagesPolicy")
    override fun install(apk: File, pkgName: String) {
        register()
        val installer = context.packageManager.packageInstaller
        val params = PackageInstaller.SessionParams(PackageInstaller.SessionParams.MODE_FULL_INSTALL).apply {
            setAppPackageName(pkgName)
            setSize(apk.length())
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                setRequireUserAction(PackageInstaller.SessionParams.USER_ACTION_NOT_REQUIRED)
            }
        }
        val id = installer.createSession(params)
        try {
            installer.openSession(id).use { session ->
                apk.inputStream().use { input ->
                    session.openWrite(pkgName, 0, apk.length()).use { out ->
                        input.copyTo(out)
                        session.fsync(out)
                    }
                }
                val sender = PendingIntent.getBroadcast(
                    context,
                    id,
                    Intent(ACTION).setPackage(context.packageName),
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) PendingIntent.FLAG_MUTABLE else 0,
                ).intentSender
                session.commit(sender)
            }
        } catch (e: Exception) {
            runCatching { installer.abandonSession(id) }
            throw e
        }
    }

    private companion object {
        const val ACTION = "app.yorin.yorin_extensions.INSTALL_ACTION"
    }
}
