package mihon.feature.novels.runtime

import kotlinx.coroutines.TimeoutCancellationException
import kotlinx.coroutines.withTimeout
import kotlinx.serialization.KSerializer
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import shiori.domain.novel.model.NovelIds
import java.io.Closeable

/**
 * A source the Novels mode reads: an LNReader plugin ([JsNovelPlugin]) or a Tsundoku extension source
 * ([mihon.feature.novels.tsundoku.TsundokuNovelPlugin]). Every call is a suspend function.
 */
interface NovelPlugin : Closeable {
    val sourceId: Long
    val description: NovelPluginDescription

    /** [showLatest] and [filters] (`{key: {type, value}}`) are left out when default. */
    suspend fun popularNovels(
        page: Int,
        showLatest: Boolean = false,
        filters: Map<String, JsonElement> = emptyMap(),
    ): List<NovelItem>

    suspend fun searchNovels(term: String, page: Int): List<NovelItem>

    suspend fun parseNovel(path: String): SourceNovel

    /** One page of chapters of a paged plugin (pages start at "1"). */
    suspend fun parsePage(path: String, page: String): SourcePage

    /** The chapter's HTML. */
    suspend fun parseChapter(path: String): String

    /** The files this novel is offered as; throws [NovelRuntimeException.Plugin] when the source has no `getBookFiles`. */
    suspend fun bookFiles(path: String): List<NovelBookFile>

    /**
     * The source's own answer for [candidate], right before a download; throws when it has no `resolveBookFile`.
     * [onProgress] gets what it reports meanwhile.
     */
    suspend fun resolveBookFile(
        candidate: NovelBookFile,
        novelPath: String,
        onProgress: ((NovelResolveProgress) -> Unit)? = null,
    ): NovelBookFile

    suspend fun filterSuggestions(filterKey: String, query: String): List<NovelFilterOption>

    /** The source's own `resolveUrl`, else `site/path`. */
    suspend fun resolveUrl(path: String, isNovel: Boolean = false): String

    /** After the user passed [host]'s check in the WebView; [userAgent] is the WebView's. */
    fun challengePassed(host: String, userAgent: String?)

    /** The hosts this source has requested, besides its own site. */
    fun requestedHosts(): Set<String>

    /** The reply JSON as the runtime wrote it; an `{error}` reply is returned as is. Throws [NovelRuntimeException.Timeout]. */
    suspend fun invokeRaw(
        method: String,
        arguments: JsonArray,
        onProgress: ((NovelResolveProgress) -> Unit)? = null,
    ): String

    companion object {
        /** Loads [source] (a compiled plugin bundle) into a new context and reads `describe()`. */
        suspend fun load(
            scripts: NovelScripts,
            source: String,
            pluginId: String,
            storage: NovelPluginStorage,
            environment: NovelHostEnvironment,
            ireader: NovelShimLoad? = null,
        ): NovelPlugin = JsNovelPlugin.load(scripts, source, pluginId, storage, environment, ireader)
    }
}

/** A loaded LNReader plugin: one QuickJS context, typed calls, 60 s per call. */
class JsNovelPlugin private constructor(
    private val context: NovelJsContext,
    override val description: NovelPluginDescription,
    private val callTimeoutMs: Long,
) : NovelPlugin {

    override val sourceId: Long get() = NovelIds.lnReaderSourceId(description.id)

    /** [showLatest] and [filters] (`{key: {type, value}}`) are left out when default. */
    override suspend fun popularNovels(
        page: Int,
        showLatest: Boolean,
        filters: Map<String, JsonElement>,
    ): List<NovelItem> {
        val options = buildMap<String, JsonElement> {
            if (showLatest) put("showLatestNovels", JsonPrimitive(true))
            if (filters.isNotEmpty()) put("filters", JsonObject(filters))
        }
        return call(
            "popularNovels",
            listOf(JsonPrimitive(page), JsonObject(options)),
            ListSerializer(NovelItem.serializer()),
        )
    }

    override suspend fun searchNovels(term: String, page: Int): List<NovelItem> =
        call("searchNovels", listOf(JsonPrimitive(term), JsonPrimitive(page)), ListSerializer(NovelItem.serializer()))

    override suspend fun parseNovel(path: String): SourceNovel =
        call("parseNovel", listOf(JsonPrimitive(path)), SourceNovel.serializer())

    /** One page of chapters of a paged plugin (pages start at "1"). */
    override suspend fun parsePage(path: String, page: String): SourcePage =
        call("parsePage", listOf(JsonPrimitive(path), JsonPrimitive(page)), SourcePage.serializer())

    /** The chapter's HTML. */
    override suspend fun parseChapter(path: String): String =
        call("parseChapter", listOf(JsonPrimitive(path)), String.serializer())

    /** The files this novel is offered as; throws [NovelRuntimeException.Plugin] when the plugin has no `getBookFiles`. */
    override suspend fun bookFiles(path: String): List<NovelBookFile> =
        call("getBookFiles", listOf(JsonPrimitive(path)), ListSerializer(NovelBookFile.serializer()))

    /**
     * The plugin's own answer for [candidate], right before a download; throws when it has no `resolveBookFile`.
     * [onProgress] gets what the plugin reports meanwhile; cancelling the caller stops the call and its timers.
     */
    override suspend fun resolveBookFile(
        candidate: NovelBookFile,
        novelPath: String,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): NovelBookFile = call(
        "resolveBookFile",
        listOf(novelJson.encodeToJsonElement(NovelBookFile.serializer(), candidate), JsonPrimitive(novelPath)),
        NovelBookFile.serializer(),
        onProgress,
    )

    override suspend fun filterSuggestions(filterKey: String, query: String): List<NovelFilterOption> = call(
        "getFilterSuggestions",
        listOf(JsonPrimitive(filterKey), JsonPrimitive(query)),
        ListSerializer(NovelFilterOption.serializer()),
    )

    /** The plugin's own `resolveUrl`, else `site/path`. */
    override suspend fun resolveUrl(path: String, isNovel: Boolean): String =
        call("resolveUrl", listOf(JsonPrimitive(path), JsonPrimitive(isNovel)), String.serializer())

    /** After the user passed [host]'s check in the WebView; [userAgent] is the WebView's. */
    override fun challengePassed(host: String, userAgent: String?) = context.challengePassed(host, userAgent)

    /** The hosts this plugin has requested, besides its own site. */
    override fun requestedHosts(): Set<String> = context.requestedHosts()

    /** The reply JSON as the runtime wrote it; an `{error}` reply is returned as is. Throws [NovelRuntimeException.Timeout]. */
    override suspend fun invokeRaw(
        method: String,
        arguments: JsonArray,
        onProgress: ((NovelResolveProgress) -> Unit)?,
    ): String = try {
        withTimeout(callTimeoutMs) { context.invoke(method, arguments.toString(), onProgress) }
    } catch (e: TimeoutCancellationException) {
        throw NovelRuntimeException.Timeout(method, callTimeoutMs)
    }

    private suspend fun <T> call(
        method: String,
        arguments: List<JsonElement>,
        serializer: KSerializer<T>,
        onProgress: ((NovelResolveProgress) -> Unit)? = null,
    ): T {
        val reply = invokeRaw(method, JsonArray(arguments), onProgress)
        NovelReply.error(reply)?.let { throw NovelRuntimeException.of(it.kind, it.message.orEmpty(), it.url) }
        return try {
            novelJson.decodeFromString(serializer, reply)
        } catch (e: Exception) {
            throw NovelRuntimeException.InvalidResult(method, e.message ?: e.toString())
        }
    }

    override fun close() = context.close()

    companion object {
        /** Loads [source] (a compiled plugin bundle) into a new context and reads `describe()`. */
        suspend fun load(
            scripts: NovelScripts,
            source: String,
            pluginId: String,
            storage: NovelPluginStorage,
            environment: NovelHostEnvironment,
            ireader: NovelShimLoad? = null,
        ): JsNovelPlugin {
            val context = NovelJsContext.load(scripts, source, pluginId, storage, environment, ireader)
            try {
                val json = context.describe()
                NovelReply.error(json)?.let { throw NovelRuntimeException.Load(it.message ?: "describe() failed") }
                val description = try {
                    novelJson.decodeFromString(NovelPluginDescription.serializer(), json)
                } catch (e: Exception) {
                    throw NovelRuntimeException.Load("describe() returned unexpected data", e)
                }
                return JsNovelPlugin(context, description, environment.callTimeoutMs)
            } catch (e: Throwable) {
                context.close()
                throw e
            }
        }
    }
}
