package app.yorin.yorin_extensions.host

import android.content.Context
import android.content.pm.PackageInfo
import android.content.Intent
import android.net.Uri
import android.os.Build
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.protobuf.ProtoBuf
import mihon.data.extension.host.ExtensionFamily
import mihon.data.extension.host.ExtensionSupport
import mihon.data.extension.host.RepoRedirects
import mihon.domain.extension.model.ContentWarning
import okhttp3.OkHttpClient
import okhttp3.Request
import java.io.File
import java.io.IOException
import java.security.MessageDigest

/**
 * Mihon and Aniyomi extensions as Mihon's `ExtensionLoader` and `ExtensionManager` find them (apps/android
 * `eu/kanade/tachiyomi/extension/util/ExtensionLoader.kt`, `ExtensionManager.kt`):
 * - shared ones, installed system-wide as their own apps (by Mihon, Keiyoushi's installer, Aniyomi), found through
 *   the package manager by their `tachiyomi.extension` / `tachiyomi.animeextension` feature (`QUERY_ALL_PACKAGES`);
 * - private ones, copied read-only to `filesDir/exts/<pkg>.ext` (Mihon's own folder, so extensions installed by the
 *   native app carry over; Android 14 refuses writable dex files).
 * When both exist the shared one is used unless the private one is newer ([ExtensionDiscovery.select]).
 *
 * Every package is checked like native ([ExtensionSupport]: lib version, signature, trust, content warning); one that
 * fails stays listed as not loaded with its reason ([NotLoadedExtension]), so an untrusted one can be trusted. Apps
 * installed, updated or removed while Yorin runs are picked up by [PackageChangeReceiver] and reported as
 * `{type: "extensions", change, pkgName}` events.
 */
class ApkExtensionRegistry(
    private val context: Context,
    private val network: NetworkHelper,
    private val events: (JsonObject) -> Unit,
    private val packages: ExtensionPackages = SystemExtensionPackages(context),
    private val trust: ExtensionTrust = ExtensionTrust(PreferencesTrustStore(context)),
    private val systemInstaller: SystemInstaller = PackageInstallerSystemInstaller(context),
    private val legacyInstaller: SystemInstaller = LegacySystemInstaller(context),
) : ExtensionRegistry {

    private val icons = ExtensionIcons(context, File(context.cacheDir, "yorin_extensions/icons"))

    override fun iconPath(pkgName: String): String? {
        val candidate = ExtensionDiscovery.discoverOne(packages, extsDir, pkgName) ?: return null
        return icons.path(candidate)
    }

    private val extsDir = File(context.filesDir, "exts")
    private val inventory = ExtensionInventory(packages, extsDir, ::loadCandidate)
    private var started = false

    /** The content warnings installed extensions may have; null lets every one load (native `takeIf { apply }`). */
    @Volatile
    private var allowedWarnings: Set<ContentWarning>? = null

    private fun parseWarnings(element: JsonElement?): Set<ContentWarning>? = (element as? JsonArray)?.map { e ->
        val name = (e as? JsonPrimitive)?.content
        ContentWarning.entries.firstOrNull { it.name == name } ?: throw HostException("badRequest", "unknown content warning")
    }?.toSet()

    private fun start() {
        synchronized(this) {
            if (started) return
            started = true
            inventory.reloadAll()
        }
        val shared = inventory.loaded().count { it.isShared } + inventory.notLoaded().count { it.isShared }
        log("info", "extensions: ${inventory.loaded().size} loaded, ${inventory.notLoaded().size} not loaded, $shared shared")
        PackageChangeReceiver(::onPackageChanged).register(context)
    }

    override fun installed(): List<LoadedExtension> {
        start()
        return inventory.loaded()
    }

    override fun notLoaded(): List<NotLoadedExtension> {
        start()
        return inventory.notLoaded()
    }

    private fun onPackageChanged(pkgName: String, change: PackageChangeReceiver.Change) {
        if (!inventory.packageChanged(pkgName, change)) return
        log("info", "extension $pkgName ${change.name.lowercase()}")
        changed(change.name.lowercase(), pkgName)
    }

    /** Everything is judged again after what counts as trusted changed (native `ExtensionManager` init). */
    private fun reloadAll(why: String) {
        start()
        inventory.reloadAll()
        changed(why, null)
    }

    override fun configure(args: JsonObject): JsonElement {
        val repositories = (args["repositories"] as? JsonArray).orEmpty().mapNotNull { e ->
            val obj = e as? JsonObject ?: return@mapNotNull null
            val url = obj.stringOrNull("url") ?: return@mapNotNull null
            url to obj.stringOrNull("signingKey")
        }
        val trustChanged = trust.configure(repositories)
        // Native `ExtensionManager` init: `enabledContentWarnings` (when `applyContentWarningsToInstalled`) is part of
        // what decides whether an installed extension loads, so a change loads them again. An absent key leaves it.
        var warningsChanged = false
        if (args.containsKey("allowedContentWarnings")) {
            val next = parseWarnings(args["allowedContentWarnings"])
            warningsChanged = next != allowedWarnings
            allowedWarnings = next
        }
        if (trustChanged || warningsChanged) reloadAll(if (trustChanged) "trust" else "contentWarnings")
        return buildJsonObject {
            put("strict", trust.strict)
            put("signingKeys", trust.signingKeys().size)
        }
    }

    override fun trust(args: JsonObject): JsonElement {
        if ((args["revokeAll"] as? JsonPrimitive)?.content == "true") {
            trust.revokeAll()
        } else {
            val pkgName = args.string("pkgName")
            val versionCode = (args["versionCode"] as? JsonPrimitive)?.content?.toLongOrNull()
                ?: throw HostException("badRequest", "missing versionCode")
            trust.trust(pkgName, versionCode, args.string("signatureHash"))
        }
        reloadAll("trust")
        return JsonPrimitive(true)
    }

    /**
     * The download runs outside the registry's lock, so the sources of installed extensions keep answering while an
     * APK downloads; the checks, the copy and the load hold it.
     */
    override fun install(args: JsonObject): LoadedExtension {
        val signingKeys = args.strings("signingKeys")
        val trusted = args.strings("trustedExtensions").toSet()
        val allowed = if (args.containsKey("allowedContentWarnings")) parseWarnings(args["allowedContentWarnings"]) else allowedWarnings

        val tmp = File.createTempFile("extension", ".apk", context.cacheDir)
        try {
            val path = args.stringOrNull("path")
            event("downloading", args.stringOrNull("pkgName"))
            if (path != null) File(path).copyTo(tmp, overwrite = true) else tmp.writeBytes(fetch(args.string("apkUrl")))
            return synchronized(this) { installDownloaded(tmp, args, signingKeys, trusted, allowed) }
        } finally {
            tmp.delete()
        }
    }

    private fun installDownloaded(
        tmp: File,
        args: JsonObject,
        signingKeys: List<String>,
        trusted: Set<String>,
        allowed: Set<ContentWarning>?,
    ): LoadedExtension {
        start()
        val info = packageInfo(tmp)
        args.stringOrNull("pkgName")?.let {
            if (it != info.packageName) throw HostException("malformed", "the APK is ${info.packageName}, not $it")
        }
        val signatures = signatures(info)
        // Native `installPrivateExtensionFile`: same signer and no downgrade against the copy in use, shared or not.
        val current = inventory.loaded(info.packageName)
        val currentInfo = if (current == null) ExtensionDiscovery.discoverOne(packages, extsDir, info.packageName)?.info else null
        val currentSignatures = current?.signatures ?: currentInfo?.let(::signatures)
        val currentVersion = current?.versionCode ?: currentInfo?.let(ExtensionDiscovery::versionCode)
        if (currentSignatures != null && currentVersion != null) {
            if (!signatures.containsAll(currentSignatures)) {
                throw HostException("untrusted", "the update is not signed like the installed ${info.packageName}")
            }
            if (versionCode(info) < currentVersion) {
                throw HostException("downgrade", "the installed version of ${info.packageName} is newer")
            }
        }
        // Checked before the copy, so a refused APK never reaches the private folder. Its classes are loaded only
        // from there: Android 14 refuses dex files that are writable.
        val trustedHere = trusted + trust.trustedExtensions()
        check(info, allowed) {
            ExtensionSupport.isTrusted(info.packageName, versionCode(info), signatures, signingKeys + trust.signingKeys(), trustedHere)
        }
        // Trusted for this install by the caller's `pkg:versionCode:signature`: remembered as native's Trust is.
        val entry = "${info.packageName}:${versionCode(info)}:${signatures.last()}"
        if (entry in trusted) trust.trust(info.packageName, versionCode(info), signatures.last())

        // Native `installApk`: the update of an extension installed as its own app goes through Android's installer.
        val installedApp = packages.installedPackage(info.packageName)?.takeIf(ExtensionDiscovery::isExtension)
        val hasPrivateCopy = ExtensionDiscovery.privateFile(extsDir, info.packageName).exists()
        val choice = InstallerChoice.of(args.stringOrNull("installer"), packages.installedPackage("com.miui.packageinstaller") != null)
        if (InstallRoutes.of(installedApp != null, hasPrivateCopy, choice) == InstallRoute.SYSTEM_INSTALLER) {
            return handToSystem(tmp, info, current, if (choice == InstallerChoice.LEGACY) legacyInstaller else systemInstaller)
        }

        extsDir.mkdirs()
        val target = ExtensionDiscovery.privateFile(extsDir, info.packageName)
        val staged = File(extsDir, "${target.name}.part")
        try {
            tmp.copyTo(staged, overwrite = true)
            staged.setReadOnly()
            if (!staged.renameTo(target)) throw IOException("cannot replace ${target.name}")
        } finally {
            staged.delete()
        }
        // The copy that wins now (a newer shared one would still win, as native).
        val candidate = ExtensionDiscovery.discoverOne(packages, extsDir, info.packageName)
            ?: throw HostException("malformed", "${info.packageName} is not an extension")
        val ext = if (!candidate.isShared) {
            load(File(candidate.apkPath), candidate.info, allowed, isShared = false) { true }
        } else {
            when (val outcome = loadCandidate(candidate, null)) {
                is LoadOutcome.Loaded -> outcome.extension
                is LoadOutcome.NotLoaded -> throw HostException(outcome.extension.reason, outcome.extension.message)
            }
        }
        inventory.put(LoadOutcome.Loaded(ext))
        event("installed", ext.pkgName)
        return ext
    }

    /**
     * Keeps the checked APK where Android's installer can read it and starts the install. The extension is not changed
     * here: the system's package broadcast reloads it once the update is installed, as native's receiver does. The
     * answer is the installed extension, marked `systemInstall`, so the caller knows an update is on its way.
     */
    private fun handToSystem(tmp: File, info: PackageInfo, current: LoadedExtension?, installer: SystemInstaller): LoadedExtension {
        val pkgName = info.packageName
        val staged = File(context.cacheDir, "yorin_extensions/system/$pkgName.apk")
        staged.parentFile?.mkdirs()
        tmp.copyTo(staged, overwrite = true)
        // The session installer copies the APK before it returns; the Legacy one reads the file from Android's screen,
        // so it is left in the cache (removed with the next one for the package).
        installer.install(staged, pkgName)
        if (installer !is LegacySystemInstaller) staged.delete()
        event("installing", pkgName)
        // A new install has no loaded extension yet: the answer carries what the APK is, and the package broadcast
        // loads it once Android has installed it.
        return (current ?: inventory.loaded(pkgName))?.withSystemInstall() ?: LoadedExtension(
            pkgName = pkgName,
            name = info.applicationInfo?.nonLocalizedLabel?.toString() ?: pkgName,
            versionName = info.versionName.orEmpty(),
            versionCode = versionCode(info),
            libVersion = 0.0,
            contentWarning = "SAFE",
            signatures = signatures(info),
            sources = emptyList(),
            systemInstall = true,
        )
    }

    /** Native ExtensionDetailsScreen `onClickAppInfo`. */
    override fun appInfo(pkgName: String): JsonElement {
        val intent = Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.fromParts("package", pkgName, null))
            .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        context.startActivity(intent)
        return JsonPrimitive(true)
    }

    /** Native `ExtensionInstaller.uninstallApk`: a shared extension goes through Android's own uninstall. */
    override fun uninstall(pkgName: String): JsonElement {
        start()
        if (packages.installedPackage(pkgName) != null) {
            @Suppress("DEPRECATION")
            val intent = Intent(Intent.ACTION_UNINSTALL_PACKAGE, Uri.parse("package:$pkgName"))
                .setFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            try {
                context.startActivity(intent)
            } catch (e: Exception) {
                // Native: "Couldn't remove X" when the uninstall prompt cannot open.
                throw HostException("removeFailed", "Android's uninstall screen could not open for $pkgName")
            }
            return JsonPrimitive("system")
        }
        // Native `ExtensionLoader.uninstallPrivateExtension`: a file that cannot be deleted is a failed removal, not a
        // silent one (the extension would come back at the next scan).
        val file = ExtensionDiscovery.privateFile(extsDir, pkgName)
        if (file.exists() && !file.delete()) throw HostException("removeFailed", "The file of $pkgName could not be deleted")
        if (!inventory.remove(pkgName)) throw HostException("notInstalled", "$pkgName is not installed")
        return JsonPrimitive(true)
    }

    override fun repo(url: String): JsonElement {
        val (store, extensions) = try {
            runBlocking { RepoResolver.resolve(HostServices.json, ProtoBuf, url, ::get) }
        } catch (e: RepoRedirects.FetchException) {
            throw HostException(e.code, e.message ?: e.code)
        } catch (e: IllegalArgumentException) {
            throw HostException("badRepository", e.message ?: "not an extension repository")
        } catch (e: java.io.IOException) {
            throw HostException("network", e.message ?: e.javaClass.simpleName)
        }
        // Native keeps the store's key in its database; a repository's key makes its extensions trusted.
        if (trust.learn(url, store.signingKey)) reloadAll("trust")
        return RepoJson.repository(store, extensions)
    }

    private class Checked(
        val family: ExtensionFamily,
        val name: String,
        val sourceClass: String,
        val libVersion: Double,
        val contentWarning: String,
    )

    /**
     * Native `ExtensionLoader.loadExtensionCatching`: a package that fails a check or does not load is kept as
     * [NotLoadedExtension]. One whose APK is unchanged and still passes keeps its [previous] sources.
     */
    private fun loadCandidate(candidate: ExtensionCandidate, previous: LoadedExtension?): LoadOutcome {
        val info = candidate.info
        val isTrusted = { trust.isTrusted(info.packageName, versionCode(info), signatures(info), candidate.isShared) }
        return try {
            if (previous != null &&
                previous.versionCode == candidate.versionCode &&
                previous.isShared == candidate.isShared &&
                previous.apkPath == candidate.apkPath
            ) {
                check(info, allowedWarnings, isTrusted)
                LoadOutcome.Loaded(previous)
            } else {
                LoadOutcome.Loaded(load(File(candidate.apkPath), info, allowedWarnings, candidate.isShared, isTrusted))
            }
        } catch (e: Throwable) {
            val reason = (e as? HostException)?.code ?: "failed"
            val message = describe(e)
            log("warn", "${info.packageName} (${if (candidate.isShared) "shared" else "private"}) was not loaded: $message")
            LoadOutcome.NotLoaded(
                NotLoadedExtension(
                    pkgName = info.packageName,
                    name = label(info),
                    versionName = info.versionName.orEmpty(),
                    versionCode = versionCode(info),
                    family = (ExtensionDiscovery.family(info) ?: ExtensionFamily.MANGA).code,
                    isShared = candidate.isShared,
                    reason = reason,
                    message = message,
                    signatures = signatures(info),
                ),
            )
        }
    }

    /** The extension's name as native shows it (`tachiyomix.name`, else the label without "Tachiyomi: "). */
    private fun label(info: PackageInfo): String {
        val keys = (ExtensionDiscovery.family(info) ?: ExtensionFamily.MANGA).keys
        val appInfo = info.applicationInfo ?: return info.packageName
        return appInfo.metaData?.getString(keys.name)
            ?: runCatching { context.packageManager.getApplicationLabel(appInfo).toString().removePrefix(keys.labelPrefix) }.getOrNull()
            ?: info.packageName
    }

    private fun load(
        file: File,
        info: PackageInfo,
        allowedContentWarnings: Set<ContentWarning>?,
        isShared: Boolean,
        isTrusted: () -> Boolean,
    ): LoadedExtension {
        val checked = check(info, allowedContentWarnings, isTrusted)
        val loader = extensionClassLoader(file.absolutePath, javaClass.classLoader!!)
        val anime = checked.family == ExtensionFamily.ANIME
        // Throwable: a source built against API this app lacks fails with a LinkageError.
        val sources = try {
            if (anime) emptyList() else SourceClasses.instantiate(info.packageName, checked.sourceClass, loader)
        } catch (e: Throwable) {
            throw HostException("failed", "cannot load ${info.packageName}: ${describe(e)}")
        }
        val animeSources = try {
            if (anime) SourceClasses.instantiateAnime(info.packageName, checked.sourceClass, loader) else emptyList()
        } catch (e: Throwable) {
            throw HostException("failed", "cannot load ${info.packageName}: ${describe(e)}")
        }
        return LoadedExtension(
            pkgName = info.packageName,
            name = checked.name,
            versionName = info.versionName.orEmpty(),
            versionCode = versionCode(info),
            libVersion = checked.libVersion,
            contentWarning = checked.contentWarning,
            signatures = signatures(info),
            sources = sources,
            family = checked.family.code,
            animeSources = animeSources,
            isShared = isShared,
            apkPath = file.absolutePath,
        )
    }

    /** Mihon's checks before any class is loaded ([ExtensionSupport.check]); throws the refusal's reason code. */
    private fun check(info: PackageInfo, allowedContentWarnings: Set<ContentWarning>?, trust: () -> Boolean): Checked {
        val appInfo = info.applicationInfo ?: throw HostException("malformed", "${info.packageName} has no application")
        val features = info.reqFeatures.orEmpty().mapNotNull { it.name }
        val family = ExtensionFamily.ofFeatures(features)
            ?: throw HostException("malformed", "${info.packageName} is not a Mihon or Aniyomi extension")
        val keys = family.keys
        val meta = appInfo.metaData
        val metadata = meta?.let {
            ExtensionSupport.Metadata(
                // Aniyomi reads its lib as an int.
                extensionLib = if (family == ExtensionFamily.ANIME) {
                    it.getInt(keys.extensionLib).toFloat()
                } else {
                    it.getFloat(keys.extensionLib)
                },
                sourceClass = it.getString(keys.sourceClass),
                nsfw = it.getInt(keys.nsfw),
                contentWarning = it.takeIf { m -> m.containsKey(keys.contentWarning) }?.getInt(keys.contentWarning),
            )
        }
        val signatures = signatures(info)
        val verdict = ExtensionSupport.check(metadata, info.versionName, signatures, trust, allowedContentWarnings, family)
        if (!verdict.supported) {
            val detail = when (verdict.reason) {
                ExtensionSupport.Reason.UnsupportedLibVersion ->
                    "extension lib ${verdict.libVersion}; supported: ${ExtensionSupport.supportedLibVersions(family).joinToString()}"
                ExtensionSupport.Reason.Untrusted -> "signer ${signatures.last()} is not trusted"
                else -> verdict.reason.code
            }
            throw HostException(verdict.reason.code, detail)
        }
        val name = meta?.getString(keys.name)
            ?: context.packageManager.getApplicationLabel(appInfo).toString().removePrefix(keys.labelPrefix)
        return Checked(family, name, metadata!!.sourceClass!!, verdict.libVersion ?: 0.0, verdict.contentWarning.name)
    }

    private fun packageInfo(file: File): PackageInfo =
        packages.archivePackage(file.absolutePath) ?: throw HostException("malformed", "${file.name} is not an APK")

    /** One request without redirects; [RepoRedirects] follows them (at most 5, never https to http). */
    private val noRedirects: OkHttpClient by lazy {
        network.client.newBuilder().followRedirects(false).followSslRedirects(false).build()
    }

    private suspend fun get(url: String): RepoRedirects.Answer {
        val request = Request.Builder().url(url).header("User-Agent", network.defaultUserAgentProvider()).build()
        return noRedirects.newCall(request).execute().use {
            RepoRedirects.Answer(it.code, it.header("Location"), it.body.bytes())
        }
    }

    private fun fetch(url: String): ByteArray = try {
        runBlocking { RepoRedirects.fetch(url, ::get) }
    } catch (e: RepoRedirects.FetchException) {
        throw HostException(e.code, e.message ?: e.code)
    }

    private fun event(stage: String, pkgName: String?) = events(
        buildJsonObject {
            put("type", "install")
            put("stage", stage)
            put("pkgName", pkgName)
        },
    )

    /** The installed extensions changed without a call from the app: it lists them again. */
    private fun changed(change: String, pkgName: String?) = events(
        buildJsonObject {
            put("type", "extensions")
            put("change", change)
            put("pkgName", pkgName)
        },
    )

    private fun log(level: String, message: String) {
        val priority = when (level) {
            "error" -> android.util.Log.ERROR
            "warn" -> android.util.Log.WARN
            else -> android.util.Log.INFO
        }
        android.util.Log.println(priority, "YorinExtensions", message)
        logEvent(level, message)
    }

    private fun logEvent(level: String, message: String) = events(
        buildJsonObject {
            put("type", "log")
            put("level", level)
            put("message", message)
        },
    )

    private fun describe(e: Throwable): String {
        var t = e
        while ((t is java.lang.reflect.InvocationTargetException || t is ExceptionInInitializerError) && t.cause != null) {
            t = t.cause!!
        }
        if (t is HostException) return t.message.orEmpty()
        val at = t.stackTrace.firstOrNull()?.let { " at ${it.className}.${it.methodName}" }.orEmpty()
        return "${t.javaClass.simpleName}: ${t.message}$at"
    }

    private companion object {
        fun versionCode(info: PackageInfo): Long = ExtensionDiscovery.versionCode(info)

        /** SHA-256 of each signing certificate, as Mihon's `ExtensionLoader.getSignatures`. */
        fun signatures(info: PackageInfo): List<String> {
            val certificates = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                val signing = info.signingInfo
                when {
                    signing == null -> null
                    signing.hasMultipleSigners() -> signing.apkContentsSigners
                    else -> signing.signingCertificateHistory
                }
            } else {
                @Suppress("DEPRECATION")
                info.signatures
            }
            return certificates.orEmpty().map { sig ->
                MessageDigest.getInstance("SHA-256").digest(sig.toByteArray()).joinToString("") { "%02x".format(it) }
            }
        }
    }
}
