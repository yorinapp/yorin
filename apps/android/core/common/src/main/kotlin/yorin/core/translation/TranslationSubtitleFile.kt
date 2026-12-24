package yorin.core.translation

/**
 * A whole SRT, WebVTT or ASS/SSA file: raw cue texts out, translated ones back in, everything else (timings, styles,
 * headers) verbatim. README, "Subtitle files".
 */
class TranslationSubtitleFile(text: String, format: TranslationFormat) {
    private sealed interface Block {
        data class Cue(val head: List<String>, val text: String) : Block
        data class Other(val lines: List<String>) : Block
    }

    private val ass = format == TranslationFormat.ASS
    private val blocks: List<Block>

    init {
        val t = TranslationText.normalizeNewlines(text.removePrefix("\uFEFF"))
        blocks = if (ass) parseAss(t) else parseBlocks(t)
    }

    /** The raw text of every cue, in file order. */
    val cues: List<String> get() = blocks.filterIsInstance<Block.Cue>().map { it.text }

    /** The file with each cue's text replaced by [texts] (one per cue; missing ones keep theirs). */
    fun write(texts: List<String>): String {
        var next = 0
        val parts = blocks.map { b ->
            when (b) {
                is Block.Cue -> {
                    val t = texts.getOrNull(next) ?: b.text
                    next++
                    if (ass) {
                        b.head[0] + t
                    } else {
                        (if (t.isEmpty()) b.head else b.head + t.split("\n")).joinToString("\n")
                    }
                }
                is Block.Other -> b.lines.joinToString("\n")
            }
        }
        return if (ass) parts.joinToString("\n") else parts.joinToString("\n\n") + "\n"
    }

    private fun parseBlocks(t: String): List<Block> {
        val groups = ArrayList<List<String>>()
        var cur = ArrayList<String>()
        for (line in t.split("\n")) {
            if (TranslationText.trim(line).isEmpty()) {
                if (cur.isNotEmpty()) {
                    groups += cur
                    cur = ArrayList()
                }
            } else {
                cur += line
            }
        }
        if (cur.isNotEmpty()) groups += cur
        return groups.map { lines ->
            val i = lines.indexOfFirst { "-->" in it }
            if (i >= 0) {
                Block.Cue(lines.subList(0, i + 1), lines.subList(i + 1, lines.size).joinToString("\n"))
            } else {
                Block.Other(lines)
            }
        }
    }

    private fun parseAss(t: String): List<Block> {
        var section = ""
        var fields = 10
        val out = ArrayList<Block>()
        for (line in t.split("\n")) {
            val st = TranslationText.trim(line)
            if (st.startsWith("[")) {
                section = st.lowercase()
                out += Block.Other(listOf(line))
                continue
            }
            if (section == "[events]" && st.lowercase().startsWith("format:")) {
                fields = st.substring(7).count { it == ',' } + 1
                out += Block.Other(listOf(line))
                continue
            }
            if (section == "[events]" && line.startsWith("Dialogue:")) {
                var commas = 0
                var cut = -1
                for (i in line.indices) {
                    if (line[i] == ',') {
                        commas++
                        if (commas == fields - 1) {
                            cut = i + 1
                            break
                        }
                    }
                }
                if (cut >= 0) {
                    out += Block.Cue(listOf(line.substring(0, cut)), line.substring(cut))
                    continue
                }
            }
            out += Block.Other(listOf(line))
        }
        return out
    }
}
