package mihon.feature.media.cloudstream

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.os.Build
import android.os.IBinder
import eu.kanade.tachiyomi.extension.ExtensionManager
import eu.kanade.tachiyomi.extension.model.InstallStep
import eu.kanade.tachiyomi.extension.util.ExtensionLoader
import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import logcat.LogPriority
import mihon.core.common.extensions.readAtMost
import mihon.feature.media.stremio.StremioAddonManager
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import okhttp3.Request
import tachiyomi.core.common.util.system.logcat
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
    /** By `<repo url>#<internalName>`. */
    val steps: Map<String, ExtensionStep> = emptyMap(),
    val loaded: Boolean = false,
) {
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
) {
    private val packageName = CloudStreamContract.packageName(nightly)
    private val mutex = Mutex()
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
        val present = try {
            context.packageManager.getPackageInfo(packageName, 0)
            true
        } catch (_: PackageManager.NameNotFoundException) {
            false
        }
        flow.update { it.copy(installed = present, connected = it.connected && present) }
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
        return ExtensionLoader.getSignatures(info).orEmpty().toSet()
    }

    /**
     * Downloads the add-on, checks it is signed with Yorin's own key and hands it to Android's installer like an
     * extension. Returns whether it ended installed; the repositories waiting are added then.
     */
    suspend fun installCompanion(): Boolean {
        if (flow.value.companion != CompanionInstall.IDLE && flow.value.companion != CompanionInstall.FAILED) {
            return false
        }
        flow.update { it.copy(companion = CompanionInstall.DOWNLOADING) }
        var last: InstallStep = InstallStep.Idle
        try {
            val own = ownSigningKeys()
            extensions.installAnimeExtension(
                pkgName = packageName,
                apkUrl = CloudStreamContract.apkUrl(nightly),
                storeName = "Yorin",
                signingKeys = own,
            ).collect { step ->
                last = step
                val stage = when (step) {
                    InstallStep.Installing -> CompanionInstall.INSTALLING
                    InstallStep.Pending, InstallStep.Downloading -> CompanionInstall.DOWNLOADING
                    else -> null
                }
                if (stage != null) flow.update { it.copy(companion = stage) }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.WARN, e) { "Installing the CloudStream add-on" }
            last = InstallStep.Error
        }
        refreshInstalled()
        val ok = last == InstallStep.Installed || flow.value.installed
        flow.update { it.copy(companion = if (ok) CompanionInstall.IDLE else CompanionInstall.FAILED) }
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
        val saved = load()
        if (!flow.value.loaded) flow.update { it.copy(repos = saved) }
        if (!flow.value.installed) {
            flow.update { it.copy(connected = false, loaded = true) }
            addons.syncCloudStream(null)
            return@withLock
        }
        try {
            bridge.connect()
            var remote = bridge.repos()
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
            val merged = saved.map { s -> remote.firstOrNull { it.url == s.url } ?: s } +
                remote.filter { it.url !in savedUrls }
            save(merged)
            flow.update { it.copy(connected = true, repos = merged, loaded = true) }
            addons.syncCloudStream(bridge.addons())
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            logcat(LogPriority.INFO, e) { "The CloudStream add-on is not reachable" }
            flow.update { it.copy(connected = false, loaded = true) }
            addons.syncCloudStream(null)
        }
    }

    /** The repositories added here, as saved (for backups). */
    suspend fun savedRepositories(): List<CloudStreamRepo> = mutex.withLock { withContext(Dispatchers.IO) { load() } }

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
        addons.syncCloudStream(bridge.addons())
    }

    /**
     * Adds the repository: remembered here at once; given to the add-on when it is installed (otherwise it waits for
     * the install). Throws what the add-on says when it refuses the link.
     */
    suspend fun addRepository(link: String) {
        val url = CloudStreamLinks.httpUrl(link) ?: throw IllegalArgumentException("Not a repository address")
        mutex.withLock {
            val saved = load()
            if (saved.none { it.url == url }) {
                val name = url.toHttpUrlOrNull()?.host ?: url
                save(saved + CloudStreamRepo(url, name))
            }
            flow.update { it.copy(repos = load()) }
        }
        if (!flow.value.installed) return
        try {
            bridge.connect()
            bridge.addRepo(url)
        } catch (e: BridgeException) {
            // The add-on says it is not a CloudStream repository: forget it again
            mutex.withLock { save(load().filterNot { it.url == url }) }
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

    suspend fun removeRepository(url: String) {
        if (flow.value.installed) runCatching { bridge.removeRepo(url) }
        mutex.withLock { save(load().filterNot { it.url == url }) }
        reconcile()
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

    suspend fun uninstall(repoUrl: String, internalName: String) = act(repoUrl, internalName) {
        bridge.uninstall(internalName)
    }

    private suspend fun act(repoUrl: String, internalName: String, call: suspend () -> Unit) {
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

    @Serializable
    private data class Stored(val repos: List<CloudStreamRepo> = emptyList())

    private companion object {
        const val RELEASE_AFTER_MS = 30_000L
        const val MAX_BODY = 4 * 1024 * 1024
        val json = Json { ignoreUnknownKeys = true }
    }
}
