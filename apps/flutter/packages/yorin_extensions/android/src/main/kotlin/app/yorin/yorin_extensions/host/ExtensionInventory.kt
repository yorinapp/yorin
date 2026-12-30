// Ported from apps/android/app/src/main/java/eu/kanade/tachiyomi/extension/ExtensionManager.kt (Mihon, Apache-2.0):
// `loadExtensions` and its `InstallationListener`.
package app.yorin.yorin_extensions.host

import java.io.File

/** An installed extension that did not load, and why (native `Extension.NotLoaded`). */
class NotLoadedExtension(
    val pkgName: String,
    val name: String,
    val versionName: String,
    val versionCode: Long,
    val family: String,
    val isShared: Boolean,
    /** [mihon.data.extension.host.ExtensionSupport.Reason] code, or `failed`. */
    val reason: String,
    val message: String,
    val signatures: List<String>,
    val libVersion: Double? = null,
) {
    /** The signer the user trusts with "Trust" (native `Reason.Untrusted.signatureHash`). */
    val signatureHash: String? get() = signatures.lastOrNull()
}

/** What loading one package gave. */
sealed interface LoadOutcome {
    class Loaded(val extension: LoadedExtension) : LoadOutcome
    class NotLoaded(val extension: NotLoadedExtension) : LoadOutcome
}

/**
 * The extensions on the device, loaded and not: every shared and private package is judged again on [reloadAll], so
 * one can move between loaded and not loaded in either direction, and extensions that still pass keep their sources
 * ([load] gets the previous instance to reuse).
 */
class ExtensionInventory(
    private val packages: ExtensionPackages,
    private val privateDir: File,
    private val load: (candidate: ExtensionCandidate, previous: LoadedExtension?) -> LoadOutcome,
) {
    private val loaded = LinkedHashMap<String, LoadedExtension>()
    private val notLoaded = LinkedHashMap<String, NotLoadedExtension>()

    @Synchronized
    fun loaded(): List<LoadedExtension> = loaded.values.toList()

    @Synchronized
    fun notLoaded(): List<NotLoadedExtension> = notLoaded.values.toList()

    @Synchronized
    fun loaded(pkgName: String): LoadedExtension? = loaded[pkgName]

    @Synchronized
    fun reloadAll() {
        val previous = HashMap(loaded)
        loaded.clear()
        notLoaded.clear()
        for (candidate in ExtensionDiscovery.discover(packages, privateDir)) {
            put(load(candidate, previous[candidate.pkgName]))
        }
    }

    /** Native `InstallationListener`: answers whether the extensions changed. */
    @Synchronized
    fun packageChanged(pkgName: String, change: PackageChangeReceiver.Change): Boolean {
        val known = pkgName in loaded || pkgName in notLoaded
        return when (change) {
            PackageChangeReceiver.Change.REMOVED -> {
                // Native `onPackageUninstalled` removes the private copy too.
                ExtensionDiscovery.privateFile(privateDir, pkgName).delete()
                loaded.remove(pkgName)
                notLoaded.remove(pkgName)
                known
            }
            PackageChangeReceiver.Change.INSTALLED -> {
                val candidate = ExtensionDiscovery.discoverOne(packages, privateDir, pkgName)
                if (candidate == null) {
                    loaded.remove(pkgName)
                    notLoaded.remove(pkgName)
                    known
                } else {
                    put(load(candidate, loaded[pkgName]))
                    true
                }
            }
        }
    }

    /** A private install or an uninstall done by the host itself. */
    @Synchronized
    fun put(outcome: LoadOutcome) {
        when (outcome) {
            is LoadOutcome.Loaded -> {
                notLoaded.remove(outcome.extension.pkgName)
                loaded[outcome.extension.pkgName] = outcome.extension
            }
            is LoadOutcome.NotLoaded -> {
                loaded.remove(outcome.extension.pkgName)
                notLoaded[outcome.extension.pkgName] = outcome.extension
            }
        }
    }

    @Synchronized
    fun remove(pkgName: String): Boolean {
        val removed = loaded.remove(pkgName) != null
        return notLoaded.remove(pkgName) != null || removed
    }
}
