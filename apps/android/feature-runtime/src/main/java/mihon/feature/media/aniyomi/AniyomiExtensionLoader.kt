// Adapted from https://github.com/aniyomiorg/aniyomi
// Copyright The Aniyomi Open Source Project, Apache-2.0
package mihon.feature.media.aniyomi

import android.annotation.SuppressLint
import android.content.Context
import android.content.pm.PackageInfo
import android.content.pm.PackageManager
import android.os.Build
import androidx.core.content.pm.PackageInfoCompat
import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.AnimeSourceFactory
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import logcat.LogPriority
import mihon.data.dalvik.DelegateLastClassLoaderCompat
import mihon.data.extension.host.ExtensionFamily
import mihon.data.extension.host.ExtensionSupport
import mihon.domain.extension.model.ContentWarning
import tachiyomi.core.common.util.system.logcat

/** What loading one installed Aniyomi extension package gave. */
sealed interface AniyomiLoadResult {
    data class Success(val extension: AniyomiExtension.Installed) : AniyomiLoadResult
    data class Untrusted(val extension: AniyomiExtension.Untrusted) : AniyomiLoadResult
    data class Failed(val pkgName: String, val name: String, val reason: String) : AniyomiLoadResult
}

/**
 * Loads the Aniyomi extensions installed in the system (packages requiring the `tachiyomi.animeextension` feature).
 * Private installs aren't supported: that folder is the manga loader's.
 */
@SuppressLint("PackageManagerGetSignatures")
internal object AniyomiExtensionLoader {

    private val keys = ExtensionFamily.ANIME.keys

    @Suppress("DEPRECATION")
    private val PACKAGE_FLAGS = PackageManager.GET_CONFIGURATIONS or
        PackageManager.GET_META_DATA or
        PackageManager.GET_SIGNATURES or
        (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) PackageManager.GET_SIGNING_CERTIFICATES else 0)

    /** Every installed anime extension package. */
    fun installedPackages(context: Context): List<PackageInfo> {
        val pm = context.packageManager
        val packages = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            pm.getInstalledPackages(PackageManager.PackageInfoFlags.of(PACKAGE_FLAGS.toLong()))
        } else {
            pm.getInstalledPackages(PACKAGE_FLAGS)
        }
        return packages.filter(::isAnimeExtension)
    }

    fun packageInfo(context: Context, pkgName: String): PackageInfo? = try {
        context.packageManager.getPackageInfo(pkgName, PACKAGE_FLAGS).takeIf(::isAnimeExtension)
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    /** Loads [pkgInfo] when its lib version is supported and it is [trusted] (given its signatures). */
    fun load(
        context: Context,
        pkgInfo: PackageInfo,
        trusted: (PackageInfo, List<String>) -> Boolean,
    ): AniyomiLoadResult {
        val pm = context.packageManager
        val appInfo = pkgInfo.applicationInfo
        val metaData = appInfo?.metaData
        val pkgName = pkgInfo.packageName
        val extName = metaData?.getString(keys.name)
            ?: appInfo?.let { pm.getApplicationLabel(it).toString().substringAfter(keys.labelPrefix) }
            ?: pkgName
        val versionName = pkgInfo.versionName
        val versionCode = PackageInfoCompat.getLongVersionCode(pkgInfo)

        fun failed(reason: String) = AniyomiLoadResult.Failed(pkgName, extName, reason).also {
            logcat(LogPriority.WARN) { "Anime extension $pkgName not loaded: $reason" }
        }

        val signatures = ExtensionLoader.getSignatures(pkgInfo).orEmpty()
        val verdict = ExtensionSupport.check(
            metadata = metaData?.let {
                ExtensionSupport.Metadata(
                    // Aniyomi reads its lib as an int
                    extensionLib = it.getInt(keys.extensionLib).toFloat(),
                    sourceClass = it.getString(keys.sourceClass),
                    nsfw = it.getInt(keys.nsfw),
                    contentWarning = if (it.containsKey(keys.contentWarning)) it.getInt(keys.contentWarning) else null,
                )
            },
            versionName = versionName,
            signatures = signatures,
            isTrusted = { trusted(pkgInfo, signatures) },
            allowedContentWarnings = null,
            family = ExtensionFamily.ANIME,
        )
        val libVersion = verdict.libVersion
        when (verdict.reason) {
            ExtensionSupport.Reason.Ok -> Unit
            ExtensionSupport.Reason.Malformed -> {
                return failed(if (libVersion == null) "Malformed package" else "No source class")
            }
            ExtensionSupport.Reason.UnsupportedLibVersion -> {
                val supported = ExtensionSupport.SUPPORTED_ANIME_LIB_VERSIONS.joinToString { it.toInt().toString() }
                return failed("Extension lib $libVersion isn't supported ($supported)")
            }
            ExtensionSupport.Reason.Unsigned -> return failed("Not signed")
            ExtensionSupport.Reason.Untrusted -> {
                val untrusted = AniyomiExtension.Untrusted(
                    extName,
                    pkgName,
                    versionName!!,
                    versionCode,
                    libVersion!!,
                    signatures.last(),
                )
                return AniyomiLoadResult.Untrusted(untrusted)
            }
            ExtensionSupport.Reason.Filtered -> Unit
        }
        if (appInfo == null || metaData == null || versionName == null || libVersion == null) {
            return failed("Malformed package")
        }

        val isNsfw = verdict.contentWarning != ContentWarning.SAFE
        val classLoader = try {
            DelegateLastClassLoaderCompat(appInfo.sourceDir, null, context.classLoader)
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e) { "Anime extension load error: $extName" }
            return failed(e.message ?: e.toString())
        }
        val sourceClasses = metaData.getString(keys.sourceClass)!!
        val sources = sourceClasses.split(";")
            .map { it.trim().let { name -> if (name.startsWith(".")) pkgName + name else name } }
            .flatMap {
                // Throwable: a source built against API this app lacks fails with a LinkageError
                try {
                    when (val obj = Class.forName(it, false, classLoader).getDeclaredConstructor().newInstance()) {
                        is AnimeSource -> listOf(obj)
                        is AnimeSourceFactory -> obj.createSources()
                        else -> throw Exception("Unknown source class type: ${obj.javaClass}")
                    }
                } catch (e: Throwable) {
                    logcat(LogPriority.ERROR, e) { "Anime extension load error: $extName ($it)" }
                    return failed(generateSequence(e) { cause -> cause.cause }.last().toString())
                }
            }

        val langs = sources.map { it.lang }.toSet()
        return AniyomiLoadResult.Success(
            AniyomiExtension.Installed(
                name = extName,
                pkgName = pkgName,
                versionName = versionName,
                versionCode = versionCode,
                libVersion = libVersion,
                lang = if (langs.size == 1) langs.first() else "all",
                isNsfw = isNsfw,
                sources = sources,
                signatures = signatures,
            ),
        )
    }

    private fun isAnimeExtension(pkgInfo: PackageInfo): Boolean =
        ExtensionFamily.ofFeatures(pkgInfo.reqFeatures.orEmpty().mapNotNull { it.name }) == ExtensionFamily.ANIME
}
