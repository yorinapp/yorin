package mihon.feature.media.aniyomi

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import androidx.core.content.ContextCompat
import androidx.core.content.pm.PackageInfoCompat
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.domain.extension.interactor.TrustExtension
import eu.kanade.domain.source.service.SourcePreferences
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.InstallStep
import eu.kanade.tachiyomi.network.NetworkHelper
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.transformWhile
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import mihon.app.LaunchGate
import mihon.core.metro.AppCoroutineScope
import mihon.feature.media.runtime.InstalledMediaSource
import mihon.feature.media.runtime.MediaRepoEntry
import mihon.feature.media.runtime.MediaRepoFormat
import mihon.feature.media.runtime.OkHttpMediaRepoFetcher
import shiori.domain.media.model.MediaSourceRepo
import shiori.domain.media.repository.MediaSourceRepoRepository
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR

/**
 * Aniyomi anime extensions: the repositories (stored with the media repositories, kind `aniyomi`, with their signing
 * key), the apks they offer, and the installed ones as media sources. An apk loads when it's signed with a key of an
 * added repository or the user trusted it, like manga extensions.
 */
@Inject
@SingleIn(AppScope::class)
class AniyomiExtensionManager(
    private val context: Context,
    @AppCoroutineScope private val scope: CoroutineScope,
    private val repos: MediaSourceRepoRepository,
    private val extensionManager: ExtensionManager,
    private val trustExtension: TrustExtension,
    private val sourcePreferences: SourcePreferences,
    network: NetworkHelper,
) {
    data class Broken(val pkgName: String, val name: String, val reason: String)

    private val reader = AniyomiStoreReader(OkHttpMediaRepoFetcher(network.client)::fetch)
    private val loadMutex = Mutex()
    private val loaded = CompletableDeferred<Unit>()

    private val installedMap = MutableStateFlow<Map<String, AniyomiExtension.Installed>>(emptyMap())
    private val untrustedMap = MutableStateFlow<Map<String, AniyomiExtension.Untrusted>>(emptyMap())
    private val brokenMap = MutableStateFlow<Map<String, Broken>>(emptyMap())
    private val availableMap = MutableStateFlow<Map<String, List<AniyomiExtension.Available>>>(emptyMap())
    private val steps = MutableStateFlow<Map<String, InstallStep>>(emptyMap())

    val installed: StateFlow<Map<String, AniyomiExtension.Installed>> = installedMap.asStateFlow()
    val untrusted: StateFlow<Map<String, AniyomiExtension.Untrusted>> = untrustedMap.asStateFlow()
    val broken: StateFlow<Map<String, Broken>> = brokenMap.asStateFlow()

    /** Repository index URL → its extensions, from the last read. */
    val available: StateFlow<Map<String, List<AniyomiExtension.Available>>> = availableMap.asStateFlow()

    /** Package → the step of its running install. */
    val installSteps: StateFlow<Map<String, InstallStep>> = steps.asStateFlow()

    /** Every source of every loaded extension, as media sources keyed by the extension's own source id. */
    val sources: StateFlow<Map<Long, InstalledMediaSource>> = combine(installedMap, availableMap) { installed, all ->
        val listings = all.values.flatten().associateBy { it.pkgName }
        installed.values.flatMap { extension ->
            val listing = listings[extension.pkgName]
            extension.sources.map { source ->
                val host = AniyomiSourceHost(source, extension, ::rowTitle)
                source.id to InstalledMediaSource(entry(extension, listing, host), host, null, "")
            }
        }.toMap()
    }.stateIn(scope, SharingStarted.Eagerly, emptyMap())

    init {
        AniyomiTorrents.install(network.client)
        scope.launch(Dispatchers.IO) {
            // Scanning every installed package is not needed for the first screen
            LaunchGate.awaitIdle()
            loadAll()
            ContextCompat.registerReceiver(
                context,
                PackageReceiver(),
                packageFilter,
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
        }
    }

    suspend fun awaitLoaded() {
        if (!loaded.isCompleted) LaunchGate.demand()
        loaded.await()
    }

    fun source(sourceId: Long): AniyomiSourceHost? = sources.value[sourceId]?.host as? AniyomiSourceHost

    /** Reads the repository at [url] (or [data] already fetched from it). Throws when it isn't an Aniyomi index. */
    suspend fun read(url: String, data: ByteArray? = null): AniyomiStore = withContext(Dispatchers.IO) {
        val store = if (data != null) reader.read(url, data) else reader.read(url)
        availableMap.update { it + (store.indexUrl to store.extensions.orEmpty()) }
        store
    }

    fun forget(url: String) {
        availableMap.update { it - url }
        scope.launch(Dispatchers.IO) { loadAll() }
    }

    /** Re-reads [repo]; the signing key may have changed, so trust is decided again. */
    suspend fun refresh(repo: MediaSourceRepo): AniyomiStore {
        val store = read(repo.url)
        if (store.signingKey != repo.signingKey || store.name != repo.name) {
            repos.upsert(repo.copy(name = store.name, signingKey = store.signingKey))
            loadAll()
        }
        return store
    }

    /** A newly added repository's key may make untrusted apks trusted. */
    fun repositoriesChanged() {
        scope.launch(Dispatchers.IO) { loadAll() }
    }

    fun install(extension: AniyomiExtension.Available) {
        scope.launch { installNow(extension) }
    }

    /** Installs [extension] and returns the step it ended on; [InstallStep.Installed] when it worked. */
    suspend fun installNow(extension: AniyomiExtension.Available): InstallStep =
        // Runs in the app scope so leaving the page that asked doesn't cancel the download mid-install
        scope.async { runInstall(extension) }.await()

    private suspend fun runInstall(extension: AniyomiExtension.Available): InstallStep {
        var last: InstallStep = InstallStep.Idle
        try {
            extensionManager.installAnimeExtension(
                pkgName = extension.pkgName,
                apkUrl = extension.apkUrl,
                storeName = extension.storeName,
                signingKeys = setOf(extension.signingKey),
            ).transformWhile { step ->
                emit(step)
                !step.isCompleted()
            }.collect { step ->
                last = step
                steps.update { it + (extension.pkgName to step) }
                if (step.isCompleted()) {
                    steps.update { it - extension.pkgName }
                    // The package broadcast reloads it too; this covers installers that don't send one to us
                    if (step == InstallStep.Installed) reload(extension.pkgName)
                }
            }
        } finally {
            steps.update { it - extension.pkgName }
        }
        return last
    }

    fun uninstall(pkgName: String) = extensionManager.uninstallPackage(pkgName)

    fun trust(extension: AniyomiExtension.Untrusted) {
        trustExtension.trust(extension.pkgName, extension.versionCode, extension.signatureHash)
        scope.launch(Dispatchers.IO) { reload(extension.pkgName) }
    }

    /** Trusts the untrusted extension installed as [pkgName] (as its Trust button does); false when there is none. */
    fun trust(pkgName: String): Boolean {
        val extension = untrustedMap.value[pkgName] ?: return false
        trust(extension)
        return true
    }

    private suspend fun trustedKeys(): Set<String> =
        repos.getAll().filter { it.kind == MediaRepoFormat.ANIYOMI.kind }.mapNotNullTo(HashSet()) { it.signingKey }

    private suspend fun loadAll() = loadMutex.withLock {
        val keys = trustedKeys()
        val results = AniyomiExtensionLoader.installedPackages(context).map { info ->
            AniyomiExtensionLoader.load(context, info) { pkg, signatures -> isTrusted(pkg, signatures, keys) }
        }
        apply(results, replaceAll = true)
        loaded.complete(Unit)
    }

    private suspend fun reload(pkgName: String) = loadMutex.withLock {
        val keys = trustedKeys()
        val info = AniyomiExtensionLoader.packageInfo(context, pkgName)
        if (info == null) {
            remove(pkgName)
            return@withLock
        }
        apply(listOf(AniyomiExtensionLoader.load(context, info) { pkg, sigs -> isTrusted(pkg, sigs, keys) }), false)
    }

    private fun isTrusted(info: android.content.pm.PackageInfo, signatures: List<String>, keys: Set<String>): Boolean {
        val key = "${info.packageName}:${PackageInfoCompat.getLongVersionCode(info)}:${signatures.last()}"
        return signatures.any { it in keys } || key in sourcePreferences.trustedExtensions.get()
    }

    private fun apply(results: List<AniyomiLoadResult>, replaceAll: Boolean) {
        val installed = if (replaceAll) mutableMapOf() else installedMap.value.toMutableMap()
        val untrusted = if (replaceAll) mutableMapOf() else untrustedMap.value.toMutableMap()
        val broken = if (replaceAll) mutableMapOf() else brokenMap.value.toMutableMap()
        results.forEach { result ->
            val pkg = when (result) {
                is AniyomiLoadResult.Success -> result.extension.pkgName
                is AniyomiLoadResult.Untrusted -> result.extension.pkgName
                is AniyomiLoadResult.Failed -> result.pkgName
            }
            installed -= pkg
            untrusted -= pkg
            broken -= pkg
            when (result) {
                is AniyomiLoadResult.Success -> installed[pkg] = result.extension
                is AniyomiLoadResult.Untrusted -> untrusted[pkg] = result.extension
                is AniyomiLoadResult.Failed -> broken[pkg] = Broken(pkg, result.name, result.reason)
            }
        }
        installedMap.value = installed
        untrustedMap.value = untrusted
        brokenMap.value = broken
    }

    private fun remove(pkgName: String) {
        installedMap.update { it - pkgName }
        untrustedMap.update { it - pkgName }
        brokenMap.update { it - pkgName }
    }

    private fun rowTitle(row: String): String =
        context.stringResource(if (row == AniyomiSourceHost.ROW_LATEST) MR.strings.latest else MR.strings.popular)

    private inner class PackageReceiver : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent?) {
            val pkgName = intent?.data?.encodedSchemeSpecificPart ?: return
            if (intent.action == Intent.ACTION_PACKAGE_REMOVED &&
                intent.getBooleanExtra(Intent.EXTRA_REPLACING, false)
            ) {
                return
            }
            scope.launch(Dispatchers.IO) { reload(pkgName) }
        }
    }

    private val packageFilter = IntentFilter().apply {
        addAction(Intent.ACTION_PACKAGE_ADDED)
        addAction(Intent.ACTION_PACKAGE_REPLACED)
        addAction(Intent.ACTION_PACKAGE_REMOVED)
        addDataScheme("package")
    }

    companion object {
        /** A loaded extension source as a media repository entry, so the media screens can list it. */
        fun entry(
            extension: AniyomiExtension.Installed,
            listing: AniyomiExtension.Available?,
            host: AniyomiSourceHost,
        ): MediaRepoEntry = MediaRepoEntry(
            repoUrl = listing?.storeUrl ?: "aniyomi:${extension.pkgName}",
            key = extension.pkgName,
            name = host.source.name,
            lang = host.source.lang,
            type = listOf("anime"),
            version = extension.versionName,
            versionCode = extension.versionCode.toInt(),
            scriptUrl = listing?.apkUrl.orEmpty(),
            iconUrl = listing?.iconUrl,
            baseUrl = host.description.info.baseUrl,
            nsfw = extension.isNsfw,
            hasSettings = host.isConfigurable,
            pkg = extension.pkgName,
            format = MediaRepoFormat.ANIYOMI,
            id = host.id,
        )
    }
}
