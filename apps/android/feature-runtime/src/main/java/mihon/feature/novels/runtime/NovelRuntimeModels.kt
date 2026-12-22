package mihon.feature.novels.runtime

import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject

internal val novelJson = Json {
    ignoreUnknownKeys = true
    isLenient = true
    explicitNulls = false
    coerceInputValues = true
}

/** A row of a plugin's popular, latest or search list (LNReader `NovelItem`). */
@Serializable
data class NovelItem(
    val name: String,
    /** The plugin's own path for the novel: the entry url. */
    val path: String,
    val cover: String? = null,
)

/** One chapter a plugin lists (LNReader `ChapterItem`). */
@Serializable
data class PluginChapter(
    val name: String,
    val path: String,
    val releaseTime: String? = null,
    val chapterNumber: Double? = null,
    /** Paged plugins: the page the chapter came from. */
    val page: String? = null,
)

/** A novel's details (LNReader `SourceNovel`). [genres] is comma separated; [status] is `Ongoing`, `Completed`, ... */
@Serializable
data class SourceNovel(
    val path: String,
    val name: String,
    val cover: String? = null,
    val genres: String? = null,
    val summary: String? = null,
    val author: String? = null,
    val artist: String? = null,
    val status: String? = null,
    val rating: Double? = null,
    val chapters: List<PluginChapter>? = null,
    /** Paged plugins: the number of chapter pages; `parsePage` fetches the others. */
    val totalPages: Int? = null,
)

/** A page of chapters of a paged plugin. */
@Serializable
data class SourcePage(val chapters: List<PluginChapter> = emptyList())

/** One option of a filter suggestion list. */
@Serializable
data class NovelFilterOption(val label: String, val value: String)

/** What a plugin says about itself (`describe()`); [filters] and [pluginSettings] are passed through as declared. */
@Serializable
data class NovelPluginDescription(
    val id: String,
    val name: String = id,
    val version: String = "",
    val site: String = "",
    val filters: JsonElement = JsonObject(emptyMap()),
    val pluginSettings: JsonElement = JsonObject(emptyMap()),
    val hasPages: Boolean = false,
    /** The plugin has `getBookFiles`: the whole novel may be downloaded as an EPUB or a PDF. */
    val bookFiles: Boolean = false,
    /** The plugin has `resolveBookFile`: called right before each download, never cached. */
    val resolveBookFile: Boolean = false,
)

/**
 * What a running `resolveBookFile` reports through `@libs/progress` (already sanitised by the runtime): [phase] is
 * `preparing`, `checking`, `waiting`, `resolving` or `downloading`; [remainingSeconds] is 0 to 60.
 */
@Serializable
data class NovelResolveProgress(
    val phase: String,
    val message: String? = null,
    val remainingSeconds: Int? = null,
)

/** One file `getBookFiles` offers, as the runtime checked it (docs/NOVELS_PLAN.md, "Book files"). */
@Serializable
data class NovelBookFile(
    /** Absolute http(s), normalised. */
    val url: String,
    /** The plugin's hint (`epub`, `pdf`, `mobi`, ...), lower case; the file's content decides, and it may be absent. */
    val format: String? = null,
    val name: String? = null,
    /** Bytes, when the plugin knows. */
    val size: Long? = null,
    /** Lower-case names, never cookie, host or content-length. */
    val headers: Map<String, String> = emptyMap(),
)

/** Why a plugin call failed. `kind` of the host contract: `missingModule`, `challenge`, `http`, `plugin`. */
sealed class NovelRuntimeException(message: String, cause: Throwable? = null) : Exception(message, cause) {
    class Load(message: String, cause: Throwable? = null) : NovelRuntimeException(message, cause)
    class MissingModule(message: String) : NovelRuntimeException("This plugin is not supported ($message).")

    /**
     * A browser check: the app offers its WebView, then retries. [url] is the address that showed the check when the
     * runtime knows it (it can differ from the plugin's site); otherwise the plugin's site is opened.
     */
    class Challenge(message: String, val url: String? = null) : NovelRuntimeException(message)
    class Http(message: String, val status: Int? = null) : NovelRuntimeException(message)

    /**
     * The site refused with its own block page (Cloudflare's "Sorry, you have been blocked"): no check passes it, so
     * the app offers Try again and Open in browser instead of its WebView. [url] is the refused address when known.
     */
    class Blocked(message: String, val url: String? = null) : NovelRuntimeException(message)
    class Plugin(message: String) : NovelRuntimeException(message)
    class Timeout(val method: String, val timeoutMs: Long) :
        NovelRuntimeException("$method took longer than ${timeoutMs / 1000} s")
    class InvalidResult(method: String, reason: String) :
        NovelRuntimeException("$method returned unexpected data: $reason")
    class Integrity(val pluginId: String) :
        NovelRuntimeException("The installed file of $pluginId changed. Reinstall the plugin.")
    class Repository(message: String) : NovelRuntimeException(message)
    class NotInstalled(val sourceId: Long) : NovelRuntimeException("Novel source $sourceId is not installed.")

    companion object {
        fun of(kind: String?, message: String, url: String? = null): NovelRuntimeException = when (kind) {
            "missingModule" -> MissingModule(message)
            "challenge" -> Challenge(message, url?.takeIf { it.isNotBlank() })
            "blocked" -> Blocked(message, url?.takeIf { it.isNotBlank() })
            "http" -> Http(message)
            else -> Plugin(message)
        }

        const val BLOCKED_MESSAGE = "The site refused the request."
    }
}
