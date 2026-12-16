package mihon.feature.media.stremio

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mihon.domain.source.health.SourceHealthRecorder
import mihon.domain.source.health.SourceOperation
import mihon.feature.media.cloudstream.CloudStreamAddon
import mihon.feature.media.cloudstream.CloudStreamAddonSync
import mihon.feature.media.cloudstream.CloudStreamUrls
import mihon.feature.yorinserver.YorinServerRules
import mihon.feature.yorinserver.YorinServerUrls
import shiori.domain.media.model.MediaSources
import shiori.domain.media.model.StremioAddon
import shiori.domain.media.repository.StremioAddonRepository

/** Configured add-on URLs, encrypted at rest; keyed by their [StremioSecrets.placeholder]. */
interface StremioSecretStore {
    fun get(key: String): String?
    fun put(key: String, url: String)
    fun remove(key: String)
}

/** A manifest fetched for the "Add add-on" preview card, not installed yet. */
data class AddonPreview(val url: String, val manifest: StremioManifest) {
    /** An add-on of the same id is installed: installing replaces it (a reconfigured URL). */
    fun replaces(installed: List<InstalledAddon>): InstalledAddon? =
        installed.firstOrNull { it.manifest.id == manifest.id }
}

/**
 * The installed add-ons (`stremio_addon`, in priority order). Cinemeta and OpenSubtitles v3 are seeded once from
 * bundled manifests; manifests refresh in the background once a day. Each request's outcome goes to source health
 * under [healthId].
 */
class StremioAddonManager(
    private val repository: StremioAddonRepository,
    private val client: StremioClient,
    private val secrets: StremioSecretStore,
    private val preferences: StremioPreferences,
    private val health: SourceHealthRecorder,
    private val snapshot: (assetPath: String) -> String?,
    private val scope: CoroutineScope,
    private val managedUrls: CloudStreamUrls = CloudStreamUrls(),
    private val serverUrls: YorinServerUrls = YorinServerUrls(),
    private val now: () -> Long = System::currentTimeMillis,
) {
    private val mutex = Mutex()
    private val list = MutableStateFlow<List<InstalledAddon>?>(null)

    /** Null until loaded. */
    val addons: StateFlow<List<InstalledAddon>?> = list.asStateFlow()

    private var started = false

    /** Seeds the defaults, loads the add-ons and refreshes manifests when due. Cheap after the first call. */
    suspend fun start() {
        mutex.withLock {
            if (started) return
            if (!preferences.seeded.get()) {
                StremioDefaults.snapshots.forEachIndexed { index, (url, asset) ->
                    val text = snapshot(asset) ?: return@forEachIndexed
                    repository.insertIfAbsent(StremioAddon(url, text, index.toLong(), true, now()))
                }
                preferences.seeded.set(true)
            }
            reloadLocked()
            started = true
        }
        if (now() - preferences.lastRefresh.get() > REFRESH_INTERVAL_MS) {
            scope.launch(Dispatchers.IO) { refresh() }
        }
    }

    private suspend fun reload() = mutex.withLock { reloadLocked() }

    private suspend fun reloadLocked() {
        list.value = repository.getAll().mapNotNull { row ->
            val manifest = runCatching { StremioManifest.parse(row.manifestJson) }.getOrNull() ?: return@mapNotNull null
            val url = if (row.transportUrl.startsWith(StremioSecrets.SCHEME)) {
                secrets.get(row.transportUrl) ?: row.transportUrl
            } else if (row.transportUrl.startsWith(YorinServerRules.ADDON_KEY_SCHEME)) {
                serverUrls.get(row.transportUrl) ?: row.transportUrl
            } else if (CloudStreamAddonSync.isManaged(row.transportUrl)) {
                managedUrls.get(row.transportUrl) ?: row.transportUrl
            } else {
                row.transportUrl
            }
            InstalledAddon(row.transportUrl, url, manifest, row.enabled, row.position)
        }.sortedBy { it.position }
    }

    private suspend fun current(): List<InstalledAddon> {
        start()
        return list.value.orEmpty()
    }

    suspend fun enabled(): List<InstalledAddon> = current().filter { it.enabled && !it.unavailable }

    /** Fetches the manifest behind what the user pasted. Throws [StremioUrlException] / [StremioManifestException]. */
    suspend fun preview(input: String): AddonPreview {
        val url = StremioRoutes.manifestUrl(input)
        return AddonPreview(url, client.manifest(url))
    }

    /**
     * Installs [preview] at the end of the list, or in place of an installed add-on with the same id (keeping its
     * position and switch), so pasting a reconfigured URL updates the add-on.
     */
    suspend fun install(preview: AddonPreview) {
        val installed = current()
        val replaced = preview.replaces(installed)
        val key = if (StremioSecrets.isConfigured(preview.url, preview.manifest)) {
            StremioSecrets.placeholder(preview.url).also { secrets.put(it, preview.url) }
        } else {
            preview.url
        }
        if (replaced != null && replaced.key != key) {
            repository.delete(replaced.key)
            secrets.remove(replaced.key)
        }
        repository.upsert(
            StremioAddon(
                transportUrl = key,
                manifestJson = preview.manifest.raw,
                position = replaced?.position ?: ((installed.maxOfOrNull { it.position } ?: -1) + 1),
                enabled = replaced?.enabled ?: true,
                addedAt = now(),
            ),
        )
        reload()
    }

    /**
     * Brings the add-ons of the CloudStream add-on in line with [companion]'s list (null while it isn't reachable:
     * they stay, paused). Managed rows keep a stable key; only their address changes between companion starts.
     */
    suspend fun syncCloudStream(companion: List<CloudStreamAddon>?) {
        val installed = current()
        if (companion == null) {
            managedUrls.set(emptyMap())
            reload()
            return
        }
        managedUrls.set(companion.associate { CloudStreamAddonSync.key(it.internalName) to it.manifestUrl })
        val plan = CloudStreamAddonSync.plan(companion, installed.map { it.key })
        plan.remove.forEach { repository.delete(it) }
        var position = (installed.maxOfOrNull { it.position } ?: -1) + 1
        for (addon in plan.add) {
            val manifest = try {
                client.manifest(addon.manifestUrl)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                continue
            }
            repository.upsert(
                StremioAddon(CloudStreamAddonSync.key(addon.internalName), manifest.raw, position++, true, now()),
            )
        }
        for (addon in plan.keep) {
            val row = installed.firstOrNull { it.key == CloudStreamAddonSync.key(addon.internalName) } ?: continue
            try {
                val manifest = client.manifest(addon.manifestUrl)
                if (manifest.raw != row.manifest.raw) repository.upsert(row.row(manifestJson = manifest.raw))
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Its last manifest stays
            }
        }
        reload()
    }

    /**
     * Brings the add-ons of a connected Yorin server in line with its CloudStream extensions [internalNames]
     * (null while it isn't reachable: they stay, paused). Their manifest URLs come from [serverUrls].
     */
    suspend fun syncYorinServer(serverId: Long, internalNames: List<String>?) {
        val installed = current()
        if (internalNames == null) {
            reload()
            return
        }
        val prefix = YorinServerRules.addonKey(serverId, "")
        val wanted = internalNames.map { YorinServerRules.addonKey(serverId, it) }.distinct()
        val existing = installed.filter { it.key.startsWith(prefix) }.associateBy { it.key }
        existing.keys.filter { it !in wanted }.forEach { repository.delete(it) }
        var position = (installed.maxOfOrNull { it.position } ?: -1) + 1
        for (key in wanted) {
            val url = serverUrls.get(key) ?: continue
            val manifest = try {
                client.manifest(url)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                continue
            }
            val row = existing[key]
            if (row == null) {
                repository.upsert(StremioAddon(key, manifest.raw, position++, true, now()))
            } else if (manifest.raw != row.manifest.raw) {
                repository.upsert(row.row(manifestJson = manifest.raw))
            }
        }
        reload()
    }

    /** Removes every add-on a Yorin server made. */
    suspend fun removeYorinServer(serverId: Long) {
        val prefix = YorinServerRules.addonKey(serverId, "")
        current().filter { it.key.startsWith(prefix) }.forEach { repository.delete(it.key) }
        reload()
    }

    suspend fun remove(addon: InstalledAddon) {
        repository.delete(addon.key)
        secrets.remove(addon.key)
        reload()
    }

    suspend fun setEnabled(addon: InstalledAddon, enabled: Boolean) {
        repository.upsert(addon.row(enabled = enabled))
        reload()
    }

    /** Stores the order [keys] are in as the stream priority. */
    suspend fun reorder(keys: List<String>) {
        val byKey = current().associateBy { it.key }
        keys.forEachIndexed { index, key ->
            val addon = byKey[key] ?: return@forEachIndexed
            if (addon.position != index.toLong()) repository.upsert(addon.row(position = index.toLong()))
        }
        reload()
    }

    /** Re-reads every manifest; a failing add-on keeps its last one and is marked in source health. */
    suspend fun refresh() {
        current().filterNot { it.unavailable }.forEach { addon ->
            try {
                val manifest = client.manifest(addon.url)
                record(addon, null)
                if (manifest.raw != addon.manifest.raw) repository.upsert(addon.row(manifestJson = manifest.raw))
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                record(addon, e)
            }
        }
        preferences.lastRefresh.set(now())
        reload()
    }

    /** One request to [addon] went well (null) or failed. */
    fun record(addon: InstalledAddon, error: Throwable?) {
        health.record(healthId(addon.manifest.id), SourceOperation.Browse, error)
    }

    private fun InstalledAddon.row(
        enabled: Boolean = this.enabled,
        position: Long = this.position,
        manifestJson: String = manifest.raw,
    ) = StremioAddon(key, manifestJson, position, enabled, 0)

    companion object {
        private const val REFRESH_INTERVAL_MS = 24 * 60 * 60_000L

        /** The add-on's id in source health. */
        fun healthId(manifestId: String): Long = MediaSources.sourceId("stremio-addon/$manifestId")
    }
}
