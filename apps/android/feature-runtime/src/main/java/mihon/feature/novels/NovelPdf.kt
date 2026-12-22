package mihon.feature.novels

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put

/** A PDF's position, as desktop's `pdf.ts` keeps it: the locator `{"chapter": <chapterKey>, "page": n}` and `(n + 1) / total`. */
object NovelPdf {
    private val json = Json

    /** The locator JSON the reader saves; [chapterKey] is the chapter's id as text (as on desktop). */
    fun locator(chapterKey: String, page: Int): String = buildJsonObject {
        put("chapter", chapterKey)
        put("page", page.coerceAtLeast(0))
    }.toString()

    /** The saved page index, kept inside the document; the first page when there is none (or it is unreadable). */
    fun pageFromLocator(locator: String?, total: Int): Int {
        val page = runCatching { (json.parseToJsonElement(locator ?: return 0) as? JsonObject)?.get("page") }
            .getOrNull()
            ?.let { it as? JsonPrimitive }
            ?.takeIf { !it.isString }
            ?.doubleOrNull
            ?.takeIf { it.isFinite() }
            ?.let { Math.floor(it).toInt() }
            ?: 0
        return clampPage(page, total)
    }

    fun clampPage(page: Int, total: Int): Int = page.coerceIn(0, (total - 1).coerceAtLeast(0))

    /** `(page + 1) / total`, 0 for an empty document. */
    fun progress(page: Int, total: Int): Double =
        if (total <= 0) 0.0 else ((clampPage(page, total) + 1).toDouble() / total).coerceAtMost(1.0)
}
