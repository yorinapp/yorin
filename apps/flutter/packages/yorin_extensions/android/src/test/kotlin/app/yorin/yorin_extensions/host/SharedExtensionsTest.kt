package app.yorin.yorin_extensions.host

import android.content.Intent
import android.content.pm.ApplicationInfo
import android.content.pm.FeatureInfo
import android.content.pm.PackageInfo
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import org.junit.jupiter.api.io.TempDir
import java.io.File

/**
 * Shared extensions (installed as their own apps by Mihon, Keiyoushi's installer or Aniyomi) found as native's
 * `ExtensionLoader` finds them, against a fake package manager.
 */
class SharedExtensionsTest {

    @TempDir
    lateinit var dir: File

    private val exts get() = File(dir, "exts").apply { mkdirs() }

    private class FakePackages : ExtensionPackages {
        val apps = LinkedHashMap<String, PackageInfo>()
        val archives = HashMap<String, PackageInfo>()
        override fun installedPackages() = apps.values.toList()
        override fun installedPackage(pkgName: String) = apps[pkgName]
        override fun archivePackage(path: String) = archives[path]
    }

    private fun pkg(name: String, version: Int, feature: String? = "tachiyomi.extension", path: String = "/data/app/$name/base.apk") =
        PackageInfo().apply {
            packageName = name
            @Suppress("DEPRECATION")
            versionCode = version
            reqFeatures = feature?.let { arrayOf(FeatureInfo().apply { this.name = it }) }
            applicationInfo = ApplicationInfo().apply { sourceDir = path }
        }

    private fun FakePackages.private(name: String, version: Int, feature: String = "tachiyomi.extension"): File {
        val file = ExtensionDiscovery.privateFile(exts, name).apply { writeText("apk") }
        archives[file.absolutePath] = pkg(name, version, feature, file.absolutePath)
        return file
    }

    @Test
    fun `apps with the Mihon or Aniyomi feature are shared extensions, other apps are not`() {
        val packages = FakePackages()
        packages.apps["eu.kanade.tachiyomi.extension.en.mangadex"] = pkg("eu.kanade.tachiyomi.extension.en.mangadex", 200)
        packages.apps["eu.kanade.tachiyomi.animeextension.en.allanime"] =
            pkg("eu.kanade.tachiyomi.animeextension.en.allanime", 30, feature = "tachiyomi.animeextension")
        packages.apps["com.android.chrome"] = pkg("com.android.chrome", 1, feature = null)
        packages.apps["com.example.camera"] = pkg("com.example.camera", 1, feature = "android.hardware.camera")

        val found = ExtensionDiscovery.discover(packages, exts)

        found.map { it.pkgName } shouldBe listOf(
            "eu.kanade.tachiyomi.extension.en.mangadex",
            "eu.kanade.tachiyomi.animeextension.en.allanime",
        )
        found.all { it.isShared } shouldBe true
        found.first().apkPath shouldBe "/data/app/eu.kanade.tachiyomi.extension.en.mangadex/base.apk"
    }

    @Test
    fun `shared and private copies of one package give one extension, the shared one unless the private is newer`() {
        val packages = FakePackages()
        packages.apps["a"] = pkg("a", 5)
        packages.private("a", 5)
        packages.apps["b"] = pkg("b", 5)
        packages.private("b", 6)
        packages.apps["c"] = pkg("c", 7)
        packages.private("c", 6)
        packages.private("d", 1)

        val found = ExtensionDiscovery.discover(packages, exts).associateBy { it.pkgName }

        found.keys shouldBe setOf("a", "b", "c", "d")
        found.getValue("a").isShared shouldBe true
        found.getValue("b").isShared shouldBe false
        found.getValue("c").isShared shouldBe true
        found.getValue("d").isShared shouldBe false
    }

    @Test
    fun `one package is looked up the same way`() {
        val packages = FakePackages()
        packages.apps["a"] = pkg("a", 1)
        packages.private("a", 2)
        packages.apps["notext"] = pkg("notext", 1, feature = null)

        ExtensionDiscovery.discoverOne(packages, exts, "a")!!.isShared shouldBe false
        ExtensionDiscovery.discoverOne(packages, exts, "notext") shouldBe null
        ExtensionDiscovery.discoverOne(packages, exts, "missing") shouldBe null
    }

    @Test
    fun `trust follows the repositories' keys and the trusted list, private ones too once every key is known`() {
        val store = object : TrustStore {
            var text: String? = null
            override fun read() = text
            override fun write(value: String) { text = value }
        }
        val trust = ExtensionTrust(store)
        // Before the app sent its repositories: private extensions keep working, shared ones are checked.
        trust.isTrusted("p", 1, listOf("k1"), isShared = false) shouldBe true
        trust.isTrusted("s", 1, listOf("k1"), isShared = true) shouldBe false

        trust.configure(listOf("https://keiyoushi/index.min.json" to null)) shouldBe false
        trust.strict shouldBe false
        trust.learn("https://keiyoushi/index.min.json", "k1") shouldBe true
        trust.strict shouldBe true
        trust.isTrusted("s", 1, listOf("k1"), isShared = true) shouldBe true
        trust.isTrusted("p", 1, listOf("other"), isShared = false) shouldBe false

        trust.trust("p", 1, "other")
        trust.isTrusted("p", 1, listOf("other"), isShared = false) shouldBe true
        // Native trusts one version: an update asks again.
        trust.isTrusted("p", 2, listOf("other"), isShared = false) shouldBe false

        // Kept between launches.
        val again = ExtensionTrust(store)
        again.isTrusted("s", 1, listOf("k1"), isShared = true) shouldBe true
        again.isTrusted("p", 1, listOf("other"), isShared = false) shouldBe true

        // A removed repository's extensions are no longer trusted (native drops the store).
        again.configure(emptyList()) shouldBe true
        again.isTrusted("s", 1, listOf("k1"), isShared = true) shouldBe false
        again.revokeAll()
        again.isTrusted("p", 1, listOf("other"), isShared = false) shouldBe false
    }

    @Test
    fun `installs, updates and removals of apps reach the inventory as native's receiver passes them`() {
        val packages = FakePackages()
        packages.apps["a"] = pkg("a", 1)
        val loads = mutableListOf<String>()
        val inventory = ExtensionInventory(packages, exts) { candidate, previous ->
            loads += candidate.pkgName
            if (candidate.pkgName == "untrusted") {
                LoadOutcome.NotLoaded(
                    NotLoadedExtension(candidate.pkgName, "U", "1", candidate.versionCode, "manga", candidate.isShared, "untrusted", "no", listOf("sig")),
                )
            } else {
                LoadOutcome.Loaded(
                    previous ?: LoadedExtension(
                        candidate.pkgName, candidate.pkgName, "1", candidate.versionCode, 1.5, "SAFE", listOf("sig"),
                        emptyList(), isShared = candidate.isShared, apkPath = candidate.apkPath,
                    ),
                )
            }
        }
        inventory.reloadAll()
        inventory.loaded().map { it.pkgName } shouldBe listOf("a")

        packages.apps["untrusted"] = pkg("untrusted", 1)
        inventory.packageChanged("untrusted", PackageChangeReceiver.Change.INSTALLED) shouldBe true
        inventory.notLoaded().single().signatureHash shouldBe "sig"

        // Not an extension: nothing changes.
        packages.apps["com.example"] = pkg("com.example", 1, feature = null)
        inventory.packageChanged("com.example", PackageChangeReceiver.Change.INSTALLED) shouldBe false
        inventory.packageChanged("com.example", PackageChangeReceiver.Change.REMOVED) shouldBe false

        // Removing the app removes the private copy too (native `onPackageUninstalled`).
        val privateCopy = packages.private("a", 1)
        packages.apps.remove("a")
        inventory.packageChanged("a", PackageChangeReceiver.Change.REMOVED) shouldBe true
        privateCopy.exists() shouldBe false
        inventory.loaded() shouldBe emptyList()

        // A reload keeps the instance of an extension that did not change.
        packages.apps["b"] = pkg("b", 3)
        inventory.reloadAll()
        val first = inventory.loaded("b")
        inventory.reloadAll()
        (inventory.loaded("b") === first) shouldBe true
    }

    @Test
    fun `an update's broadcasts count once, as native's receiver`() {
        PackageChangeReceiver.classify(Intent.ACTION_PACKAGE_ADDED, replacing = false) shouldBe PackageChangeReceiver.Change.INSTALLED
        PackageChangeReceiver.classify(Intent.ACTION_PACKAGE_ADDED, replacing = true) shouldBe null
        PackageChangeReceiver.classify(Intent.ACTION_PACKAGE_REMOVED, replacing = true) shouldBe null
        PackageChangeReceiver.classify(Intent.ACTION_PACKAGE_REPLACED, replacing = true) shouldBe PackageChangeReceiver.Change.INSTALLED
        PackageChangeReceiver.classify(Intent.ACTION_PACKAGE_REMOVED, replacing = false) shouldBe PackageChangeReceiver.Change.REMOVED
        PackageChangeReceiver.classify("other", replacing = false) shouldBe null
    }
}
