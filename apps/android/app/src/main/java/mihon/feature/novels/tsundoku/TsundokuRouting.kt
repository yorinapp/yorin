package mihon.feature.novels.tsundoku

import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.model.Page
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Method
import kotlin.coroutines.Continuation
import kotlin.coroutines.intrinsics.suspendCoroutineUninterceptedOrReturn

/**
 * Where a source of a Mihon extension goes (`contracts/source-shims/README.md`, Tsundoku; fixtures in
 * `contracts/fixtures/sources/tsundoku`). Tsundoku sources add `isNovelSource` and `fetchPageText(page)`; both are
 * read by reflection, so an extension built against another library version still loads.
 */
sealed interface TsundokuRoute {
    /** A manga source, as before: no `isNovelSource`, or false. */
    data object Manga : TsundokuRoute

    /** A novel source: [reader] is its `fetchPageText`. */
    class Novels(val reader: PageTextReader) : TsundokuRoute

    /** A novel source that cannot be read; [reason] says why in words. */
    class NotLoaded(val reason: String) : TsundokuRoute
}

/** `fetchPageText(page)` of one source. */
class PageTextReader internal constructor(private val source: Any, private val method: Method) {
    private val suspending = method.parameterTypes.size == 2

    suspend fun read(page: Page): String {
        val result = try {
            if (suspending) {
                suspendCoroutineUninterceptedOrReturn<Any?> { continuation: Continuation<Any?> ->
                    method.invoke(source, page, continuation)
                }
            } else {
                method.invoke(source, page)
            }
        } catch (e: InvocationTargetException) {
            throw e.targetException
        }
        return result as? String ?: throw IllegalStateException("fetchPageText returned no text")
    }
}

object TsundokuRouting {

    const val NO_READER =
        "This novel source has no text reader (fetchPageText), so Yorin cannot open its chapters"

    /** The route of [source]. */
    fun route(source: Any): TsundokuRoute {
        if (!isNovel(source)) return TsundokuRoute.Manga
        val method = fetchPageText(source.javaClass) ?: return TsundokuRoute.NotLoaded(NO_READER)
        return TsundokuRoute.Novels(PageTextReader(source, method))
    }

    private fun isNovel(source: Any): Boolean {
        val getter = source.javaClass.methods.firstOrNull {
            it.parameterCount == 0 && (it.name == "isNovelSource" || it.name == "getIsNovelSource")
        } ?: return false
        return try {
            getter.invoke(source) == true
        } catch (_: Exception) {
            false
        }
    }

    /** `(Page)` or the suspend form `(Page, Continuation)`. */
    private fun fetchPageText(type: Class<*>): Method? = type.methods.firstOrNull { method ->
        method.name == "fetchPageText" && when (method.parameterTypes.size) {
            1 -> method.parameterTypes[0].isAssignableFrom(Page::class.java)
            2 -> method.parameterTypes[0].isAssignableFrom(Page::class.java) &&
                Continuation::class.java.isAssignableFrom(method.parameterTypes[1])
            else -> false
        }
    }

    class NovelSource(val source: Source, val reader: PageTextReader)

    /** An extension's sources split by route; [notLoaded] pairs a source with its reason. */
    class Split(
        val manga: List<Source>,
        val novels: List<NovelSource>,
        val notLoaded: List<Pair<Source, String>>,
    )

    fun split(sources: List<Source>): Split {
        val manga = mutableListOf<Source>()
        val novels = mutableListOf<NovelSource>()
        val notLoaded = mutableListOf<Pair<Source, String>>()
        sources.forEach { source ->
            when (val route = route(source)) {
                TsundokuRoute.Manga -> manga += source
                is TsundokuRoute.Novels -> novels += NovelSource(source, route.reader)
                is TsundokuRoute.NotLoaded -> notLoaded += source to route.reason
            }
        }
        return Split(manga, novels, notLoaded)
    }

    /**
     * What a chapter's text becomes for the reader: HTML (a `<` before the first letter) goes on as it is, plain text
     * becomes one `<p>` per blank-line block.
     */
    fun toHtml(text: String): String {
        val firstLetter = text.indexOfFirst { it.isLetter() }
        val lt = text.indexOf('<')
        if (lt >= 0 && (firstLetter < 0 || lt < firstLetter)) return text
        return text.split(Regex("\\r?\\n[ \\t]*\\r?\\n")).map { it.trim() }.filter { it.isNotEmpty() }
            .joinToString("\n") { "<p>${escape(it)}</p>" }
    }

    private fun escape(text: String) = text.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;")
}
