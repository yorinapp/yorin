package mihon.feature.translation

import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import mihon.feature.media.core.SubtitleDocument
import mihon.feature.media.core.SubtitleFormat
import mihon.feature.media.core.SubtitleParser
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationContentKind
import yorin.core.translation.TranslationEngine
import yorin.core.translation.TranslationFailure
import yorin.core.translation.TranslationFormat
import yorin.core.translation.TranslationSegments
import yorin.core.translation.TranslationSubtitleFile
import java.io.File
import java.security.MessageDigest

/** A translated file so far: [text] holds every cue translated up to now, [upToMs] is how far it reaches. */
class SubtitleTranslationUpdate(
    val text: String,
    val format: SubtitleFormat,
    val upToMs: Long,
    val complete: Boolean,
)

class SubtitleTranslationOutcome(val complete: Boolean, val failure: TranslationFailure?, val upToMs: Long)

/**
 * Translates a subtitle file cue by cue starting at the playing position, then from the start up to it. The file
 * comes back in its own format with timings and styling kept (README, "Subtitle files"); cues not reached yet are
 * empty, so a partial file never shows another language mixed in.
 */
class SubtitleTranslations(
    private val engine: TranslationEngine,
    private val filesDir: File,
) {
    /** Text of a MicroDVD file has no SRT/VTT/ASS structure: written out as SRT first. */
    private fun normalize(text: String): Pair<String, TranslationFormat> = when (SubtitleParser.detectFormat(text)) {
        SubtitleFormat.SRT -> text to TranslationFormat.SRT
        SubtitleFormat.VTT -> text to TranslationFormat.VTT
        SubtitleFormat.ASS -> text to TranslationFormat.ASS
        SubtitleFormat.MICRODVD -> toSrt(SubtitleParser.parse(text)) to TranslationFormat.SRT
    }

    suspend fun translate(
        raw: String,
        positionMs: Long,
        config: TranslationConfig,
        onUpdate: suspend (SubtitleTranslationUpdate) -> Unit,
    ): SubtitleTranslationOutcome {
        val (text, format) = normalize(raw)
        val outFormat = when (format) {
            TranslationFormat.VTT -> SubtitleFormat.VTT
            TranslationFormat.ASS -> SubtitleFormat.ASS
            else -> SubtitleFormat.SRT
        }
        val file = TranslationSubtitleFile(text, format)
        val cues = file.cues
        val n = cues.size
        if (n == 0) return SubtitleTranslationOutcome(false, null, 0)
        val timings = timings(file, n)
        val segments = cues.map { TranslationSegments.protect(it, format) }
        val start = (0 until n).firstOrNull { (timings[it]?.second ?: 0) >= positionMs } ?: 0
        val order = (start until n) + (0 until start)
        val restored = arrayOfNulls<String>(n)
        val lock = Mutex()
        suspend fun emit(complete: Boolean) {
            val prefix = order.indexOfFirst { restored[it] == null }.let { if (it < 0) n else it }
            val upTo = if (prefix == 0) 0L else order.take(prefix).maxOf { timings[it]?.second ?: 0L }
            onUpdate(
                SubtitleTranslationUpdate(
                    file.write(List(n) { restored[it] ?: "" }),
                    outFormat,
                    upTo,
                    complete,
                ),
            )
        }
        val before = (maxOf(0, start - 3) until start).map { segments[it].text }
        val result = engine.translate(
            order.map { segments[it].text },
            config,
            TranslationContentKind.SUBTITLES,
            context = before,
        ) { done ->
            lock.withLock {
                done.forEach { (k, v) ->
                    order[k].let { i ->
                        restored[i] =
                            TranslationSegments.restore(segments[i], v, format)
                    }
                }
                emit(false)
            }
        }
        val allDone = result.complete
        if (allDone) lock.withLock { emit(true) }
        val prefix = result.prefix
        val upTo = if (prefix == 0) 0L else order.take(prefix).maxOf { timings[it]?.second ?: 0L }
        return SubtitleTranslationOutcome(allDone, result.failure, if (allDone) Long.MAX_VALUE else upTo)
    }

    /** The start and end of every cue, found by writing a marker into each and parsing the file back. */
    private fun timings(file: TranslationSubtitleFile, n: Int): Map<Int, Pair<Long, Long>> {
        val doc = SubtitleParser.parse(file.write(List(n) { "Q$it" }))
        return doc.cues.mapNotNull { c ->
            c.text.removePrefix("Q").toIntOrNull()?.let { it to (c.startMs to c.endMs) }
        }.toMap()
    }

    private fun toSrt(doc: SubtitleDocument): String = doc.cues.withIndex().joinToString(
        "\n\n",
        postfix = "\n",
    ) { (i, c) ->
        "${i + 1}\n${stamp(c.startMs)} --> ${stamp(c.endMs)}\n${c.text}"
    }

    private fun stamp(ms: Long) = "%02d:%02d:%02d,%03d".format(
        ms / 3_600_000,
        ms / 60_000 % 60,
        ms / 1000 % 60,
        ms % 1000,
    )

    private fun dir(episodeKey: String) = File(filesDir, "translated_subtitles/" + sha(episodeKey))

    /** Keeps a finished translation so the episode plays it offline next time. */
    fun save(episodeKey: String, target: String, format: SubtitleFormat, text: String) {
        val d = dir(episodeKey)
        d.mkdirs()
        File(d, "$target.${format.raw}").writeText(text)
    }

    /** The target language and file text of every translation saved for the episode. */
    fun saved(episodeKey: String): List<Pair<String, String>> =
        dir(episodeKey).listFiles().orEmpty().filter { it.isFile }.sortedBy { it.name }
            .map { it.nameWithoutExtension to it.readText() }

    fun forget(episodeKey: String) {
        dir(episodeKey).deleteRecursively()
    }

    private fun sha(s: String) = MessageDigest.getInstance("SHA-256").digest(s.toByteArray())
        .joinToString("") { "%02x".format(it) }.take(24)
}
