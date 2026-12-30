package app.yorin.sourcehosts

import java.io.Closeable
import java.io.File

/**
 * The name `source-hosts` uses for the JVM host's JAR loader (`URLClassLoader` that defines classes from bytes), which
 * Android cannot do. Only `KotatsuHost.loadJar` and `IReaderHost.loadJar` use it, the JVM host's entry points; the
 * Android host loads dex through `app.yorin.yorin_extensions.hosted.KotatsuDex` and `IReaderDex` instead and calls the
 * hosts' `create` and `load` directly. A stand-in like `eu.kanade.tachiyomi.network.NetworkHelper`: it loads nothing.
 */
@Suppress("UNUSED_PARAMETER")
class ExtensionClassLoader(
    val jar: File,
    parent: ClassLoader,
    rebindPrefixes: List<String> = emptyList(),
    hostPrefixes: List<String> = emptyList(),
) : ClassLoader(parent), Closeable {
    val classNames: List<String> = emptyList()

    fun contains(className: String): Boolean = false

    override fun loadClass(name: String, resolve: Boolean): Class<*> =
        throw UnsupportedOperationException("Android loads Kotatsu and IReader files through DexClassLoader")

    override fun close() = Unit
}
