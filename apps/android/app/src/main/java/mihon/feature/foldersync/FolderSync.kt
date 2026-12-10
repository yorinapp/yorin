package mihon.feature.foldersync

import android.content.Context
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.net.toUri
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import eu.kanade.tachiyomi.BuildConfig
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.emptyFlow
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import logcat.LogPriority
import mihon.core.metro.AppCoroutineScope
import mihon.feature.account.InstallIds
import mihon.feature.media.ui.MediaPreferences
import shiori.data.media.AccountMediaSource
import shiori.data.novel.AccountNovelSource
import tachiyomi.core.common.util.system.logcat
import tachiyomi.data.account.AccountMangaSource
import yorin.sync.FolderAccessLostException
import yorin.sync.PositionHint
import yorin.sync.SyncInstall
import yorin.sync.SyncReport
import yorin.sync.forgetDevice
import yorin.sync.mangaPositionHint
import yorin.sync.mediaPositionHint
import yorin.sync.novelPositionHint
import yorin.sync.runFolderSync
import java.io.IOException

/** Another device seen in the folder, as the settings screen lists it. */
@Serializable
data class StoredDevice(
    val id: String,
    val name: String,
    val brand: String,
    val appVersion: String,
    val writtenAt: Long,
    val libraryCount: Int,
)

/** What the last sync saw, kept between app starts. */
@Serializable
data class StoredReport(
    val devices: List<StoredDevice> = emptyList(),
    /** "name: reason" for files from a newer app version. */
    val skippedNewer: List<String> = emptyList(),
    /** "name: reason" for files that could not be read. */
    val unreadable: List<String> = emptyList(),
    val pendingPlaceholders: Int = 0,
    val changes: Int = 0,
)

/**
 * Folder sync (docs/ANDROID_FOLDER_SYNC.md): this install reads and writes the `Shiori Sync` folder inside a folder
 * the user picked, the same one Yorin on iPhone, iPad and desktop use. Independent of the Yorin account, in both
 * flavours. Runs on app start, on return to the foreground, 10 s after a local change and on Sync now; never two
 * at once, and nothing in the background.
 */
@Inject
@SingleIn(AppScope::class)
class FolderSync(
    private val context: Context,
    val preferences: FolderSyncPreferences,
    private val store: AndroidSyncLocalStore,
    private val mangaSource: AccountMangaSource,
    private val mediaSource: AccountMediaSource,
    private val novelSource: AccountNovelSource,
    private val mediaPreferences: MediaPreferences,
    @AppCoroutineScope private val scope: CoroutineScope,
) {

    /** Why the last run did not finish. */
    sealed interface Failure {
        /** The grant was revoked or the folder deleted: pick the folder again. */
        data object AccessLost : Failure
        data class Other(val message: String?) : Failure
    }

    data class State(
        val syncing: Boolean = false,
        val failure: Failure? = null,
        val report: StoredReport? = null,
    )

    private val json = Json { ignoreUnknownKeys = true }
    private val runLock = Mutex()
    private val _state = MutableStateFlow(State(report = readReport()))
    val state: StateFlow<State> = _state

    /** A request still in its delay; only this one is replaced, never a run that has begun. */
    private var waitingJob: Job? = null

    /** A request that came in while a run was going: one more run follows it. */
    @Volatile private var pending = false
    private var lastRunAt = 0L
    private var lastMarker: String? = null

    /** This install's id in the folder: the account's, when it made one, so the two never differ. */
    val installId: String
        get() = InstallIds.get(ids)

    private val ids = context.getSharedPreferences("yorin_account", Context.MODE_PRIVATE)

    private val install: SyncInstall
        get() = SyncInstall(
            installId = installId,
            name = Settings.Global.getString(context.contentResolver, "device_name")?.takeIf(String::isNotBlank)
                ?: Build.MODEL,
            brand = "Yorin",
            model = Build.MODEL,
            appVersion = BuildConfig.VERSION_NAME,
        )

    val isConfigured: Boolean get() = preferences.treeUri.get().isNotEmpty()

    private val active: Boolean get() = preferences.enabled.get() && isConfigured

    init {
        watchChanges()
    }

    /** The user picked [uri]: keep the grant (read and write) and start syncing into it. */
    fun setFolder(uri: Uri, name: String?) {
        val old = preferences.treeUri.get()
        if (old.isNotEmpty() && old != uri.toString()) {
            runCatching {
                context.contentResolver.releasePersistableUriPermission(
                    old.toUri(),
                    android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION or
                        android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION,
                )
            }
        }
        preferences.treeUri.set(uri.toString())
        preferences.folderName.set(name.orEmpty())
        preferences.enabled.set(true)
        preferences.lastSync.set(0)
        preferences.report.set("")
        lastMarker = null
        _state.value = State()
        requestSync()
    }

    fun setEnabled(on: Boolean) {
        preferences.enabled.set(on)
        if (on) requestSync()
    }

    /** Syncs after [delayMs]; a newer request replaces a waiting one. During a run it is remembered for after it. */
    fun requestSync(delayMs: Long = 0) {
        if (!active) return
        if (runLock.isLocked) {
            pending = true
            return
        }
        waitingJob?.cancel()
        waitingJob = scope.launch {
            delay(delayMs)
            waitingJob = null
            syncNow()
        }
    }

    /** App start and every return to the foreground, at most once a minute. */
    fun onForeground() {
        if (System.currentTimeMillis() - lastRunAt > FOREGROUND_GAP_MS) requestSync()
    }

    /** One sync now. When a run is already going, one more follows it. Failures land in [state]. */
    suspend fun syncNow() {
        val uri = preferences.treeUri.get().takeIf { it.isNotEmpty() } ?: return
        if (!runLock.tryLock()) {
            pending = true
            return
        }
        pending = false
        // Set before the run, so change detection also works after a failed run.
        val before = runCatching { store.changeMarker() }.getOrNull()
        lastMarker = before
        val runStartedAt = System.currentTimeMillis()
        try {
            _state.update { it.copy(syncing = true, failure = null) }
            lastRunAt = System.currentTimeMillis()
            try {
                val report = withContext(Dispatchers.IO) {
                    val dir = SafSyncDir(context, uri.toUri())
                    dir.check()
                    runFolderSync(
                        dir,
                        store,
                        install,
                        System.currentTimeMillis(),
                        // A device without Novels leaves the novels file alone
                        novels = mediaPreferences.novelsEnabled.get(),
                    )
                }
                val stored = report.toStored()
                preferences.lastSync.set(System.currentTimeMillis())
                preferences.report.set(json.encodeToString(StoredReport.serializer(), stored))
                _state.update { State(report = stored) }
            } catch (e: CancellationException) {
                _state.update { it.copy(syncing = false) }
                throw e
            } catch (e: FolderAccessLostException) {
                logcat(LogPriority.WARN, e) { "Folder sync: access lost" }
                _state.update { it.copy(syncing = false, failure = Failure.AccessLost) }
            } catch (e: Exception) {
                logcat(LogPriority.WARN, e) { "Folder sync: failed" }
                _state.update { it.copy(syncing = false, failure = Failure.Other(e.message)) }
            }
        } finally {
            runLock.unlock()
        }
        if (_state.value.failure != null) return
        // Applying stamps other devices' (older) times; a stamp from after the run began is a local edit made during
        // the run (the change watcher skips those), so catch it up. Requiring a changed marker stops a loop on a
        // remote stamp from a device whose clock runs ahead (a repeat run applies nothing).
        val after = runCatching { store.changeMarker() }.getOrNull()
        if (after != null) lastMarker = after
        val edited = after != null && after != before && latestStamp(after) >= runStartedAt
        if (pending || edited) requestSync()
    }

    /** The newest change time in a [AndroidSyncLocalStore.changeMarker] (`max:count|max:count`). */
    private fun latestStamp(marker: String): Long =
        marker.split('|').maxOfOrNull { it.substringBefore(':').toLongOrNull() ?: 0 } ?: 0

    /** Removes another device's files from the folder (what it already synced stays). */
    suspend fun forget(deviceId: String) {
        val uri = preferences.treeUri.get().takeIf { it.isNotEmpty() } ?: return
        try {
            withContext(Dispatchers.IO) { forgetDevice(SafSyncDir(context, uri.toUri()), deviceId, installId) }
            _state.update { s ->
                val report = s.report?.let { r -> r.copy(devices = r.devices.filterNot { it.id == deviceId }) }
                report?.let { preferences.report.set(json.encodeToString(StoredReport.serializer(), it)) }
                s.copy(report = report)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (e: FolderAccessLostException) {
            _state.update { it.copy(failure = Failure.AccessLost) }
        } catch (e: IOException) {
            _state.update { it.copy(failure = Failure.Other(e.message)) }
        }
    }

    /** "Continue from page 23 · iPhone": the manga's latest position when another device set it. */
    suspend fun mangaHint(mangaId: Long): PositionHint? {
        if (!active) return null
        return mangaPositionHint(store.mangaPositionRow(mangaId), installId)
    }

    /** "Continue at 12:31 · iPad": the entry's latest watch position when another device set it. */
    suspend fun mediaHint(mediaId: Long): PositionHint? {
        if (!active) return null
        return mediaPositionHint(store.mediaPositionRow(mediaId), installId)
    }

    /** "Continue on iPad · Ch. 48": the novel's latest reading position when another device set it. */
    suspend fun novelHint(novelId: Long): PositionHint? {
        if (!active || !mediaPreferences.novelsEnabled.get()) return null
        return novelPositionHint(store.novelPositionRow(novelId), installId)
    }

    /** A local change is noted at once and synced 10 s after the last one. */
    @OptIn(FlowPreview::class, ExperimentalCoroutinesApi::class)
    private fun watchChanges() {
        scope.launch {
            combine(preferences.enabled.changes(), preferences.treeUri.changes()) { on, uri ->
                on && uri.isNotEmpty()
            }
                .distinctUntilChanged()
                .flatMapLatest { on ->
                    if (on) merge(mangaSource.changes(), mediaSource.changes(), novelSource.changes()) else emptyFlow()
                }
                .debounce(CHANGE_DEBOUNCE_MS)
                .collect {
                    // The queries signal once on subscribing and after a sync applied changes: only a tracked change
                    // counts, and one made during a run is caught up when the run ends.
                    if (runLock.isLocked) return@collect
                    val known = lastMarker
                    val marker = runCatching { store.changeMarker() }.getOrNull()
                    if (known != null && marker != null && marker != known) requestSync()
                }
        }
    }

    private fun readReport(): StoredReport? = preferences.report.get().takeIf { it.isNotEmpty() }
        ?.let { runCatching { json.decodeFromString(StoredReport.serializer(), it) }.getOrNull() }

    private fun SyncReport.toStored() = StoredReport(
        devices = devicesRead.map {
            StoredDevice(it.id, it.name, it.brand, it.appVersion, it.writtenAt, it.libraryCount)
        },
        skippedNewer = skippedNewer,
        unreadable = errors,
        pendingPlaceholders = pendingPlaceholders,
        changes = manga.total + media.total + novels.total,
    )

    private companion object {
        const val CHANGE_DEBOUNCE_MS = 10_000L
        const val FOREGROUND_GAP_MS = 60_000L
    }
}
