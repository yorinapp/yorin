// Adapted from https://github.com/mihonapp/mihon
// Copyright The Mihon Open Source Project, Apache-2.0
package eu.kanade.tachiyomi

/**
 * Used by extensions (same name and members as Mihon's `AppInfo`). The host app's version comes from
 * [app.yorin.yorin_extensions.host.HostServices].
 */
@Suppress("UNUSED")
object AppInfo {
    internal var versionCode: Int = 0
    internal var versionName: String = ""

    /** @since extension-lib 1.3 */
    fun getVersionCode(): Int = versionCode

    /** @since extension-lib 1.3 */
    fun getVersionName(): String = versionName

    /**
     * The image MIME types the reader shows (Flutter's decoders).
     *
     * @since extension-lib 1.5
     */
    fun getSupportedImageMimeTypes(): List<String> =
        listOf("image/jpeg", "image/png", "image/webp", "image/gif", "image/bmp")
}
