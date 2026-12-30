package app.yorin.flutter

import android.content.ContentValues
import android.content.Context
import android.os.Build
import android.os.Environment
import android.provider.MediaStore
import io.flutter.plugin.common.MethodChannel

/**
 * The Android side of `app.yorin/photos` (Dart `PluginReaderPlatform.savePageNamed`, the native reader's "Save image"):
 * writes a page into the shared Pictures folder as `Pictures/Yorin[/<folder>]/<name>.<extension>` through MediaStore, so
 * it needs no storage permission on Android 10 and later.
 *
 * Calls: `save {bytes, name, extension, folder?}` -> true.
 */
object PhotosChannel {
    private const val ROOT = "Yorin"

    fun attach(context: Context, channel: MethodChannel) {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "save" -> {
                    val bytes = call.argument<ByteArray>("bytes")
                    val name = call.argument<String>("name")
                    val extension = call.argument<String>("extension") ?: "png"
                    val folder = call.argument<String>("folder")
                    if (bytes == null || name == null) {
                        result.error("bad_args", "Nothing to save.", null)
                    } else {
                        try {
                            result.success(save(context, bytes, name, extension, folder))
                        } catch (e: Exception) {
                            result.error("save_failed", e.message ?: "The page could not be saved.", null)
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun save(context: Context, bytes: ByteArray, name: String, extension: String, folder: String?): Boolean {
        val mime = if (extension.equals("jpg", true) || extension.equals("jpeg", true)) "image/jpeg" else "image/png"
        val path = if (folder.isNullOrBlank()) ROOT else "$ROOT/$folder"
        val values = ContentValues().apply {
            put(MediaStore.Images.Media.DISPLAY_NAME, "$name.$extension")
            put(MediaStore.Images.Media.MIME_TYPE, mime)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                put(MediaStore.Images.Media.RELATIVE_PATH, "${Environment.DIRECTORY_PICTURES}/$path")
                put(MediaStore.Images.Media.IS_PENDING, 1)
            }
        }
        val resolver = context.contentResolver
        val uri = resolver.insert(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, values) ?: return false
        resolver.openOutputStream(uri)?.use { it.write(bytes) } ?: return false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            resolver.update(uri, ContentValues().apply { put(MediaStore.Images.Media.IS_PENDING, 0) }, null, null)
        }
        return true
    }
}
