package yorin.core.translation

import java.io.File

/** Translated segments on disk, one small file per cache key (README, "Cache key"); nothing here is backed up. */
class TranslationDiskCache(private val dir: File) {
    private fun file(key: String) = File(File(dir, key.take(2)), key)

    fun get(key: String): String? = file(key).takeIf { it.isFile }?.readText()

    fun put(key: String, value: String) {
        val f = file(key)
        f.parentFile?.mkdirs()
        val tmp = File(f.parentFile, "$key.tmp")
        tmp.writeText(value)
        if (!tmp.renameTo(f)) tmp.delete()
    }

    fun sizeBytes(): Long = dir.walkTopDown().filter { it.isFile }.sumOf { it.length() }

    fun clear() {
        dir.deleteRecursively()
    }
}
