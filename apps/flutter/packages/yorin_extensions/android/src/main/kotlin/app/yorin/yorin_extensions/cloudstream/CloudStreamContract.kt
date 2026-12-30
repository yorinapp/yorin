// The bridge interface v1 (docs/cloudstream-companion.md): names both apps are built against. Ported from
// apps/android/app/src/main/java/mihon/feature/media/cloudstream/CloudStreamContract.kt.
package app.yorin.yorin_extensions.cloudstream

object CloudStreamContract {
    const val API_VERSION = 1
    const val PACKAGE = "app.yorin.cloudstream"
    const val PACKAGE_NIGHTLY = "$PACKAGE.nightly"
    const val PERMISSION = "$PACKAGE.permission.BRIDGE"
    const val SERVICE_ACTION = "$PACKAGE.BRIDGE"
    const val SETTINGS_ACTION = "$PACKAGE.SETTINGS"
    const val EXTRA_INTERNAL_NAME = "internalName"

    /** Where the companion APK comes from: each Yorin Server release carries it. */
    const val APK_URL = "https://github.com/yorinapp/yorin-server/releases/latest/download/Yorin-CloudStream.apk"

    /** Nightly's companion (its own package and key) stays on one fixed release. */
    const val APK_URL_NIGHTLY =
        "https://github.com/yorinapp/yorin-server/releases/download/addon-nightly/Yorin-CloudStream-Nightly.apk"

    fun packageName(nightly: Boolean) = if (nightly) PACKAGE_NIGHTLY else PACKAGE

    fun apkUrl(nightly: Boolean) = if (nightly) APK_URL_NIGHTLY else APK_URL

    fun handshakeUri(nightly: Boolean) = "content://${packageName(nightly)}.bridge/handshake"

    /** Yorin Nightly (`app.yorin.nightly`, with or without the `.fdev` development suffix) pairs with the Nightly add-on. */
    fun isNightlyApp(applicationId: String) = applicationId == "app.yorin.nightly" || applicationId.startsWith("app.yorin.nightly.")
}

/** The one row of the handshake query. */
data class Handshake(val port: Int, val token: String, val apiVersion: Int, val versionName: String)

/** Whether a downloaded companion APK may be installed: signed with one of Yorin's own certificates. */
object CompanionSigning {
    /** Both sets are SHA-256 hex digests; an empty set on either side accepts nothing. */
    fun accepts(apk: Collection<String>?, own: Collection<String>): Boolean {
        if (apk.isNullOrEmpty() || own.isEmpty()) return false
        val trusted = own.mapTo(HashSet()) { it.lowercase() }
        return apk.any { it.lowercase() in trusted }
    }
}
