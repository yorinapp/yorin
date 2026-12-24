package mihon.feature.translation

import android.app.ActivityManager
import android.content.ComponentCallbacks2
import android.content.Context
import android.content.res.Configuration
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import mihon.llama.LlamaModel
import okhttp3.OkHttpClient
import yorin.core.translation.ChatTurn
import yorin.core.translation.DeviceModel
import yorin.core.translation.DeviceModelFailure
import yorin.core.translation.DeviceModelState
import yorin.core.translation.DeviceModelStore
import yorin.core.translation.DeviceModels
import yorin.core.translation.LocalLlm
import yorin.core.translation.OkHttpModelTransport
import yorin.core.translation.TranslationSmall
import java.io.File
import java.util.concurrent.TimeUnit

/**
 * The on-device AI models (llama.cpp): download, state, delete, and the one loaded model that translates. Downloads
 * run in the app's scope, so they go on while the screen is closed and the app is alive.
 */
class DeviceModelManager(
    private val context: Context,
    client: OkHttpClient,
    private val prefs: TranslationPreferences,
) : LocalLlm {
    private val store = DeviceModelStore(
        File(context.filesDir, "ai-models"),
        // A model is hundreds of MB: no call deadline, only a stall timeout.
        OkHttpModelTransport(
            client.newBuilder().callTimeout(0, TimeUnit.SECONDS).readTimeout(60, TimeUnit.SECONDS).build(),
        ),
    )
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    init {
        // Models that left the catalogue: their files go, and a chosen one falls back to the system engine.
        store.deleteUnknown(DeviceModels.all.map { it.id }.toSet())
        val chosen = prefs.deviceModel.get()
        if (chosen.isNotEmpty() && DeviceModels.get(chosen) == null) prefs.deviceModel.set("")
    }

    private val jobs = HashMap<String, Job>()

    private val _states = MutableStateFlow(DeviceModels.all.associate { it.id to initial(it) })
    val states: StateFlow<Map<String, DeviceModelState>> = _states

    private fun initial(m: DeviceModel): DeviceModelState =
        if (store.isDownloaded(m)) DeviceModelState.Ready else DeviceModelState.Absent

    private fun set(id: String, s: DeviceModelState) = _states.update { it + (id to s) }

    private val totalBytes: Long by lazy {
        val info = ActivityManager.MemoryInfo()
        (context.getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager).getMemoryInfo(info)
        info.totalMem
    }

    fun supported(m: DeviceModel) = DeviceModels.supported(m, totalBytes)

    /** Whether the AI model binary can run here at all (arm64). */
    val runtimeAvailable: Boolean get() = LlamaModel.available

    fun start(m: DeviceModel) {
        if (jobs[m.id]?.isActive == true || !supported(m)) return
        set(m.id, DeviceModelState.Downloading(0, m.bytes))
        jobs[m.id] = scope.launch {
            try {
                store.download(m) { set(m.id, DeviceModelState.Downloading(it, m.bytes)) }
                set(m.id, DeviceModelState.Ready)
            } catch (e: CancellationException) {
                throw e
            } catch (e: DeviceModelFailure) {
                set(m.id, DeviceModelState.Failed(e.kind))
            } catch (e: Exception) {
                set(m.id, DeviceModelState.Failed(DeviceModelFailure.Kind.NETWORK))
            }
        }
    }

    /** Stops a download and deletes its partial file. */
    fun cancel(m: DeviceModel) {
        jobs.remove(m.id)?.cancel()
        store.discardPartial(m)
        set(m.id, DeviceModelState.Absent)
    }

    /** Deletes the file; when it was the model in use, translation falls back to the system engine. */
    fun delete(m: DeviceModel) {
        jobs.remove(m.id)?.cancel()
        if (loadedId == m.id) scope.launch { unload() }
        store.delete(m)
        if (prefs.deviceModel.get() == m.id) prefs.deviceModel.set("")
        set(m.id, DeviceModelState.Absent)
    }

    /** Sets the mode to On device with this model. */
    fun use(m: DeviceModel) {
        prefs.mode.set("device")
        prefs.deviceModel.set(m.id)
    }

    /** The model translation should use now: the chosen one when it is downloaded and runs here, else none. */
    fun activeId(): String {
        val m = DeviceModels.get(prefs.deviceModel.get()) ?: return ""
        return if (store.isDownloaded(m) && supported(m) && runtimeAvailable) m.id else ""
    }

    /** Models on this device and their bytes, for the "On device" row. */
    fun downloaded(): List<DeviceModel> = DeviceModels.all.filter { store.isDownloaded(it) }

    // --- the loaded model -------------------------------------------------------------------------------------

    private val lock = Mutex()
    private var loaded: LlamaModel? = null
    private var loadedId: String? = null
    private val runLock = Mutex() // one completion at a time; the model can only be swapped between them
    private var inUse = 0
    private var unloadPending = false
    private var idle: Job? = null
    private var idleGen = 0

    init {
        context.applicationContext.registerComponentCallbacks(object : ComponentCallbacks2 {
            override fun onTrimMemory(level: Int) {
                if (level >= ComponentCallbacks2.TRIM_MEMORY_RUNNING_LOW) scope.launch { unload() }
            }

            override fun onConfigurationChanged(newConfig: Configuration) = Unit

            @Deprecated("Deprecated in Java")
            override fun onLowMemory() {
                scope.launch { unload() }
            }
        })
    }

    override suspend fun complete(model: DeviceModel, turns: List<ChatTurn>, maxTokens: Int): String =
        runLock.withLock {
            val llm = lock.withLock {
                idle?.cancel()
                idle = null
                if (loadedId != model.id) {
                    unloadLocked()
                    check(store.isDownloaded(model)) { "The on-device model is not downloaded" }
                    loaded = LlamaModel.load(store.file(model).absolutePath, model.context)
                    loadedId = model.id
                }
                inUse++
                loaded!!
            }
            try {
                llm.complete(
                    turns.map { it.role to it.text },
                    maxTokens,
                    TranslationSmall.REPEAT_PENALTY,
                    TranslationSmall.PENALTY_WINDOW,
                ) ?: error("The on-device translation was interrupted")
            } finally {
                withContext(NonCancellable) {
                    lock.withLock {
                        inUse--
                        if (inUse == 0) {
                            if (unloadPending) unloadLocked() else scheduleIdle()
                        }
                    }
                }
            }
        }

    /** Frees the loaded model (memory pressure, or deleted); while a completion runs, it is freed right after. */
    suspend fun unload() {
        lock.withLock {
            if (inUse > 0) unloadPending = true else unloadLocked()
        }
    }

    private suspend fun unloadLocked() {
        loaded?.close()
        loaded = null
        loadedId = null
        unloadPending = false
    }

    private fun scheduleIdle() {
        val gen = ++idleGen
        idle = scope.launch {
            delay(IDLE_UNLOAD_MS)
            lock.withLock {
                if (inUse == 0 && idleGen == gen) unloadLocked()
            }
        }
    }

    private companion object {
        const val IDLE_UNLOAD_MS = 60_000L
    }
}
