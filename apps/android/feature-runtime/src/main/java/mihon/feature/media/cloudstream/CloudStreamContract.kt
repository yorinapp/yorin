package mihon.feature.media.cloudstream

import kotlinx.serialization.Serializable

/** The bridge interface v1 (docs/cloudstream-companion.md): names both apps are built against. */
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

    /** The oldest add-on version code Yorin works with; a newer one can come from the release manifest. */
    const val MIN_ADDON_VERSION_CODE = 2L

    /** The latest Yorin Server release's manifest; its `addon.versionCode` can raise the minimum. */
    const val MANIFEST_URL = "https://github.com/yorinapp/yorin-server/releases/latest/download/manifest.json"

    fun packageName(nightly: Boolean) = if (nightly) PACKAGE_NIGHTLY else PACKAGE

    fun apkUrl(nightly: Boolean) = if (nightly) APK_URL_NIGHTLY else APK_URL

    fun handshakeUri(nightly: Boolean) = "content://${packageName(nightly)}.bridge/handshake"
}

/** The one row of the handshake query. */
data class Handshake(val port: Int, val token: String, val apiVersion: Int, val versionName: String) {
    val base: String get() = "http://127.0.0.1:$port/$token/"
}

/** An extension of a CloudStream repository, as the companion reports it. */
@Serializable
data class CloudStreamExtension(
    val internalName: String,
    val name: String = internalName,
    val version: Int = 0,
    val installedVersion: Int? = null,
    val tvTypes: List<String> = emptyList(),
    val language: String? = null,
    val iconUrl: String? = null,
    val description: String? = null,
    val status: Int = 1,
    val hasSettings: Boolean = false,
    val error: String? = null,
) {
    val installed: Boolean get() = installedVersion != null
    val hasUpdate: Boolean get() = installedVersion != null && version > installedVersion

    /** CloudStream's status 0 is "down". */
    val isDown: Boolean get() = status == 0
}

@Serializable
data class CloudStreamRepo(
    val url: String,
    val name: String = "",
    val description: String? = null,
    val extensions: List<CloudStreamExtension> = emptyList(),
) {
    val installedCount: Int get() = extensions.count { it.installed }
    val updates: List<CloudStreamExtension> get() = extensions.filter { it.hasUpdate }
}

/** One installed extension that loaded, served as a Stremio add-on. */
@Serializable
data class CloudStreamAddon(
    val internalName: String,
    val name: String = internalName,
    val manifestUrl: String,
    /** Whether it answers streams of regular titles (IMDb ids); absent from an engine that predates the setting. */
    val useForOtherTitles: Boolean? = null,
)

@Serializable
data class CloudStreamStatus(val apiVersion: Int = 1, val versionName: String = "")
