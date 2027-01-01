package mihon.feature.translation

import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.setValue
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import yorin.core.translation.TranslationBookBlock
import yorin.core.translation.TranslationBookSegment
import yorin.core.translation.TranslationBooks
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationContentKind
import yorin.core.translation.TranslationEngine
import yorin.core.translation.TranslationFailure
import yorin.core.translation.TranslationFormat
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationSegments

/** What the web reader gives and takes: its blocks, and the translated HTML of some of them. */
interface BookPage {
    suspend fun blocks(): List<TranslationBookBlock>
    fun apply(translated: Map<Int, String>, show: String, rtl: Boolean)
}

/** [show] is `original`, `translated` or `both` (side by side); [upTo] is the last paragraph of the run so far. */
data class BookTranslationState(
    val running: Boolean = false,
    val active: Boolean = false,
    val show: String = "translated",
    val upTo: Int = 0,
    val total: Int = 0,
    val complete: Boolean = false,
    val failure: TranslationFailure.Kind? = null,
    val failureMessage: String? = null,
)

/**
 * Translates the open chapter's blocks in the web reader: the paragraph being read and a few ahead first, then the
 * rest of the chapter in order, writing each result into the page as it comes (README, "Books").
 */
class BookTranslation(
    private val engine: TranslationEngine,
    initialShow: String,
    private val ahead: () -> Int,
    private val scope: CoroutineScope,
    private val page: BookPage,
) {
    var state by mutableStateOf(BookTranslationState(show = initialShow))
        private set

    private var job: Job? = null
    private var blocks: List<TranslationBookBlock> = emptyList()
    private val translated = LinkedHashMap<Int, String>()
    private var position = 0
    private var lastConfig: TranslationConfig? = null
    private var restartOnPosition = false
    private val lock = Mutex()

    /** The reader moved to [block]. */
    fun onPosition(block: Int) {
        position = block
        if (restartOnPosition) {
            restartOnPosition = false
            lastConfig?.let { start(it) }
        }
    }

    /** A new chapter is open: what was translated belongs to the old one; a running mode carries over. */
    fun onChapterOpened() {
        job?.cancel()
        blocks = emptyList()
        translated.clear()
        val keep = state.active
        state =
            state.copy(running = false, upTo = 0, total = 0, complete = false, failure = null, failureMessage = null)
        restartOnPosition = keep
    }

    fun start(config: TranslationConfig) {
        lastConfig = config
        job?.cancel()
        state = state.copy(active = true, running = true, complete = false, failure = null, failureMessage = null)
        job = scope.launch {
            if (blocks.isEmpty()) {
                blocks = page.blocks()
                translated.clear()
            }
            val segments = TranslationBooks.segments(blocks)
            val order = blocks.map { it.index }
                .filter { segments[it].segment != null }
                .let { all -> all.filter { it >= position } + all.filter { it < position } }
            state = state.copy(total = order.size)
            val window = TranslationBooks.aheadWindow(blocks, position, translated.keys, ahead())
            val failure = run(window, segments, config) ?: run(order.filter { it !in translated }, segments, config)
            publish(failure)
        }
    }

    private suspend fun run(
        indices: List<Int>,
        segments: List<TranslationBookSegment>,
        config: TranslationConfig,
    ): TranslationFailure? {
        if (indices.isEmpty()) return null
        val result = engine.translate(
            indices.map { segments[it].segment!!.text },
            config,
            TranslationContentKind.BOOK,
        ) { done ->
            lock.withLock {
                val fresh = done.mapKeys { indices[it.key] }.mapValues { (i, v) ->
                    TranslationSegments.restore(segments[i].segment!!, v, TranslationFormat.HTML)
                }
                translated.putAll(fresh)
                page.apply(fresh, state.show, rtl(config.target))
                publish(null)
            }
        }
        return result.failure
    }

    private fun publish(failure: TranslationFailure?) {
        val untranslated = blocks.any { b ->
            b.tag != "img" && b.tag != "hr" && b.text.isNotBlank() && b.index !in translated
        }
        val upTo = (translated.keys.maxOrNull() ?: -1) + 1
        state = state.copy(
            running = failure == null && untranslated && job?.isActive == true,
            upTo = upTo,
            complete = !untranslated && failure == null,
            failure = failure?.kind,
            failureMessage = failure?.message,
        )
    }

    fun stop() {
        job?.cancel()
        restartOnPosition = false
        state = state.copy(running = false, active = false)
    }

    /** The page drew its blocks again (a setting changed the text): put the translations back. */
    fun reapply() {
        if (translated.isEmpty()) return
        page.apply(translated.toMap(), state.show, rtl(lastConfig?.target ?: ""))
    }

    fun setShow(show: String) {
        state = state.copy(show = show)
        val config = lastConfig
        page.apply(translated.toMap(), show, rtl(config?.target ?: ""))
    }

    private fun rtl(target: String) = TranslationLanguages.language(target)?.rtl == true

    companion object {
        /** The blocks the reader has, from the page's `JSON.stringify` answer. */
        fun parseBlocks(json: String): List<TranslationBookBlock> =
            Json.parseToJsonElement(json).jsonArray.map {
                val o = it.jsonObject
                TranslationBookBlock(
                    o.getValue("index").jsonPrimitive.content.toInt(),
                    o.getValue("tag").jsonPrimitive.content,
                    o.getValue("text").jsonPrimitive.content,
                    o.getValue("html").jsonPrimitive.content,
                )
            }

        const val BLOCKS_JS =
            "JSON.stringify(((window.novelReader&&window.novelReader.reader)||{blocks:[]}).blocks" +
                ".map(function(b){return {index:b.index,tag:b.tag,text:b.text,html:b.html}}))"

        /** Puts [translated] (block index to HTML) into the page for [show]; the original is kept on the element. */
        fun applyJs(translated: Map<Int, String>, show: String, rtl: Boolean): String {
            val data = JsonObject(translated.mapKeys { it.key.toString() }.mapValues { JsonPrimitive(it.value) })
            return "(function(d,show,rtl){var r=window.novelReader&&window.novelReader.reader;if(!r)return;" +
                "for(var k in d){var el=r.blockEls[+k];if(!el)continue;" +
                "if(el.__orig===undefined)el.__orig=el.innerHTML;" +
                "var t=d[k];" +
                "if(show==='original')el.innerHTML=el.__orig;" +
                "else if(show==='both')el.innerHTML=t+'<span class=\"yorin-tr\" style=\"display:block;opacity:.6;" +
                "margin-top:.4em\">'+el.__orig+'</span>';" +
                "else el.innerHTML=t;" +
                "if(rtl&&show!=='original')el.setAttribute('dir','rtl');else el.removeAttribute('dir');}" +
                "r.relayout(true);})($data, '$show', $rtl);"
        }
    }
}
