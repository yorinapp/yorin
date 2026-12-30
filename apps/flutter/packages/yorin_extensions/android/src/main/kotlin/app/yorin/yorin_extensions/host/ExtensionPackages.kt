// Ported from apps/android/app/src/main/java/eu/kanade/tachiyomi/extension/util/ExtensionLoader.kt (Mihon,
// Apache-2.0): `loadExtensions`, `getExtensionInfoFromPkgName`, `selectExtensionPackage`, `isPackageAnExtension`.
package app.yorin.yorin_extensions.host

import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import mihon.data.extension.host.ExtensionFamily
import java.io.File

/**
 * What the registry needs from Android's package manager, behind an interface so the discovery rules can be tested
 * with a fake ([SystemExtensionPackages] on a device).
 */
interface ExtensionPackages {
    /** Every app installed on the device, with the flags of [PACKAGE_FLAGS] (needs `QUERY_ALL_PACKAGES`). */
    fun installedPackages(): List<PackageInfo>

    /** The installed app [pkgName], or null when there is none. */
    fun installedPackage(pkgName: String): PackageInfo?

    /** The package inside the APK file at [path], or null when it isn't one. */
    fun archivePackage(path: String): PackageInfo?

    companion object {
        @Suppress("DEPRECATION")
        val PACKAGE_FLAGS = PackageManager.GET_CONFIGURATIONS or
            PackageManager.GET_META_DATA or
            PackageManager.GET_SIGNATURES or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else 0)
    }
}

class SystemExtensionPackages(context: Context) : ExtensionPackages {
    private val pm = context.packageManager

    override fun installedPackages(): List<PackageInfo> = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
        pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(ExtensionPackages.PACKAGE_FLAGS.toLong()))
    } else {
        pm.getInstalledPackages(ExtensionPackages.PACKAGE_FLAGS)
    }

    override fun installedPackage(pkgName: String): PackageInfo? = try {
        pm.getPackageInfo(pkgName, ExtensionPackages.PACKAGE_FLAGS)
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    override fun archivePackage(path: String): PackageInfo? =
        pm.getPackageArchiveInfo(path, ExtensionPackages.PACKAGE_FLAGS)?.also { info ->
            // getPackageArchiveInfo leaves the paths unset on Android 13+ (Mihon's `fixBasePaths`).
            info.applicationInfo?.apply {
                if (sourceDir == null) sourceDir = path
                if (publicSourceDir == null) publicSourceDir = path
            }
        }
}

/**
 * One extension package found on the device. Shared: installed system-wide as its own app (by Mihon, Keiyoushi's
 * installer, Aniyomi, or by hand), so every Tachiyomi fork can use it. Private: copied into `filesDir/exts`, usable by
 * this app only. [apkPath] is the file its classes load from.
 */
class ExtensionCandidate(val info: PackageInfo, val isShared: Boolean, val apkPath: String) {
    val pkgName: String get() = info.packageName
    val versionCode: Long get() = ExtensionDiscovery.versionCode(info)
}

/** Mihon's rules for finding extension packages and choosing between a shared and a private copy. */
object ExtensionDiscovery {
    const val PRIVATE_SUFFIX = "ext"

    /**
     * A package is an extension when it requires Mihon's `tachiyomi.extension` feature or Aniyomi's
     * `tachiyomi.animeextension` one (native `ExtensionLoader.isPackageAnExtension` and
     * `AniyomiExtensionLoader.isAnimeExtension`).
     */
    fun isExtension(info: PackageInfo): Boolean = family(info) != null

    fun family(info: PackageInfo): ExtensionFamily? =
        ExtensionFamily.ofFeatures(info.reqFeatures.orEmpty().mapNotNull { it.name })

    fun versionCode(info: PackageInfo): Long =
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) info.longVersionCode else @Suppress("DEPRECATION") info.versionCode.toLong()

    /**
     * Native `selectExtensionPackage`: when both exist the shared one is used unless the private one has a higher
     * version code.
     */
    fun select(shared: ExtensionCandidate?, private: ExtensionCandidate?): ExtensionCandidate? = when {
        shared == null -> private
        private == null -> shared
        shared.versionCode >= private.versionCode -> shared
        else -> private
    }

    /** Every extension on the device, shared and private, one per package (native `loadExtensions`). */
    fun discover(packages: ExtensionPackages, privateDir: File): List<ExtensionCandidate> {
        val shared = packages.installedPackages()
            .filter(::isExtension)
            .mapNotNull { info -> info.applicationInfo?.sourceDir?.let { ExtensionCandidate(info, true, it) } }
        val private = privateFiles(privateDir).mapNotNull { privateCandidate(packages, it) }
        val sharedByName = shared.associateBy { it.pkgName }
        val privateByName = private.associateBy { it.pkgName }
        return (sharedByName.keys + privateByName.keys).mapNotNull { select(sharedByName[it], privateByName[it]) }
    }

    /** The extension [pkgName] as it is now, shared or private (native `getExtensionInfoFromPkgName`). */
    fun discoverOne(packages: ExtensionPackages, privateDir: File, pkgName: String): ExtensionCandidate? {
        val file = privateFile(privateDir, pkgName)
        val private = if (file.isFile) privateCandidate(packages, file) else null
        val shared = packages.installedPackage(pkgName)
            ?.takeIf(::isExtension)
            ?.let { info -> info.applicationInfo?.sourceDir?.let { ExtensionCandidate(info, true, it) } }
        return select(shared, private)
    }

    fun privateFile(privateDir: File, pkgName: String) = File(privateDir, "$pkgName.$PRIVATE_SUFFIX")

    private fun privateFiles(privateDir: File): List<File> =
        privateDir.listFiles { f -> f.isFile && f.extension == PRIVATE_SUFFIX }?.sortedBy { it.name }.orEmpty()

    private fun privateCandidate(packages: ExtensionPackages, file: File): ExtensionCandidate? {
        // Android 14 refuses dex files that are writable.
        if (file.canWrite()) file.setReadOnly()
        return packages.archivePackage(file.absolutePath)
            ?.takeIf(::isExtension)
            ?.let { ExtensionCandidate(it, false, file.absolutePath) }
    }
}
