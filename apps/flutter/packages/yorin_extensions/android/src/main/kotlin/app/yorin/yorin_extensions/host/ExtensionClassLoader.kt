// Adapted from https://github.com/mihonapp/mihon (mihon/data/dalvik/DelegateLastClassLoaderCompat.kt)
// Copyright The Mihon Open Source Project, Apache-2.0
package app.yorin.yorin_extensions.host

import android.os.Build
import dalvik.system.DelegateLastClassLoader
import dalvik.system.PathClassLoader
import java.net.URL
import java.util.Collections
import java.util.Enumeration

/**
 * The class loader of one extension APK, as Mihon's: the boot class loader first, then the APK, then the app's (the
 * source API and libraries extensions link against). Mihon's own file is not reused in place because it names
 * `Build.VERSION_CODES.CINNAMON_BUN`, which needs compile SDK 37, and Flutter builds plugins against 36.
 */
fun extensionClassLoader(dexPath: String, parent: ClassLoader): ClassLoader =
    // ART recognizes the built-in loader and maps app images compiled for this app's class loader chain, and before
    // Android 17 (API 37) a damaged one crashes every launch until the app is updated. It doesn't recognize this one.
    if (Build.VERSION.SDK_INT >= 37) {
        DelegateLastClassLoader(dexPath, null, parent)
    } else {
        DelegateLastPathClassLoader(dexPath, parent)
    }

private class DelegateLastPathClassLoader(dexPath: String, parent: ClassLoader) : PathClassLoader(dexPath, null, parent) {

    private val bootClassLoader: ClassLoader? = Any::class.java.classLoader

    override fun loadClass(name: String?, resolve: Boolean): Class<*> {
        findLoadedClass(name)?.let { return it }
        if (bootClassLoader != null) {
            try {
                return bootClassLoader.loadClass(name)
            } catch (_: ClassNotFoundException) {
            }
        }
        val fromSelf = try {
            return findClass(name)
        } catch (e: ClassNotFoundException) {
            e
        }
        return try {
            parent.loadClass(name)
        } catch (_: ClassNotFoundException) {
            throw fromSelf
        }
    }

    override fun getResource(name: String?): URL? =
        bootClassLoader?.getResource(name) ?: findResource(name) ?: parent?.getResource(name)

    override fun getResources(name: String?): Enumeration<URL> {
        val resources = buildList {
            bootClassLoader?.getResources(name)?.let { addAll(it.toList()) }
            findResources(name)?.let { addAll(it.toList()) }
            parent?.getResources(name)?.let { addAll(it.toList()) }
        }
        return Collections.enumeration(resources)
    }
}
