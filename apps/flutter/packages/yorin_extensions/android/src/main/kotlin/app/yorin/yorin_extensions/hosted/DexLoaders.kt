package app.yorin.yorin_extensions.hosted

import android.content.Context
import dalvik.system.DexClassLoader
import dalvik.system.DexFile
import java.io.File
import java.util.zip.ZipEntry
import java.util.zip.ZipFile
import java.util.zip.ZipOutputStream

/**
 * Loads a user-added Kotatsu parsers file on Android (contracts/source-shims/README.md, Kotatsu, "Android").
 *
 * - The file must hold dex code (`classes.dex`: a dexed JAR or an APK). A JAR of plain Java classes is refused in
 *   words ([PLAIN_JAR]); Yorin does not convert it on the device.
 * - The classes it contains are defined from it, child first, so a whole parsers library brings its own
 *   `org.koitharu.kotatsu.parsers` API; the host's own Kotatsu bridge (built with D8 into the plugin's assets) is
 *   defined again on the same loader, so it links against that API instead of the host's declaration. Anything the
 *   file does not hold, and everything of the platform, Kotlin, OkHttp, Jsoup and the hosted models, comes from the
 *   app ([DELEGATED]).
 */
object KotatsuDex {
    const val PLAIN_JAR =
        "This Kotatsu parsers file has plain Java classes, and Android needs a dexed JAR (with classes.dex) or an APK, so Yorin cannot add it"
    const val NO_BRIDGE = "This build has no Kotatsu bridge, so Kotatsu parsers can not run in it"

    private const val BRIDGE_ASSET = "yorin_sources/classes.dex"
    private const val BRIDGE_PACKAGE = "app.yorin.sourcehosts.kotatsu.bridge."

    /** Packages that always come from the app, whatever the file holds. */
    private val DELEGATED = listOf(
        "java.", "javax.", "android.", "androidx.", "dalvik.", "libcore.", "org.json.", "org.w3c.", "org.xml.", "kotlin.",
        "kotlinx.", "okhttp3.", "okio.", "org.jsoup.", "app.yorin.sourcehosts.",
    )

    fun hasDex(file: File): Boolean = runCatching {
        ZipFile(file).use { zip -> zip.entries().asSequence().any { it.name.matches(Regex("classes\\d*\\.dex")) } }
    }.getOrDefault(false)

    class Loaded(val loader: ClassLoader, val classNames: List<String>)

    /** [file] is a read-only copy in the app's private folder (Android 14 refuses writable dex files). */
    fun load(context: Context, file: File, parent: ClassLoader): Loaded {
        val bridge = bridgeJar(context)
        val optimized = File(context.codeCacheDir, "yorin_sources").apply { mkdirs() }
        val loader = ChildFirstLoader("${file.absolutePath}${File.pathSeparator}${bridge.absolutePath}", optimized.absolutePath, parent)
        @Suppress("DEPRECATION")
        val dex = DexFile(file)
        val names = try {
            dex.entries().toList()
        } finally {
            dex.close()
        }
        return Loaded(loader, names.filterNot { it.contains('$') })
    }

    /** The bridge's dex wrapped as a read-only JAR, rebuilt when the app updates. */
    private fun bridgeJar(context: Context): File {
        val dir = File(context.filesDir, "yorin_sources/bridge").apply { mkdirs() }
        val version = runCatching { context.packageManager.getPackageInfo(context.packageName, 0).lastUpdateTime }.getOrDefault(0L)
        val jar = File(dir, "bridge-$version.jar")
        if (jar.exists()) return jar
        dir.listFiles()?.forEach { it.delete() }
        val bytes = try {
            context.assets.open(BRIDGE_ASSET).use { it.readBytes() }
        } catch (_: java.io.IOException) {
            throw IllegalStateException(NO_BRIDGE)
        }
        val tmp = File(dir, "bridge.tmp")
        ZipOutputStream(tmp.outputStream()).use { zip ->
            zip.putNextEntry(ZipEntry("classes.dex"))
            zip.write(bytes)
            zip.closeEntry()
        }
        tmp.setReadOnly()
        tmp.renameTo(jar)
        return jar
    }

    private class ChildFirstLoader(path: String, optimized: String, parent: ClassLoader) : DexClassLoader(path, optimized, null, parent) {
        override fun loadClass(name: String, resolve: Boolean): Class<*> = synchronized(this) {
            findLoadedClass(name)?.let { return it }
            val own = DELEGATED.none(name::startsWith) || name.startsWith(BRIDGE_PACKAGE)
            if (own) {
                try {
                    return findClass(name)
                } catch (_: ClassNotFoundException) {
                    // Not in the file: the app's declaration.
                }
            }
            super.loadClass(name, resolve)
        }
    }
}

/** IReader extension APKs: a plain `DexClassLoader` whose parent is the app, so `ireader.core.*`, Ktor and Ksoup come from it. */
object IReaderDex {
    fun load(context: Context, apk: File, parent: ClassLoader): ClassLoader {
        val optimized = File(context.codeCacheDir, "yorin_sources").apply { mkdirs() }
        return DexClassLoader(apk.absolutePath, optimized.absolutePath, null, parent)
    }
}
