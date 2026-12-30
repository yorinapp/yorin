package app.yorin.yorin_extensions.cloudstream

import android.content.pm.PackageManager

/** The device's apps, as far as the companion needs them. */
interface CompanionPackages {
    /** The companion's version name, or null when it is not installed. */
    fun versionName(pkg: String): String?

    /** The companion's version code, or null when it is not installed (or unknown). */
    fun versionCode(pkg: String): Long? = null
}

/** Reads the handshake row; throws what the content resolver throws (SecurityException without the permission). */
fun interface HandshakeQuery {
    fun read(uri: String): Handshake?
}

/** What the handshake said. */
sealed interface HandshakeResult {
    data class Connected(val handshake: Handshake) : HandshakeResult

    /** The companion is not installed. */
    data object Missing : HandshakeResult

    /** Installed, but this build may not use its bridge: it is signed with another key (a development build). */
    data object Denied : HandshakeResult

    /** Installed, but it gave no row or failed. */
    data class Failed(val message: String) : HandshakeResult
}

/**
 * Finds the companion add-on and reads its handshake (docs/cloudstream-companion.md "Handshake"). The package is
 * Yorin's `app.yorin.cloudstream`, or the Nightly one for the Nightly app; both are reached from any application id of
 * Yorin, the `.fdev` development one included, because the permission is judged by the signing key, not the id.
 */
class CompanionDiscovery(
    private val packages: CompanionPackages,
    private val query: HandshakeQuery,
) {
    /** The version name when installed. */
    fun installedVersion(nightly: Boolean): String? = packages.versionName(CloudStreamContract.packageName(nightly))

    /** The version code when installed. */
    fun installedVersionCode(nightly: Boolean): Long? = packages.versionCode(CloudStreamContract.packageName(nightly))

    fun handshake(nightly: Boolean): HandshakeResult {
        if (installedVersion(nightly) == null) return HandshakeResult.Missing
        return try {
            val shake = query.read(CloudStreamContract.handshakeUri(nightly))
                ?: return HandshakeResult.Failed("the add-on gave no handshake")
            HandshakeResult.Connected(shake)
        } catch (e: SecurityException) {
            HandshakeResult.Denied
        } catch (e: Exception) {
            HandshakeResult.Failed(e.message ?: e.javaClass.simpleName)
        }
    }
}

class AndroidCompanionPackages(private val manager: PackageManager) : CompanionPackages {
    override fun versionName(pkg: String): String? = try {
        manager.getPackageInfo(pkg, 0).versionName.orEmpty()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    @Suppress("DEPRECATION")
    override fun versionCode(pkg: String): Long? = try {
        val info = manager.getPackageInfo(pkg, 0)
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.P) info.longVersionCode else info.versionCode.toLong()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }
}
