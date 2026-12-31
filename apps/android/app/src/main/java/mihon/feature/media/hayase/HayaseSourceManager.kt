package mihon.feature.media.hayase

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.Serializable
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.SubtitleRef
import mihon.feature.media.runtime.MediaCallTimeout
import mihon.feature.media.runtime.MediaHostEnvironment
import mihon.feature.media.runtime.MediaJsContext
import mihon.feature.media.runtime.MediaJsSetup
import mihon.feature.media.runtime.MediaLoadException
import mihon.feature.media.runtime.MediaPrelude
import mihon.feature.media.runtime.MediaRepoFetcher
import mihon.feature.media.runtime.MediaSettingDef
import mihon.feature.media.runtime.MediaSettingsStore
import mihon.feature.media.runtime.MediaShims
import mihon.feature.media.runtime.mediaInvokeError
import mihon.feature.media.runtime.mediaJson
import java.io.Closeable
import java.io.File
import java.nio.file.Files
import java.nio.file.StandardCopyOption
import java.security.MessageDigest

/**
 * One installed Hayase torrent, subtitle or web-seed extension: its own QuickJS context with `hayase-shim.js` and the
 * extension's code loaded (`contracts/source-shims/README.md`, Hayase). [invoke] is `__hayaseRuntime.invoke`.
 */
class HayaseSource internal constructor(
    /** `hayase.<manifest hash>.<extension id>`; also `__SOURCE_ID`. */
    val sourceId: String,
    val manifestUrl: String,
    val extension: HayaseExtension,
    private val context: MediaJsContext,
    private val settings: MediaSettingsStore,
    private val callTimeoutMs: Long,
) : Closeable {

    val name: String get() = extension.name
    val kind: HayaseKind get() = extension.kind
    val definitions: List<MediaSettingDef> get() = extension.settings

    fun settingValues(): Map<String, JsonElement> {
        val declared = definitions.map { it.key }.toSet()
        return settings.values().filterKeys { it in declared }
    }

    /** Stores [value] (null resets it) and hands the new `__settings` to the extension. */
    suspend fun setSetting(key: String, value: JsonElement?) {
        settings.set(key, value, secret = definitions.firstOrNull { it.key == key }?.isSecret == true)
        context.setSettings(JsonObject(settingValues()))
    }

    suspend fun test(): Boolean {
        invoke("test", emptyList())
        return true
    }

    /** Torrent offers (and direct web-seed streams) for [query]; `batch` for a whole season, `movie` for a film. */
    suspend fun streams(query: HayaseQuery, method: String = "single"): List<MediaStream> {
        if (kind != HayaseKind.TORRENT && kind != HayaseKind.WEBSEED) return emptyList()
        return HayaseResults.streams(name, invoke(method, listOf(query.toJson())))
    }

    suspend fun subtitles(query: HayaseQuery): List<SubtitleRef> {
        if (kind != HayaseKind.SUBTITLE) return emptyList()
        return HayaseResults.subtitles(invoke("subtitles", listOf(query.toJson())))
    }

    suspend fun invoke(method: String, args: List<JsonElement>): JsonElement = try {
        withTimeout(callTimeoutMs) { mediaJson.parseToJsonElement(context.invoke(method, JsonArray(args))) }
    } catch (e: TimeoutCancellationException) {
        throw MediaCallTimeout(method, callTimeoutMs)
    }

    override fun close() = context.close()
}

/**
 * Hayase extension repositories and installed extensions. A manifest is read by the shim in a throwaway context;
 * each installed extension lives in `<directory>/<sourceId>/` as `code.js` and `entry.json` (the shim's entry and the
 * code's SHA-256, re-checked when it loads). Usenet (NZB) entries are listed with the reason and never installed.
 */
class HayaseSourceManager(
    private val directory: File,
    private val fetcher: MediaRepoFetcher,
    private val environment: MediaHostEnvironment,
    private val prelude: () -> String,
    private val shim: () -> String,
    private val settings: (sourceId: String) -> MediaSettingsStore,
    scope: CoroutineScope,
    autoLoad: Boolean = true,
    /** Vendor, shim-base and the pinned `seanime-shim.js` in load order, for Seanime torrent providers. */
    private val seanimeScripts: () -> List<Pair<String, String>> = {
        throw MediaLoadException("Seanime extensions are not supported here")
    },
    /** The pinned `ts-strip.js` (file name and text), loaded only for a Seanime TypeScript extension. */
    private val tsStrip: () -> Pair<String, String> = {
        throw MediaLoadException("Seanime TypeScript extensions are not supported here")
    },
) {
    /** [seanime] is the entry `__seanimeShim.load` takes when the source is a Seanime torrent provider. */
    @Serializable
    private data class Record(
        val manifestUrl: String,
        val entry: JsonObject,
        val sha256: String,
        val seanime: JsonObject? = null,
    )

    data class Broken(val sourceId: String, val name: String, val reason: String)

    private val mutex = Mutex()
    private val installedList = MutableStateFlow<List<HayaseSource>?>(null)
    private val brokenList = MutableStateFlow<List<Broken>>(emptyList())

    /** Null until the installed extensions have loaded. */
    val installed: StateFlow<List<HayaseSource>?> = installedList.asStateFlow()
    val broken: StateFlow<List<Broken>> = brokenList.asStateFlow()

    init {
        if (autoLoad) scope.launch(Dispatchers.IO) { start() }
    }

    suspend fun start() = mutex.withLock {
        val loaded = mutableListOf<HayaseSource>()
        val broken = mutableListOf<Broken>()
        directory.listFiles()?.filter { it.isDirectory }?.sortedBy { it.name }?.forEach { folder ->
            var name = folder.name
            try {
                val record = mediaJson.decodeFromString(Record.serializer(), File(folder, ENTRY).readText())
                val extension = HayaseExtension(record.entry)
                name = extension.name
                val code = File(folder, CODE).readBytes()
                val digest = MediaPrelude.sha256(code)
                if (digest != record.sha256) {
                    throw MediaLoadException("The installed file of $name changed. Reinstall it.")
                }
                loaded += open(
                    folder.name,
                    record.manifestUrl,
                    extension,
                    code.toString(Charsets.UTF_8),
                    record.seanime,
                )
            } catch (e: Throwable) {
                environment.log("error", "Couldn't load Hayase extension ${folder.name}: ${e.message}")
                broken += Broken(folder.name, name, e.message ?: e.toString())
            }
        }
        brokenList.value = broken
        installedList.value = loaded
    }

    /** Fetches [url] and reads it with the shim; throws [MediaLoadException] for anything that is not a manifest. */
    suspend fun readManifest(url: String, text: String? = null): HayaseManifest {
        val body = text ?: fetcher.fetch(url).toString(Charsets.UTF_8)
        val (context, _) = MediaJsContext.loadRaw(
            prelude = prelude(),
            setup = MediaJsSetup(after = listOf("hayase-shim.js" to shim()), runtime = RUNTIME, describe = false),
            sourceKey = "hayase.manifest",
            settings = JsonObject(emptyMap()),
            environment = environment,
        )
        try {
            val json = context.evaluateText(
                "JSON.stringify(__hayaseShim.parseManifest(${literal(body)}, ${literal(url)}))",
            ) ?: throw MediaLoadException("The Hayase manifest is empty")
            return HayaseManifest.from(json)
        } catch (e: MediaLoadException) {
            throw e
        } catch (e: Exception) {
            throw MediaLoadException("This is not a Hayase manifest: ${e.message}", e)
        } finally {
            context.close()
        }
    }

    /** Reads a Seanime manifest with the shim (in a throwaway context); [text] is the file's text. */
    suspend fun readSeanimeManifest(url: String, text: String): mihon.feature.media.seanime.SeanimeManifest {
        val (context, _) = MediaJsContext.loadRaw(
            prelude = prelude(),
            setup = MediaJsSetup(
                after = seanimeScripts(),
                runtime = "__seanimeRuntime",
                describe = false,
            ),
            sourceKey = "seanime.manifest",
            settings = JsonObject(emptyMap()),
            environment = environment,
        )
        try {
            val json = context.evaluateText(
                "JSON.stringify(__seanimeShim.parseManifest(${literal(text)}, ${literal(url)}))",
            ) ?: throw MediaLoadException("The Seanime manifest is empty")
            return mihon.feature.media.seanime.SeanimeManifest.from(text, json)
        } catch (e: MediaLoadException) {
            throw e
        } catch (e: Exception) {
            throw MediaLoadException("This is not a Seanime extension: ${e.message}", e)
        } finally {
            context.close()
        }
    }

    /**
     * Downloads [extension]'s code and loads it; nothing is kept unless it loads. An unsupported entry (Usenet, or one
     * the shim could not read) throws [MediaLoadException] with its reason in words.
     */
    suspend fun install(manifestUrl: String, extension: HayaseExtension): HayaseSource = withContext(Dispatchers.IO) {
        if (!extension.supported) throw MediaLoadException(extension.reason ?: "${extension.name} is not supported")
        val address = extension.code ?: throw MediaLoadException("${extension.name} has no code address")
        val data = fetcher.fetch(address)
        val sourceId = idOf(manifestUrl, extension.id)
        mutex.withLock {
            val source = open(sourceId, manifestUrl, extension, data.toString(Charsets.UTF_8))
            val folder = File(directory, sourceId).apply { mkdirs() }
            write(File(folder, CODE), data)
            write(
                File(folder, ENTRY),
                mediaJson.encodeToString(
                    Record.serializer(),
                    Record(manifestUrl, extension.raw, MediaPrelude.sha256(data)),
                ).toByteArray(),
            )
            val previous = installedList.value.orEmpty().firstOrNull { it.sourceId == sourceId }
            installedList.update { list -> list.orEmpty().filter { it.sourceId != sourceId } + source }
            brokenList.update { list -> list.filter { it.sourceId != sourceId } }
            previous?.close()
            source
        }
    }

    /**
     * Adds a Seanime anime-torrent provider: [extension] describes it (`kind` torrent, its settings rows), [entry] is
     * what `__seanimeShim.load` takes and [code] the provider's payload. Its offers join the torrent lanes like Hayase's.
     */
    suspend fun installSeanimeTorrent(
        manifestUrl: String,
        extension: HayaseExtension,
        entry: JsonObject,
        code: ByteArray,
    ): HayaseSource = withContext(Dispatchers.IO) {
        val sourceId = idOf(manifestUrl, extension.id, "seanime")
        mutex.withLock {
            val source = open(sourceId, manifestUrl, extension, code.toString(Charsets.UTF_8), entry)
            val folder = File(directory, sourceId).apply { mkdirs() }
            write(File(folder, CODE), code)
            write(
                File(folder, ENTRY),
                mediaJson.encodeToString(
                    Record.serializer(),
                    Record(manifestUrl, extension.raw, MediaPrelude.sha256(code), entry),
                ).toByteArray(),
            )
            val previous = installedList.value.orEmpty().firstOrNull { it.sourceId == sourceId }
            installedList.update { list -> list.orEmpty().filter { it.sourceId != sourceId } + source }
            brokenList.update { list -> list.filter { it.sourceId != sourceId } }
            previous?.close()
            source
        }
    }

    suspend fun uninstall(sourceId: String) = withContext(Dispatchers.IO) {
        mutex.withLock {
            val source = installedList.value.orEmpty().firstOrNull { it.sourceId == sourceId }
            File(directory, sourceId).deleteRecursively()
            settings(sourceId).clear()
            installedList.update { list -> list.orEmpty().filter { it.sourceId != sourceId } }
            brokenList.update { list -> list.filter { it.sourceId != sourceId } }
            source?.close()
        }
    }

    /** Torrent and web-seed sources, in install order. */
    fun streamSources(): List<HayaseSource> =
        installedList.value.orEmpty().filter { it.kind == HayaseKind.TORRENT || it.kind == HayaseKind.WEBSEED }

    fun subtitleSources(): List<HayaseSource> = installedList.value.orEmpty().filter { it.kind == HayaseKind.SUBTITLE }

    private suspend fun open(
        sourceId: String,
        manifestUrl: String,
        extension: HayaseExtension,
        code: String,
        seanime: JsonObject? = null,
    ): HayaseSource {
        val store = settings(sourceId)
        val setup = if (seanime != null) {
            MediaJsSetup(
                after = seanimeScripts() +
                    listOfNotNull(if (MediaShims.seanimeIsTypeScript(seanime.toString())) tsStrip() else null) +
                    ("seanime-load.js" to "__seanimeShim.load(${literal(seanime.toString())}, ${literal(code)}); 0"),
                runtime = "__seanimeRuntime",
            )
        } else {
            MediaJsSetup(
                after = listOf(
                    "hayase-shim.js" to shim(),
                    "hayase-load.js" to "__hayaseShim.load(${literal(extension.raw.toString())}, ${literal(code)});",
                ),
                runtime = RUNTIME,
            )
        }
        val (context, describe) = MediaJsContext.loadRaw(
            prelude = prelude(),
            setup = setup,
            sourceKey = sourceId,
            settings = JsonObject(store.values()),
            environment = environment,
        )
        if (mediaJson.parseToJsonElement(describe) !is JsonObject) {
            context.close()
            throw MediaLoadException("${extension.name} did not describe itself")
        }
        return HayaseSource(sourceId, manifestUrl, extension, context, store, environment.callTimeoutMs)
    }

    private fun write(file: File, data: ByteArray) {
        file.parentFile?.mkdirs()
        val temporary = File(file.parentFile, "${file.name}.tmp")
        temporary.writeBytes(data)
        Files.move(temporary.toPath(), file.toPath(), StandardCopyOption.REPLACE_EXISTING)
    }

    private fun literal(text: String) = mediaJson.encodeToString(String.serializer(), text)

    companion object {
        private const val RUNTIME = "__hayaseRuntime"
        private const val ENTRY = "entry.json"
        private const val CODE = "code.js"

        /** `hayase.<first 8 hex of sha256(manifestUrl)>.<extension id>`. */
        fun idOf(manifestUrl: String, extensionId: String, prefix: String = "hayase"): String {
            val hash = MessageDigest.getInstance("SHA-256").digest(manifestUrl.toByteArray())
                .joinToString("") { "%02x".format(it) }.take(8)
            return "$prefix.$hash.$extensionId"
        }
    }
}
