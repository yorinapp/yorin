package mihon.feature.media.cloudstream

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import android.widget.Toast
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.InstallStep
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.CoroutineStart
import kotlinx.coroutines.Deferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import logcat.LogPriority
import mihon.core.common.extensions.readAtMost
import mihon.feature.media.stremio.StremioAddonManager
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.core.common.preference.PreferenceStore
import tachiyomi.core.common.util.system.logcat
import tachiyomi.i18n.MR
import java.io.File

/** Where the add-on's own install stands. */
enum class CompanionInstall { IDLE, DOWNLOADING, INSTALLING, FAILED }

/** What one extension is doing in its repository's page. */
sealed interface ExtensionStep {
    data object Working : ExtensionStep
    data class Failed(val message: String) : ExtensionStep
}

data class CloudStreamState(
    /** The add-on is installed on this device. */
    val installed: Boolean = false,
    /** It answered the last handshake. */
    val connected: Boolean = false,
    /** What the add-on said last (kept while it is away), with the repositories added here. */
    val repos: List<CloudStreamRepo> = emptyList(),
    val companion: CompanionInstall = CompanionInstall.IDLE,
    /** Why the last add-on install failed, while [companion] is [CompanionInstall.FAILED]. */
    val failure: CompanionFailure? = null,
    /** By `<repo url>#<internalName>`. */
    val steps: Map<String, ExtensionStep> = emptyMap(),
    val loaded: Boolean = false,
    /** The installed add-on's version code (null when it isn't installed) and name. */
    val versionCode: Long? = null,
    val versionName: String = "",
    /** The version code Yorin needs. */
    val requiredVersionCode: Long = CloudStreamContract.MIN_ADDON_VERSION_CODE,
    /** The add-on's download size in bytes, once known. */
    val addonBytes: Long? = null,
) {
    /** The installed add-on is older than Yorin needs: every CloudStream entry point asks for the update first. */
    val updateRequired: Boolean get() = CloudStreamRequirement.updateRequired(versionCode, requiredVersionCode)

    /** Extensions of repositories added here that can't run without the add-on. */
    val paused: Int get() = if (installed && connected) 0 else repos.sumOf { it.installedCount }
}

fun stepKey(repoUrl: String, internalName: String) = "$repoUrl#$internalName"

/**
 * Yorin's side of the CloudStream add-on (docs/cloudstream-companion.md): finds it, installs it, keeps the
 * repositories added here and the add-ons of its extensions in step, and holds a bind to its service while the app is
 * in use so its server stays up. The repository URLs live in [directory]; the add-on keeps the `.cs3` files.
 */
class CloudStreamCompanion(
    private val context: Context,
    private val client: OkHttpClient,
    private val addons: StremioAddonManager,
    private val extensions: ExtensionManager,
    private val scope: CoroutineScope,
    private val directory: File,
    private val nightly: Boolean,
    preferences: PreferenceStore,
) {
    private val remoteCode = preferences.getLong("cloudstream_addon_remote_code", 0)
    private val remoteFetchedAt = preferences.getLong("cloudstream_addon_remote_fetched_at", 0)
    private val awaitingUpdate = preferences.getBoolean("cloudstream_addon_awaiting_update", false)
    private var fetchedThisRun = false

    private val packageName = CloudStreamContract.packageName(nightly)
    private val mutex = Mutex()

    /** Guards the saved list only, so adding and removing a repository never wait for the add-on. */
    private val store = Mutex()

    /** Repositories and extensions (`url#internalName`) removed here that the add-on may still have. */
    private val removedRepos = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val removedExtensions = java.util.concurrent.ConcurrentHashMap.newKeySet<String>()
    private val flow = MutableStateFlow(CloudStreamState())
    private val file = File(directory, "repos.json")
    private var connection: ServiceConnection? = null
    private var releaseJob: Job? = null
    private var leases = 0
    private var started = false

    val state: StateFlow<CloudStreamState> = flow.asStateFlow()

    private val bridge = CloudStreamBridge(
        client = client,
        handshakes = { withContext(Dispatchers.IO) { readHandshake() } },
        onHandshake = { runCatching { syncAddons() } },
    )

    private val packages = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (intent.data?.schemeSpecificPart != packageName) return
            scope.launch(Dispatchers.IO) {
                refreshInstalled()
                reconcile()
            }
        }
    }

    /** The app came to the front: look for the add-on, reconcile, and keep it bound. */
    suspend fun onForeground() {
        if (!started) {
            started = true
            val filter = IntentFilter().apply {
                addAction(Intent.ACTION_PACKAGE_ADDED)
                addAction(Intent.ACTION_PACKAGE_REMOVED)
                addAction(Intent.ACTION_PACKAGE_REPLACED)
                addDataScheme("package")
            }
            context.registerReceiver(packages, filter)
        }
        releaseJob?.cancel()
        refreshInstalled()
        bindIfWanted()
        reconcile()
        val before = flow.value.requiredVersionCode
        refreshRequirement()
        refreshInstalled()
        if (flow.value.requiredVersionCode != before) reconcile()
        if (!flow.value.installed) refreshAddonSize()
    }

    /** The add-on's download size, from the file's headers, so the install button can say what it will download. */
    private suspend fun refreshAddonSize() {
        if (flow.value.addonBytes != null) return
        val bytes = withContext(Dispatchers.IO) {
            try {
                client.newCall(Request.Builder().url(CloudStreamContract.apkUrl(nightly)).head().build()).await()
                    .use { response ->
                        if (response.isSuccessful) response.header("Content-Length")?.toLongOrNull() else null
                    }
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                null
            }
        }
        flow.update { it.copy(addonBytes = bytes) }
    }

    /** The app went to the background: the bind is let go after a while, so a short switch away keeps the server. */
    fun onBackground() {
        releaseJob?.cancel()
        releaseJob = scope.launch {
            delay(RELEASE_AFTER_MS)
            unbind()
        }
    }

    /** Holds the add-on's server up until [release]: for media from it that is open, outside the foreground. */
    fun acquire() {
        synchronized(this) { leases++ }
        scope.launch(Dispatchers.Main) { bindIfWanted() }
    }

    fun release() {
        val none = synchronized(this) { --leases <= 0 }
        if (none && releaseJob?.isActive != true) scope.launch(Dispatchers.Main) { unbind() }
    }

    // Detection and install

    private fun refreshInstalled() {
        val info = try {
            context.packageManager.getPackageInfo(packageName, 0)
        } catch (_: PackageManager.NameNotFoundException) {
            null
        }
        val present = info != null
        val code = info?.let {
            if (Build.VERSION.SDK_INT >=
                Build.VERSION_CODES.P
            ) {
                it.longVersionCode
            } else {
                @Suppress("DEPRECATION")
                it.versionCode.toLong()
            }
        }
        val required = CloudStreamRequirement.required(nightly, remoteCode.get().takeIf { it > 0 })
        val outdated = CloudStreamRequirement.updateRequired(code, required)
        val name = info?.versionName.orEmpty()
        flow.update {
            it.copy(
                installed = present,
                connected = it.connected && present && !outdated,
                versionCode = code,
                versionName = name,
                requiredVersionCode = required,
            )
        }
        if (outdated) {
            awaitingUpdate.set(true)
        } else if (present && awaitingUpdate.get()) {
            awaitingUpdate.set(false)
            scope.launch(Dispatchers.Main) {
                Toast.makeText(
                    context,
                    context.stringResource(MR.strings.cs_update_done, name),
                    Toast.LENGTH_LONG,
                ).show()
            }
        }
    }

    /** Reads the release manifest's add-on version code at most once per app start and every six hours. */
    private suspend fun refreshRequirement() {
        if (nightly) return
        val now = System.currentTimeMillis()
        if (!CloudStreamRequirement.shouldFetch(now, remoteFetchedAt.get(), fetchedThisRun)) return
        fetchedThisRun = true
        val body = fetchText(CloudStreamContract.MANIFEST_URL) ?: return
        remoteFetchedAt.set(now)
        // A manifest without the field resets to the hardcoded minimum
        remoteCode.set(CloudStreamRequirement.parseManifest(body) ?: 0)
    }

    private fun readHandshake(): Handshake? = try {
        context.contentResolver.query(
            android.net.Uri.parse(CloudStreamContract.handshakeUri(nightly)),
            null,
            null,
            null,
            null,
        )?.use { cursor ->
            if (!cursor.moveToFirst()) return null
            Handshake(
                port = cursor.getInt(cursor.getColumnIndexOrThrow("port")),
                token = cursor.getString(cursor.getColumnIndexOrThrow("token")),
                apiVersion = cursor.getInt(cursor.getColumnIndexOrThrow("apiVersion")),
                versionName = cursor.getString(cursor.getColumnIndexOrThrow("versionName")).orEmpty(),
            )
        }
    } catch (e: Exception) {
        logcat(LogPriority.INFO, e) { "No handshake from the CloudStream add-on" }
        null
    }

    /** Yorin's own signing certificates, from the running app. */
    internal fun ownSigningKeys(): Set<String> {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        val info = context.packageManager.getPackageInfo(context.packageName, flags)
        return ExtensionLoader.getAllSignatures(info).toSet()
    }

    /**
     * Downloads the add-on, checks it is signed with Yorin's own key and hands it to Android's installer like an
     * extension. Returns whether it ended installed; the repositories waiting are added then.
     */
    suspend fun installCompanion(): Boolean {
        // Runs in the app's scope, so a sheet leaving the screen never cancels it; a second caller joins the run
        val run = synchronized(installLock) {
            installRun ?: scope.async(Dispatchers.IO, start = CoroutineStart.LAZY) { runInstall() }.also { job ->
                installRun = job
                job.invokeOnCompletion { synchronized(installLock) { if (installRun === job) installRun = null } }
                job.start()
            }
        }
        return run.await()
    }

    private val installLock = Any()
    private var installRun: Deferred<Boolean>? = null

    /** The signing certificates of the installed add-on; null when it isn't installed. */
    private fun installedAddonKeys(): Set<String>? = try {
        val flags = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
            PackageManager.GET_SIGNING_CERTIFICATES
        } else {
            @Suppress("DEPRECATION")
            PackageManager.GET_SIGNATURES
        }
        ExtensionLoader.getAllSignatures(context.packageManager.getPackageInfo(packageName, flags)).toSet()
    } catch (_: PackageManager.NameNotFoundException) {
        null
    }

    private suspend fun runInstall(): Boolean {
        var cancelled = false
        try {
            return doInstall()
        } catch (e: CancellationException) {
            cancelled = true
            throw e
        } finally {
            failureOfStuckInstall(flow.value.companion, cancelled)?.let { failure ->
                logcat(LogPriority.WARN) { "The CloudStream add-on install ended while still busy: $failure" }
                flow.update { it.copy(companion = CompanionInstall.FAILED, failure = failure) }
            }
        }
    }

    private suspend fun doInstall(): Boolean {
        val wasInstalled = flow.value.installed
        flow.update { it.copy(companion = CompanionInstall.DOWNLOADING, failure = null) }
        var last: InstallStep = InstallStep.Idle
        val downloadId = packageName.hashCode().toLong()
        InstallFailures.take(downloadId)
        try {
            val own = ownSigningKeys()
            if (isForeignAddon(installedAddonKeys(), own)) {
                throw CompanionFailureException(
                    CompanionFailure.OLD_ADDON_CONFLICT,
                    "The installed add-on is signed with another key",
                )
            }
            last = extensions.installAnimeExtension(
                pkgName = packageName,
                apkUrl = CloudStreamContract.apkUrl(nightly),
                storeName = "Yorin",
                signingKeys = own,
            ).awaitCompanionInstall(DOWNLOAD_TIMEOUT_MS) { stage -> flow.update { it.copy(companion = stage) } }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.WARN, e) { "Installing the CloudStream add-on" }
            InstallFailures.note(downloadId, failureOf(e))
            last = InstallStep.Error
        }
        refreshInstalled()
        val ok = CloudStreamRequirement.installSucceeded(
            wasInstalled = wasInstalled,
            installedNow = flow.value.installed,
            finishedInstalled = last == InstallStep.Installed,
            versionCode = flow.value.versionCode,
            requiredVersionCode = flow.value.requiredVersionCode,
        )
        val failure = if (ok) {
            null
        } else {
            resolveFailure(
                recorded = InstallFailures.take(downloadId),
                closedByUser = last == InstallStep.Idle,
                canInstall = Build.VERSION.SDK_INT < Build.VERSION_CODES.O ||
                    context.packageManager.canRequestPackageInstalls(),
            )
        }
        flow.update {
            it.copy(companion = if (ok) CompanionInstall.IDLE else CompanionInstall.FAILED, failure = failure)
        }
        if (ok) {
            bindIfWanted()
            reconcile()
        }
        return ok
    }

    // Keep-alive

    private suspend fun bindIfWanted() = withContext(Dispatchers.Main) {
        if (connection != null || !flow.value.installed) return@withContext
        val link = object : ServiceConnection {
            override fun onServiceConnected(name: android.content.ComponentName?, service: IBinder?) = Unit
            override fun onServiceDisconnected(name: android.content.ComponentName?) = Unit
        }
        val intent = Intent(CloudStreamContract.SERVICE_ACTION).setPackage(packageName)
        val bound = try {
            context.bindService(intent, link, Context.BIND_AUTO_CREATE)
        } catch (e: SecurityException) {
            logcat(LogPriority.WARN, e) { "Binding the CloudStream add-on" }
            false
        }
        if (bound) connection = link else runCatching { context.unbindService(link) }
    }

    private suspend fun unbind() = withContext(Dispatchers.Main) {
        if (synchronized(this@CloudStreamCompanion) { leases > 0 }) return@withContext
        connection?.let { runCatching { context.unbindService(it) } }
        connection = null
    }

    // Repositories and extensions

    private fun load(): List<CloudStreamRepo> = runCatching {
        json.decodeFromString(Stored.serializer(), file.readText()).repos
    }.getOrDefault(emptyList())

    private fun save(repos: List<CloudStreamRepo>) {
        directory.mkdirs()
        file.writeText(json.encodeToString(Stored.serializer(), Stored(repos)))
    }

    /**
     * Makes the add-on's repositories the ones added here (adding what it lacks, taking what it has), refreshes the
     * extension lists and the add-ons. Without the add-on the saved lists stay and the add-ons pause.
     */
    suspend fun reconcile() = mutex.withLock {
        val saved = store.withLock { load().filterNot { it.url in removedRepos } }
        if (!flow.value.loaded) flow.update { it.copy(repos = saved) }
        if (!flow.value.installed || flow.value.updateRequired) {
            // Without the add-on, or with one that must be updated first, nothing is asked of it
            // The list shown follows what was saved, so a repository removed here leaves the page at once
            flow.update { it.copy(connected = false, loaded = true, repos = store.withLock { load() }) }
            addons.syncCloudStream(null)
            return@withLock
        }
        try {
            bridge.connect()
            var remote = bridge.repos()
            if (forgetRemoved(remote)) remote = bridge.repos()
            val have = remote.mapTo(HashSet()) { it.url }
            val missing = saved.filter { it.url !in have }
            for (repo in missing) {
                try {
                    bridge.addRepo(repo.url)
                } catch (e: BridgeException) {
                    logcat(LogPriority.INFO, e) { "The add-on did not take ${repo.url}" }
                }
            }
            if (missing.isNotEmpty()) remote = bridge.repos()
            val reinstall = CloudStreamAddonSync.toReinstall(saved, remote)
            for ((repoUrl, internalName) in reinstall) {
                try {
                    bridge.install(repoUrl, internalName)
                } catch (e: BridgeException) {
                    logcat(LogPriority.INFO, e) { "The add-on did not install $internalName again" }
                }
            }
            if (reinstall.isNotEmpty()) remote = bridge.repos()
            // Repositories only the add-on has are kept as added here
            val savedUrls = saved.mapTo(HashSet()) { it.url }
            val merged = (
                saved.map { s -> remote.firstOrNull { it.url == s.url } ?: s } +
                    remote.filter { it.url !in savedUrls }
                ).filterNot { it.url in removedRepos }
            store.withLock { save(merged) }
            flow.update { it.copy(connected = true, repos = merged, loaded = true) }
            addons.syncCloudStream(bridge.addons())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.INFO, e) { "The CloudStream add-on is not reachable" }
            flow.update { it.copy(connected = false, loaded = true, repos = saved) }
            addons.syncCloudStream(null)
        }
    }

    /**
     * Tells the add-on what was removed here while it couldn't be asked, best effort; true when it was told something.
     * What it no longer has is forgotten.
     */
    private suspend fun forgetRemoved(remote: List<CloudStreamRepo>): Boolean {
        val byUrl = remote.associateBy { it.url }
        removedRepos.retainAll { it in byUrl }
        removedExtensions.retainAll { key ->
            byUrl.values.any { repo ->
                repo.extensions.any { it.installed && stepKey(repo.url, it.internalName) == key }
            }
        }
        var told = false
        for (url in removedRepos.toList()) {
            told = runCatching { bridge.removeRepo(url) }.isSuccess || told
        }
        for (key in removedExtensions.toList()) {
            val name = key.substringAfterLast('#')
            told = runCatching { bridge.uninstall(name) }.isSuccess || told
        }
        return told
    }

    /** The repositories added here, as saved (for backups). */
    suspend fun savedRepositories(): List<CloudStreamRepo> = store.withLock { withContext(Dispatchers.IO) { load() } }

    /**
     * Saves [merge] of the saved list (a backup restore), then [reconcile]s at once: the add-on is given the
     * repositories and installs the extensions again (Bridge v1 `repos`, `addRepo`, `install`). Without the add-on, or
     * when it is unreachable, the saved list stays and the same reconcile runs when it appears or the app next comes
     * to the front.
     */
    suspend fun restoreRepositories(merge: (List<CloudStreamRepo>) -> List<CloudStreamRepo>) {
        mutex.withLock {
            withContext(Dispatchers.IO) {
                val repos = merge(load())
                save(repos)
                flow.update { it.copy(repos = repos) }
            }
        }
        refreshInstalled()
        reconcile()
    }

    private suspend fun syncAddons() {
        if (flow.value.updateRequired) return
        addons.syncCloudStream(bridge.addons())
    }

    /**
     * Adds the repository: remembered here at once; given to the add-on when it is installed (otherwise it waits for
     * the install). Throws what the add-on says when it refuses the link.
     */
    suspend fun addRepository(link: String) {
        val url = CloudStreamLinks.httpUrl(link) ?: throw IllegalArgumentException("Not a repository address")
        removedRepos.remove(url)
        store.withLock {
            val saved = load()
            if (saved.none { it.url == url }) {
                val name = url.toHttpUrlOrNull()?.host ?: url
                save(saved + CloudStreamRepo(url, name))
            }
            flow.update { it.copy(repos = load()) }
        }
        if (!flow.value.installed || flow.value.updateRequired) return
        try {
            bridge.connect()
            bridge.addRepo(url)
        } catch (e: BridgeException) {
            // The add-on says it is not a CloudStream repository: forget it again
            store.withLock { save(load().filterNot { it.url == url }) }
            reconcile()
            throw e
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.INFO, e) { "Adding a repository: the add-on is not reachable" }
        }
        reconcile()
    }

    /** What [link] is when it is a CloudStream repository, read over the network; null for anything else. */
    suspend fun readLink(link: String): CloudStreamRepoInfo? = CloudStreamLinks.read(link, ::fetchText)

    private suspend fun fetchText(url: String): String? = withContext(Dispatchers.IO) {
        try {
            client.newCall(Request.Builder().url(url).build()).await().use { response ->
                if (response.isSuccessful) response.body.byteStream().readAtMost(MAX_BODY).decodeToString() else null
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    /**
     * Remembers the repository, installs the add-on and gives it the repository; when the install doesn't happen the
     * repository is forgotten again. Returns whether the add-on ended installed.
     */
    suspend fun installAndAdd(link: String): Boolean {
        val url = CloudStreamLinks.httpUrl(link) ?: return false
        addRepository(url)
        if (installCompanion()) return true
        if (!flow.value.installed) removeRepository(url)
        return flow.value.installed
    }

    /**
     * Removes the repository from Yorin's list and storage at once, whether or not the add-on is installed or running.
     * The add-on is told afterwards, best effort and never waited on for long; when it can't be reached now, it is
     * told at the next reconcile.
     */
    suspend fun removeRepository(url: String) {
        removedRepos.add(url)
        store.withLock {
            withContext(Dispatchers.IO) { save(load().filterNot { it.url == url }) }
            flow.update { state -> state.copy(repos = state.repos.filterNot { it.url == url }) }
        }
        scope.launch {
            if (flow.value.installed && !flow.value.updateRequired) {
                val told = withTimeoutOrNull(TELL_TIMEOUT_MS) {
                    runCatching {
                        bridge.connect()
                        bridge.removeRepo(url)
                    }.isSuccess
                }
                if (told == true) removedRepos.remove(url)
            }
            reconcile()
        }
    }

    suspend fun install(repoUrl: String, internalName: String) = act(repoUrl, internalName) {
        bridge.install(repoUrl, internalName)
    }

    suspend fun update(repoUrl: String, internalName: String) = act(repoUrl, internalName) {
        bridge.update(repoUrl, internalName)
    }

    suspend fun updateAll(repoUrl: String) {
        flow.value.repos.firstOrNull { it.url == repoUrl }?.updates?.forEach { update(repoUrl, it.internalName) }
    }

    /**
     * Removes the extension. Without a running add-on it is marked as removed here at once (the add-on is told at the
     * next reconcile), so it never shows an error for an add-on that isn't there.
     */
    suspend fun uninstall(repoUrl: String, internalName: String) {
        // Saved as removed first: the reconcile that follows installs again what the saved list has installed
        // and the add-on lacks, so a stale saved copy would bring the extension straight back
        markRemovedSaved(repoUrl, internalName)
        if (flow.value.installed && flow.value.connected && !flow.value.updateRequired) {
            act(repoUrl, internalName) { bridge.uninstall(internalName) }
            return
        }
        removedExtensions.add(stepKey(repoUrl, internalName))
        scope.launch { reconcile() }
    }

    private suspend fun markRemovedSaved(repoUrl: String, internalName: String) {
        store.withLock {
            withContext(Dispatchers.IO) {
                val repos = load().map { repo ->
                    if (repo.url != repoUrl) {
                        repo
                    } else {
                        repo.copy(
                            extensions = repo.extensions.map {
                                if (it.internalName == internalName) it.copy(installedVersion = null) else it
                            },
                        )
                    }
                }
                save(repos)
                flow.update { it.copy(repos = repos) }
            }
        }
    }

    private suspend fun act(repoUrl: String, internalName: String, call: suspend () -> Unit) {
        if (flow.value.updateRequired) return
        val key = stepKey(repoUrl, internalName)
        flow.update { it.copy(steps = it.steps + (key to ExtensionStep.Working)) }
        try {
            call()
            flow.update { it.copy(steps = it.steps - key) }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            flow.update {
                it.copy(steps = it.steps + (key to ExtensionStep.Failed(e.message ?: e::class.java.simpleName)))
            }
        }
        reconcile()
    }

    fun dismissStep(repoUrl: String, internalName: String) =
        flow.update { it.copy(steps = it.steps - stepKey(repoUrl, internalName)) }

    /** The extension's own settings screen, in the add-on. */
    fun openSettings(internalName: String) {
        val intent = Intent(CloudStreamContract.SETTINGS_ACTION)
            .setPackage(packageName)
            .putExtra(CloudStreamContract.EXTRA_INTERNAL_NAME, internalName)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    /** Android's "Install unknown apps" page for Yorin. */
    fun openInstallSettings() {
        val intent = Intent(android.provider.Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES)
            .setData(android.net.Uri.parse("package:${context.packageName}"))
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        runCatching { context.startActivity(intent) }
    }

    /** The old add-on's uninstall prompt, or its app info when that can't open. */
    fun openAddonRemoval() {
        val uri = android.net.Uri.parse("package:$packageName")
        val delete = Intent(Intent.ACTION_DELETE, uri).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        if (runCatching { context.startActivity(delete) }.isFailure) {
            val info = Intent(android.provider.Settings.ACTION_APPLICATION_DETAILS_SETTINGS, uri)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            runCatching { context.startActivity(info) }
        }
    }

    @Serializable
    private data class Stored(val repos: List<CloudStreamRepo> = emptyList())

    private companion object {
        const val RELEASE_AFTER_MS = 30_000L

        /** How long removing a repository waits for the add-on to be told. */
        const val TELL_TIMEOUT_MS = 3_000L
        const val MAX_BODY = 4 * 1024 * 1024

        /** The download may take this long before the install shows an error and Retry. */
        const val DOWNLOAD_TIMEOUT_MS = 5 * 60 * 1000L
        val json = Json { ignoreUnknownKeys = true }
    }
}
