package app.yorin.yorin_extensions.host

import android.content.Context
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.drawable.Drawable
import java.io.File

/**
 * An installed extension's own icon as a PNG file, for the Extensions list and Browse. Native draws it with
 * `ExtensionIconFetcher`: the package's icon (`applicationInfo.loadIcon`), not the repository's picture, so an
 * extension that came from no repository, such as a shared Keiyoushi one, has its icon too. The file is named after
 * the version, so an update draws a new one.
 */
class ExtensionIcons(private val context: Context, private val dir: File) {

    /** The icon file of [candidate], drawn when it is not on disk yet; null when the package has no icon. */
    fun path(candidate: ExtensionCandidate): String? {
        val file = File(dir, "${candidate.pkgName}-${candidate.versionCode}.png")
        if (file.isFile && file.length() > 0) return file.absolutePath
        return try {
            val drawable = load(candidate) ?: return null
            dir.mkdirs()
            val size = SIZE_PX
            val bitmap = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888)
            drawable.setBounds(0, 0, size, size)
            drawable.draw(Canvas(bitmap))
            // Written beside the final name first: a half-written icon must never be picked up.
            val part = File(dir, "${file.name}.part")
            part.outputStream().use { bitmap.compress(Bitmap.CompressFormat.PNG, 100, it) }
            if (!part.renameTo(file)) return null
            dir.listFiles { f -> f.name.startsWith("${candidate.pkgName}-") && f != file && f.extension == "png" }?.forEach { it.delete() }
            file.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun load(candidate: ExtensionCandidate): Drawable? {
        val manager = context.packageManager
        val info = candidate.info.applicationInfo ?: return null
        if (!candidate.isShared) {
            // A private copy is not installed: its resources are read from the APK file.
            info.sourceDir = candidate.apkPath
            info.publicSourceDir = candidate.apkPath
        }
        return info.loadIcon(manager)
    }

    private companion object {
        const val SIZE_PX = 144
    }
}
