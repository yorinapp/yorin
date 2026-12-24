package yorin.core.translation

/**
 * Whitespace, trimming and lengths as the translation contract defines them
 * (`contracts/fixtures/translation/README.md`, "Common rules").
 */
object TranslationText {
    /** The contract's whitespace set (not [Char.isWhitespace]). */
    fun isWs(c: Int): Boolean = when (c) {
        0x09, 0x0A, 0x0B, 0x0C, 0x0D, 0x20, 0xA0, 0x3000, 0xFEFF -> true
        else -> false
    }

    fun trim(s: String): String {
        val u = s.codePoints().toArray()
        var a = 0
        var b = u.size
        while (a < b && isWs(u[a])) a++
        while (b > a && isWs(u[b - 1])) b--
        return string(u, a, b)
    }

    fun normalizeNewlines(s: String): String = s.replace("\r\n", "\n").replace("\r", "\n")

    /** Length in Unicode code points. */
    fun length(s: String): Int = s.codePointCount(0, s.length)

    internal fun string(u: IntArray, from: Int = 0, to: Int = u.size): String {
        val sb = StringBuilder()
        for (i in from until to) sb.appendCodePoint(u[i])
        return sb.toString()
    }
}

/** What a raw text is: a subtitle cue (`srt`, `vtt`, `ass`), a novel block (`html`) or balloon text (`plain`). */
enum class TranslationFormat(val id: String) {
    SRT("srt"),
    VTT("vtt"),
    ASS("ass"),
    HTML("html"),
    PLAIN("plain"),
    ;

    /** How a `\n` of segment text is written back. */
    val lineBreak: String
        get() = when (this) {
            ASS -> "\\N"
            HTML -> "<br>"
            else -> "\n"
        }

    companion object {
        fun of(name: String): TranslationFormat? = if (name == "ssa") ASS else entries.firstOrNull { it.id == name }
    }
}

/** The text a translator sees (tags as `\u27E6n\u27E7` placeholders) with what goes around it. */
data class TranslationSegment(
    val text: String = "",
    val prefix: String = "",
    val suffix: String = "",
    val tags: List<String> = emptyList(),
)

/** Cue and block text to segments and back (README, "Segments"). */
object TranslationSegments {
    const val PLACEHOLDER_OPEN = 0x27E6
    const val PLACEHOLDER_CLOSE = 0x27E7

    private enum class Kind { TEXT, TAG, BREAK }

    private class Unit(val kind: Kind, val raw: String, val ch: Int)

    private val entities = listOf(
        "&amp;" to '&'.code,
        "&lt;" to '<'.code,
        "&gt;" to '>'.code,
        "&quot;" to '"'.code,
        "&#39;" to '\''.code,
        "&apos;" to '\''.code,
        "&nbsp;" to 0xA0,
    )

    private fun lower(c: Int): Int = if (c in 65..90) c + 32 else c
    private fun isAsciiLetter(c: Int): Boolean = c in 65..90 || c in 97..122
    private fun isAsciiDigit(c: Int): Boolean = c in 48..57

    private fun startsAt(s: IntArray, i: Int, pat: String, ci: Boolean = false): Boolean {
        val p = pat.codePoints().toArray()
        if (i + p.size > s.size) return false
        for (k in p.indices) {
            val c = if (ci) lower(s[i + k]) else s[i + k]
            if (c != p[k]) return false
        }
        return true
    }

    private fun nameEnds(s: IntArray, k: Int): Boolean =
        k < s.size && s[k] in intArrayOf('>'.code, ' '.code, '\t'.code, '\n'.code, '/'.code)

    private fun removeElement(s: IntArray, name: String): IntArray {
        val open = "<$name"
        val close = "</$name>"
        val out = ArrayList<Int>(s.size)
        var i = 0
        while (i < s.size) {
            if (startsAt(s, i, open, ci = true) && nameEnds(s, i + open.length)) {
                var j = i + open.length
                var end = -1
                while (j < s.size) {
                    if (startsAt(s, j, close, ci = true)) {
                        end = j + close.length
                        break
                    }
                    j++
                }
                if (end >= 0) {
                    i = end
                    continue
                }
                for (k in i until s.size) out.add(s[k])
                return out.toIntArray()
            }
            out.add(s[i])
            i++
        }
        return out.toIntArray()
    }

    private fun removeTag(s: IntArray, name: String): IntArray {
        val out = ArrayList<Int>(s.size)
        var i = 0
        outer@ while (i < s.size) {
            if (s[i] == '<'.code) {
                for (pre in listOf("<$name", "</$name")) {
                    val k = i + pre.length
                    if (startsAt(s, i, pre, ci = true) && nameEnds(s, k)) {
                        val e = (k until s.size).firstOrNull { s[it] == '>'.code }
                        if (e != null) {
                            i = e + 1
                            continue@outer
                        }
                    }
                }
            }
            out.add(s[i])
            i++
        }
        return out.toIntArray()
    }

    private fun tokenize(raw: String, format: TranslationFormat): List<Unit> {
        var s = raw.codePoints().toArray()
        if (format == TranslationFormat.HTML) {
            s = removeElement(s, "rt")
            s = removeElement(s, "rp")
            s = removeTag(s, "ruby")
        }
        val n = s.size
        val units = ArrayList<Unit>()
        fun slice(a: Int, b: Int) = TranslationText.string(s, a, b)
        var i = 0
        while (i < n) {
            val c = s[i]
            when (format) {
                TranslationFormat.SRT, TranslationFormat.VTT -> {
                    if (c == '\n'.code) {
                        units += Unit(Kind.BREAK, "\n", '\n'.code)
                        i++
                        continue
                    }
                    if (c == '<'.code && i + 1 < n &&
                        (isAsciiLetter(s[i + 1]) || s[i + 1] == '/'.code || isAsciiDigit(s[i + 1]))
                    ) {
                        var e = i + 1
                        while (e < n && s[e] != '<'.code && s[e] != '>'.code && s[e] != '\n'.code) e++
                        if (e < n && s[e] == '>'.code) {
                            units += Unit(Kind.TAG, slice(i, e + 1), 0)
                            i = e + 1
                            continue
                        }
                    }
                    if (c == '{'.code && i + 1 < n && s[i + 1] == '\\'.code) {
                        var e = i + 1
                        while (e < n && s[e] != '{'.code && s[e] != '}'.code && s[e] != '\n'.code) e++
                        if (e < n && s[e] == '}'.code) {
                            units += Unit(Kind.TAG, slice(i, e + 1), 0)
                            i = e + 1
                            continue
                        }
                    }
                }
                TranslationFormat.ASS -> {
                    if (c == '{'.code) {
                        var e = i + 1
                        while (e < n && s[e] != '{'.code && s[e] != '}'.code) e++
                        if (e < n && s[e] == '}'.code) {
                            units += Unit(Kind.TAG, slice(i, e + 1), 0)
                            i = e + 1
                            continue
                        }
                    }
                    if (c == '\\'.code && i + 1 < n) {
                        val d = s[i + 1]
                        if (d == 'N'.code) {
                            units += Unit(Kind.BREAK, "\\N", '\n'.code)
                            i += 2
                            continue
                        }
                        if (d == 'n'.code || d == 'h'.code) {
                            units += Unit(Kind.TAG, slice(i, i + 2), 0)
                            i += 2
                            continue
                        }
                    }
                    if (c == '\n'.code) {
                        units += Unit(Kind.BREAK, "\n", '\n'.code)
                        i++
                        continue
                    }
                }
                TranslationFormat.HTML -> {
                    if (c == '<'.code) {
                        val e = (i + 1 until n).firstOrNull { s[it] == '>'.code }
                        val lt = (i + 1 until n).firstOrNull { s[it] == '<'.code }
                        if (e != null && e > i + 1 && (lt == null || lt > e)) {
                            val tag = slice(i, e + 1)
                            val innerArr = (i + 1 until e).map { s[it] }.filter { it != ' '.code }.map(::lower)
                            val inner = TranslationText.trim(TranslationText.string(innerArr.toIntArray()))
                            units += if (inner == "br" || inner == "br/") {
                                Unit(Kind.BREAK, tag, '\n'.code)
                            } else {
                                Unit(Kind.TAG, tag, 0)
                            }
                            i = e + 1
                            continue
                        }
                    }
                    if (c == '&'.code) {
                        val hit = entities.firstOrNull { startsAt(s, i, it.first) }
                        if (hit != null) {
                            units += Unit(Kind.TEXT, hit.first, hit.second)
                            i += hit.first.length
                            continue
                        }
                    }
                    if (c == '\n'.code) {
                        units += Unit(Kind.TEXT, "\n", ' '.code)
                        i++
                        continue
                    }
                }
                TranslationFormat.PLAIN -> {
                    if (c == '\n'.code) {
                        units += Unit(Kind.BREAK, "\n", '\n'.code)
                        i++
                        continue
                    }
                }
            }
            units += Unit(Kind.TEXT, TranslationText.string(intArrayOf(c)), c)
            i++
        }
        return units
    }

    private fun isDrawing(units: List<Unit>): Boolean = units.any { u ->
        if (u.kind != Kind.TAG || !u.raw.startsWith("{")) return@any false
        val c = u.raw.codePoints().toArray()
        (0 until c.size - 2).any { c[it] == '\\'.code && c[it + 1] == 'p'.code && c[it + 2] in '1'.code..'9'.code }
    }

    /** One cue or block to a segment. */
    fun protect(raw: String, format: TranslationFormat): TranslationSegment {
        val units = tokenize(raw, format)
        if (format == TranslationFormat.ASS && isDrawing(units)) return TranslationSegment(prefix = raw)
        fun edge(u: Unit) = u.kind != Kind.TEXT || TranslationText.isWs(u.ch)
        var a = 0
        var b = units.size
        while (a < b && edge(units[a])) a++
        while (b > a && edge(units[b - 1])) b--
        val prefix = units.subList(0, a).joinToString("") { it.raw }
        val suffix = units.subList(b, units.size).joinToString("") { it.raw }
        val text = StringBuilder()
        val tags = ArrayList<String>()
        var i = a
        while (i < b) {
            if (units[i].kind == Kind.TAG) {
                val run = StringBuilder()
                while (i < b && units[i].kind == Kind.TAG) {
                    run.append(units[i].raw)
                    i++
                }
                tags += run.toString()
                text.appendCodePoint(PLACEHOLDER_OPEN).append(tags.size).appendCodePoint(PLACEHOLDER_CLOSE)
                continue
            }
            text.appendCodePoint(units[i].ch)
            i++
        }
        if (text.isEmpty()) return TranslationSegment(prefix = prefix + suffix)
        return TranslationSegment(text.toString(), prefix, suffix, tags)
    }

    private fun placeholders(t: IntArray): List<Triple<Int, Int, Int>> {
        val out = ArrayList<Triple<Int, Int, Int>>()
        var i = 0
        while (true) {
            val j = (i until t.size).firstOrNull { t[it] == PLACEHOLDER_OPEN } ?: return out
            var k = j + 1
            while (k < t.size && TranslationText.isWs(t[k])) k++
            val d = k
            while (k < t.size && isAsciiDigit(t[k])) k++
            val digits = TranslationText.string(t, d, k)
            while (k < t.size && TranslationText.isWs(t[k])) k++
            if (digits.isNotEmpty() && k < t.size && t[k] == PLACEHOLDER_CLOSE) {
                out += Triple(j, k + 1, digits.toIntOrNull() ?: Int.MAX_VALUE)
                i = k + 1
            } else {
                i = j + 1
            }
        }
    }

    private fun htmlEscape(s: String): String =
        s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;").replace("\u00A0", "&nbsp;")

    /** A translation back into the cue or block's raw form. */
    fun restore(segment: TranslationSegment, translated: String, format: TranslationFormat): String {
        if (segment.text.isEmpty()) return segment.prefix + segment.suffix
        var t = TranslationText.trim(TranslationText.normalizeNewlines(translated))
            .split("\n")
            .filter { TranslationText.trim(it).isNotEmpty() }
            .joinToString("\n")
        if (t.isEmpty()) t = segment.text
        val chars = t.codePoints().toArray()
        val found = placeholders(chars)
        val count = segment.tags.size
        val complete = (1..count).all { id -> found.any { it.third == id } }
        fun emit(a: Int, b: Int): String {
            var s = TranslationText.string(chars, a, b)
            if (format == TranslationFormat.HTML) s = htmlEscape(s)
            return s.replace("\n", format.lineBreak)
        }
        val out = StringBuilder()
        val used = HashSet<Int>()
        var pos = 0
        for ((s, e, id) in found) {
            out.append(emit(pos, s))
            if (complete && id in 1..count && used.add(id)) out.append(segment.tags[id - 1])
            pos = e
        }
        out.append(emit(pos, chars.size))
        return segment.prefix + out + segment.suffix
    }
}
