package mihon.feature.hosts

import dalvik.system.DexClassLoader
import dalvik.system.DexFile
import java.io.File
import java.security.MessageDigest
import java.util.zip.ZipFile

/** What a user-added JVM extension file holds, decided before anything is loaded (Kotatsu, IReader). */
enum class HostFileKind {
    /** Has `classes.dex`: Android can load it. */
    DEX,

    /** Plain Java classes (a JAR as parser libraries publish it): Android cannot load it as it is. */
    PLAIN_CLASSES,

    /** Neither: not an extension file. */
    NONE,
}

/** Files and class loading for the formats that run user-added code (Kotatsu parser JARs, IReader extensions). */
object HostFiles {

    fun kind(file: File): HostFileKind = try {
        ZipFile(file).use { zip ->
            val names = zip.entries().asSequence().map { it.name }
            var classes = false
            for (name in names) {
                if (name.startsWith("classes") && name.endsWith(".dex") && '/' !in name) return HostFileKind.DEX
                if (name.endsWith(".class")) classes = true
            }
            if (classes) HostFileKind.PLAIN_CLASSES else HostFileKind.NONE
        }
    } catch (_: Exception) {
        HostFileKind.NONE
    }

    /** The words for a file Android cannot load, naming the file types that work. */
    fun refusal(kind: HostFileKind): String = when (kind) {
        HostFileKind.DEX -> ""
        HostFileKind.PLAIN_CLASSES ->
            "This file holds plain Java classes, which Android cannot run. Add a JAR or APK that already has " +
                "classes.dex inside (convert it with d8 first)."
        HostFileKind.NONE -> "This is not a JAR or APK that Yorin can run. Add a JAR or APK with classes.dex inside."
    }

    /**
     * A loader for [file] whose parent is the app, so the host's API declaration (Kotatsu's parsers API, IReader's
     * source API, Ktor, Ksoup, OkHttp) always wins over copies inside the file. Android refuses to load code from a
     * file that can be written, so the file is made read only first.
     */
    fun loader(file: File, optimizedDirectory: File?): ClassLoader {
        file.setReadOnly()
        optimizedDirectory?.mkdirs()
        return DexClassLoader(
            file.absolutePath,
            optimizedDirectory?.absolutePath,
            null,
            HostFiles::class.java.classLoader,
        )
    }

    /** Every class name in the file's dex. */
    @Suppress("DEPRECATION")
    fun classNames(file: File): List<String> {
        val dex = DexFile(file)
        return try {
            dex.entries().asSequence().filterNot { it.contains('$') }.sorted().toList()
        } finally {
            dex.close()
        }
    }

    fun writeAtomically(target: File, data: ByteArray) {
        target.parentFile?.mkdirs()
        val temporary = File(target.parentFile, "${target.name}.tmp")
        temporary.writeBytes(data)
        // A read-only file from an earlier load blocks the rename on some devices
        target.delete()
        if (!temporary.renameTo(target)) {
            temporary.delete()
            throw IllegalStateException("Couldn't write ${target.path}")
        }
    }

    fun hex(algorithm: String, data: ByteArray): String =
        MessageDigest.getInstance(algorithm).digest(data).joinToString("") { "%02x".format(it) }

    /** A short, file-name safe key for an address. */
    fun key(text: String): String = hex("SHA-256", text.toByteArray()).take(16)
}
