package mihon.feature.novels

import java.io.ByteArrayOutputStream
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.channels.FileChannel
import java.util.zip.InflaterInputStream

/** One bookmark of a PDF: its title, the page it opens (0-based) and how deep it sits. */
data class PdfOutlineEntry(val title: String, val page: Int, val level: Int)

/**
 * Reads a PDF's outline (bookmarks) without a PDF library, because `PdfRenderer` has no outline API. It follows the
 * cross-reference tables or streams and object streams (Flate only); an encrypted or damaged file yields no entries.
 */
object PdfOutline {
    private const val MAX_ENTRIES = 5000
    private const val MAX_DEPTH = 12

    fun read(file: File): List<PdfOutlineEntry> = runCatching {
        RandomAccessFile(file, "r").use { raf ->
            val buffer = raf.channel.map(FileChannel.MapMode.READ_ONLY, 0, raf.length())
            read(buffer)
        }
    }.getOrDefault(emptyList())

    internal fun read(bytes: ByteArray): List<PdfOutlineEntry> =
        runCatching { read(ByteBuffer.wrap(bytes)) }.getOrDefault(emptyList())

    private fun read(buffer: ByteBuffer): List<PdfOutlineEntry> {
        val doc = Doc(buffer)
        doc.loadXref()
        val trailer = doc.trailer ?: return emptyList()
        if (trailer.containsKey("Encrypt")) return emptyList()
        val root = doc.dict(trailer["Root"]) ?: return emptyList()
        val first = (doc.dict(root["Outlines"]) ?: return emptyList())["First"] ?: return emptyList()
        val pages by lazy { doc.pageNumbers(root["Pages"]) }
        val out = ArrayList<PdfOutlineEntry>()
        val seen = HashSet<Int>()

        fun walk(start: Any?, level: Int) {
            var item = start
            while (item is Ref && out.size < MAX_ENTRIES && seen.add(item.num)) {
                val node = doc.dict(item) ?: return
                val page = doc.destinationPage(node, root, pages)
                val title = (doc.resolve(node["Title"]) as? PdfString)?.text().orEmpty().trim()
                if (title.isNotEmpty() && page >= 0) out += PdfOutlineEntry(title, page, level)
                if (level < MAX_DEPTH) walk(node["First"], level + 1)
                item = node["Next"]
            }
        }
        walk(first, 0)
        return out
    }

    private class Name(val value: String)

    private data class Ref(val num: Int)

    private class Keyword(val text: String)

    private class PdfString(val bytes: ByteArray) {
        fun text(): String = when {
            bytes.size >= 2 && bytes[0] == 0xFE.toByte() && bytes[1] == 0xFF.toByte() ->
                String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
            bytes.size >= 2 && bytes[0] == 0xFF.toByte() && bytes[1] == 0xFE.toByte() ->
                String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
            bytes.size >= 3 && bytes[0] == 0xEF.toByte() && bytes[1] == 0xBB.toByte() && bytes[2] == 0xBF.toByte() ->
                String(bytes, 3, bytes.size - 3, Charsets.UTF_8)
            else -> String(bytes, Charsets.ISO_8859_1)
        }
    }

    private class Stream(val dict: Map<String, Any?>, val start: Int, val length: Int)

    private sealed interface Entry {
        data class At(val offset: Int) : Entry
        data class InStream(val stream: Int, val index: Int) : Entry
    }

    private fun isWhite(b: Int) = b == 0 || b == 9 || b == 10 || b == 12 || b == 13 || b == 32

    private fun isDelimiter(b: Int) = b.toChar() in "()<>[]{}/%"

    private class Reader(val buf: ByteBuffer, var pos: Int = 0) {
        val limit get() = buf.limit()

        fun peek(at: Int = pos): Int = if (at in 0 until limit) buf.get(at).toInt() and 0xFF else -1

        fun skipWhite() {
            while (pos < limit) {
                val b = peek()
                if (isWhite(b)) {
                    pos++
                } else if (b == '%'.code) {
                    while (pos < limit && peek() != 10 && peek() != 13) pos++
                } else {
                    return
                }
            }
        }

        fun matches(word: String, at: Int = pos): Boolean = word.indices.all { peek(at + it) == word[it].code }

        fun readInt(): Int? {
            skipWhite()
            val start = pos
            while (peek() in '0'.code..'9'.code) pos++
            return if (pos > start) {
                String(ByteArray(pos - start) { buf.get(start + it) }).toIntOrNull()
            } else {
                null
            }
        }

        fun readObject(depth: Int = 0): Any? {
            if (depth > 64) return null
            skipWhite()
            val b = peek()
            return when {
                b < 0 -> Keyword("")
                b == '<'.code && peek(pos + 1) == '<'.code -> readDictionary(depth)
                b == '<'.code -> readHex()
                b == '['.code -> {
                    pos++
                    val list = ArrayList<Any?>()
                    while (true) {
                        skipWhite()
                        if (peek() == ']'.code) {
                            pos++
                            break
                        }
                        val item = readObject(depth + 1)
                        if (item is Keyword) break
                        list += item
                    }
                    list
                }
                b == '('.code -> readLiteral()
                b == '/'.code -> readName()
                b == '+'.code || b == '-'.code || b == '.'.code || b in '0'.code..'9'.code -> readNumber()
                else -> readKeyword()
            }
        }

        private fun readDictionary(depth: Int): Map<String, Any?> {
            pos += 2
            val map = HashMap<String, Any?>()
            while (true) {
                skipWhite()
                if (peek() == '>'.code && peek(pos + 1) == '>'.code) {
                    pos += 2
                    break
                }
                val key = readObject(depth + 1)
                if (key is Keyword) break
                if (key !is Name) continue
                val value = readObject(depth + 1)
                if (value is Keyword) break
                map[key.value] = value
            }
            return map
        }

        private fun readHex(): PdfString {
            pos++
            val out = ByteArrayOutputStream()
            var high = -1
            while (pos < limit) {
                val c = peek()
                pos++
                if (c == '>'.code) break
                val v = Character.digit(c, 16)
                if (v < 0) continue
                if (high < 0) {
                    high = v
                } else {
                    out.write(high * 16 + v)
                    high = -1
                }
            }
            if (high >= 0) out.write(high * 16)
            return PdfString(out.toByteArray())
        }

        private fun readLiteral(): PdfString {
            pos++
            val out = ByteArrayOutputStream()
            var depth = 1
            while (pos < limit) {
                val c = peek()
                pos++
                when (c) {
                    '('.code -> {
                        depth++
                        out.write(c)
                    }
                    ')'.code -> {
                        if (--depth == 0) break
                        out.write(c)
                    }
                    '\\'.code -> {
                        val e = peek()
                        pos++
                        when (e) {
                            'n'.code -> out.write(10)
                            'r'.code -> out.write(13)
                            't'.code -> out.write(9)
                            'b'.code -> out.write(8)
                            'f'.code -> out.write(12)
                            13 -> if (peek() == 10) pos++
                            10 -> Unit
                            in '0'.code..'7'.code -> {
                                var v = e - '0'.code
                                var n = 1
                                while (n < 3 && peek() in '0'.code..'7'.code) {
                                    v = v * 8 + (peek() - '0'.code)
                                    pos++
                                    n++
                                }
                                out.write(v and 0xFF)
                            }
                            else -> out.write(e)
                        }
                    }
                    else -> out.write(c)
                }
            }
            return PdfString(out.toByteArray())
        }

        private fun readName(): Name {
            pos++
            val sb = StringBuilder()
            while (pos < limit) {
                val c = peek()
                if (isWhite(c) || isDelimiter(c)) break
                pos++
                if (c == '#'.code) {
                    val high = Character.digit(peek(), 16)
                    val low = Character.digit(peek(pos + 1), 16)
                    if (high >= 0 && low >= 0) {
                        sb.append((high * 16 + low).toChar())
                        pos += 2
                        continue
                    }
                }
                sb.append(c.toChar())
            }
            return Name(sb.toString())
        }

        private fun readNumber(): Any? {
            val start = pos
            while (pos < limit && peek().toChar() in "+-.0123456789") pos++
            val text = String(ByteArray(pos - start) { buf.get(start + it) })
            if (text.all { it in '0'..'9' }) {
                val save = pos
                val gen = readInt()
                if (gen != null) {
                    skipWhite()
                    val after = peek(pos + 1)
                    if (peek() == 'R'.code && (after < 0 || isWhite(after) || isDelimiter(after))) {
                        pos++
                        return Ref(text.toInt())
                    }
                }
                pos = save
            }
            return text.toDoubleOrNull() ?: 0.0
        }

        private fun readKeyword(): Any? {
            val start = pos
            while (pos < limit && !isWhite(peek()) && !isDelimiter(peek())) pos++
            if (pos == start) pos++
            val text = String(ByteArray(pos - start) { buf.get(start + it) })
            return when (text) {
                "true" -> true
                "false" -> false
                "null" -> null
                else -> Keyword(text)
            }
        }
    }

    private class Doc(val buf: ByteBuffer) {
        private val xref = HashMap<Int, Entry>()
        private val cache = HashMap<Int, Any?>()
        private val objectStreams = HashMap<Int, Pair<ByteBuffer, List<Pair<Int, Int>>>>()
        var trailer: Map<String, Any?>? = null

        fun loadXref() {
            val tail = maxOf(0, buf.limit() - 2048)
            val r = Reader(buf)
            var start = -1
            for (i in buf.limit() - 9 downTo tail) {
                if (r.matches("startxref", i)) {
                    start = i
                    break
                }
            }
            if (start < 0) return
            r.pos = start + 9
            var offset: Int? = r.readInt()
            val visited = HashSet<Int>()
            while (offset != null && visited.add(offset)) {
                offset = loadSection(offset)
            }
        }

        /** Reads the table or stream at [offset]; returns the offset of the previous one. */
        private fun loadSection(offset: Int): Int? {
            val r = Reader(buf, offset)
            r.skipWhite()
            val dict: Map<String, Any?>
            if (r.matches("xref")) {
                r.pos += 4
                while (true) {
                    r.skipWhite()
                    if (r.matches("trailer")) {
                        r.pos += 7
                        break
                    }
                    val first = r.readInt() ?: return null
                    val count = r.readInt() ?: return null
                    for (i in 0 until count) {
                        val at = r.readInt() ?: return null
                        r.readInt()
                        r.skipWhite()
                        val flag = r.peek()
                        r.pos++
                        if (flag == 'n'.code) xref.putIfAbsent(first + i, Entry.At(at))
                    }
                }
                dict = r.readObject() as? Map<String, Any?> ?: return null
                (dict["XRefStm"] as? Double)?.let { loadSection(it.toInt()) }
            } else {
                val stream = readIndirect(r) as? Stream ?: return null
                dict = stream.dict
                val data = decode(stream) ?: return null
                readXrefStream(dict, data)
            }
            if (trailer == null && dict.containsKey("Root")) trailer = dict
            return (dict["Prev"] as? Double)?.toInt()
        }

        private fun readXrefStream(dict: Map<String, Any?>, data: ByteArray) {
            val w = (dict["W"] as? List<*>)?.map { (it as? Double)?.toInt() ?: 0 } ?: return
            if (w.size < 3) return
            val size = (dict["Size"] as? Double)?.toInt() ?: return
            val index = (dict["Index"] as? List<*>)?.map { (it as? Double)?.toInt() ?: 0 } ?: listOf(0, size)
            val row = w.sum()
            if (row == 0) return
            var p = 0
            fun field(width: Int, default: Long): Long {
                if (width == 0) return default
                var v = 0L
                repeat(width) { v = v * 256 + (data[p++].toLong() and 0xFF) }
                return v
            }
            for (s in index.chunked(2)) {
                if (s.size < 2) break
                for (i in 0 until s[1]) {
                    if (p + row > data.size) return
                    val type = field(w[0], 1)
                    val a = field(w[1], 0)
                    val b = field(w[2], 0)
                    val num = s[0] + i
                    when (type) {
                        1L -> xref.putIfAbsent(num, Entry.At(a.toInt()))
                        2L -> xref.putIfAbsent(num, Entry.InStream(a.toInt(), b.toInt()))
                    }
                }
            }
        }

        /** `n g obj <value> [stream ...]` at the reader's position. */
        private fun readIndirect(r: Reader): Any? {
            r.readInt() ?: return null
            r.readInt() ?: return null
            r.skipWhite()
            if (!r.matches("obj")) return null
            r.pos += 3
            val value = r.readObject()
            if (value !is Map<*, *>) return value
            @Suppress("UNCHECKED_CAST")
            val dict = value as Map<String, Any?>
            val save = r.pos
            r.skipWhite()
            if (!r.matches("stream")) {
                r.pos = save
                return dict
            }
            r.pos += 6
            if (r.peek() == 13 && r.peek(r.pos + 1) == 10) {
                r.pos += 2
            } else if (r.peek() == 10 || r.peek() == 13) {
                r.pos++
            }
            val start = r.pos
            var length = (resolve(dict["Length"]) as? Double)?.toInt() ?: -1
            val valid = length >= 0 && start + length <= r.limit && run {
                val check = Reader(buf, start + length)
                check.skipWhite()
                check.matches("endstream")
            }
            if (!valid) {
                var i = start
                length = -1
                while (i < r.limit - 9) {
                    if (r.matches("endstream", i)) {
                        length = i - start
                        break
                    }
                    i++
                }
                if (length < 0) return dict
                while (length > 0 && isWhite(r.peek(start + length - 1))) length--
            }
            return Stream(dict, start, length)
        }

        fun resolve(v: Any?): Any? {
            var value = v
            var guard = 0
            while (value is Ref && guard++ < 32) value = load(value.num)
            return value
        }

        @Suppress("UNCHECKED_CAST")
        fun dict(v: Any?): Map<String, Any?>? = when (val r = resolve(v)) {
            is Map<*, *> -> r as Map<String, Any?>
            is Stream -> r.dict
            else -> null
        }

        private fun load(num: Int): Any? {
            if (cache.containsKey(num)) return cache[num]
            cache[num] = null
            val value = when (val e = xref[num]) {
                is Entry.At -> readIndirect(Reader(buf, e.offset))
                is Entry.InStream -> loadFromObjectStream(e)
                null -> null
            }
            cache[num] = value
            return value
        }

        private fun loadFromObjectStream(e: Entry.InStream): Any? {
            val (data, table) = objectStreams.getOrPut(e.stream) {
                val stream = load(e.stream) as? Stream ?: return null
                val bytes = decode(stream) ?: return null
                val first = (resolve(stream.dict["First"]) as? Double)?.toInt() ?: return null
                val n = (resolve(stream.dict["N"]) as? Double)?.toInt() ?: return null
                val reader = Reader(ByteBuffer.wrap(bytes))
                val pairs = ArrayList<Pair<Int, Int>>()
                repeat(n) {
                    val num = reader.readInt() ?: return@repeat
                    val off = reader.readInt() ?: return@repeat
                    pairs += num to first + off
                }
                ByteBuffer.wrap(bytes) to pairs
            }
            val at = table.getOrNull(e.index) ?: return null
            return Reader(data, at.second).readObject()
        }

        fun decode(stream: Stream): ByteArray? {
            val filter = when (val f = resolve(stream.dict["Filter"])) {
                null -> null
                is Name -> f.value
                is List<*> -> if (f.size == 1) (resolve(f[0]) as? Name)?.value else return null
                else -> return null
            }
            val raw = ByteArray(stream.length).also { out ->
                val view = buf.duplicate()
                view.position(stream.start)
                view.get(out)
            }
            if (filter == null) return raw
            if (filter != "FlateDecode" && filter != "Fl") return null
            val inflated = ByteArrayOutputStream()
            runCatching { InflaterInputStream(raw.inputStream()).use { it.copyTo(inflated) } }
            val bytes = inflated.toByteArray()
            val parms = when (val p = resolve(stream.dict["DecodeParms"])) {
                is List<*> -> dict(p.firstOrNull())
                else -> dict(p)
            }
            val predictor = (parms?.get("Predictor") as? Double)?.toInt() ?: 1
            if (predictor < 10) return if (predictor == 1) bytes else null
            val columns = (parms?.get("Columns") as? Double)?.toInt() ?: 1
            val colors = (parms?.get("Colors") as? Double)?.toInt() ?: 1
            val bits = (parms?.get("BitsPerComponent") as? Double)?.toInt() ?: 8
            return unpredict(bytes, columns, colors, bits)
        }

        private fun unpredict(data: ByteArray, columns: Int, colors: Int, bits: Int): ByteArray {
            val rowLength = (columns * colors * bits + 7) / 8
            val bpp = maxOf(1, colors * bits / 8)
            val rows = data.size / (rowLength + 1)
            val out = ByteArray(rows * rowLength)
            for (y in 0 until rows) {
                val type = data[y * (rowLength + 1)].toInt()
                val src = y * (rowLength + 1) + 1
                val dst = y * rowLength
                for (x in 0 until rowLength) {
                    val cur = data[src + x].toInt() and 0xFF
                    val left = if (x >= bpp) out[dst + x - bpp].toInt() and 0xFF else 0
                    val up = if (y > 0) out[dst - rowLength + x].toInt() and 0xFF else 0
                    val upLeft = if (y > 0 && x >= bpp) out[dst - rowLength + x - bpp].toInt() and 0xFF else 0
                    val v = when (type) {
                        1 -> cur + left
                        2 -> cur + up
                        3 -> cur + (left + up) / 2
                        4 -> cur + paeth(left, up, upLeft)
                        else -> cur
                    }
                    out[dst + x] = v.toByte()
                }
            }
            return out
        }

        private fun paeth(a: Int, b: Int, c: Int): Int {
            val p = a + b - c
            val pa = kotlin.math.abs(p - a)
            val pb = kotlin.math.abs(p - b)
            val pc = kotlin.math.abs(p - c)
            return if (pa <= pb && pa <= pc) {
                a
            } else if (pb <= pc) {
                b
            } else {
                c
            }
        }

        /** Object number of each page to its 0-based index, in reading order. */
        fun pageNumbers(pagesRoot: Any?): Map<Int, Int> {
            val map = HashMap<Int, Int>()
            val seen = HashSet<Int>()
            fun walk(node: Any?, depth: Int) {
                if (node !is Ref || depth > 40 || !seen.add(node.num)) return
                val d = dict(node) ?: return
                val kids = resolve(d["Kids"]) as? List<*>
                if (kids == null) {
                    map[node.num] = map.size
                } else {
                    kids.forEach { walk(it, depth + 1) }
                }
            }
            walk(pagesRoot, 0)
            return map
        }

        fun destinationPage(item: Map<String, Any?>, root: Map<String, Any?>, pages: Map<Int, Int>): Int {
            var dest = item["Dest"]
            if (dest == null) {
                val action = dict(item["A"])
                if (action != null && (resolve(action["S"]) as? Name)?.value == "GoTo") dest = action["D"]
            }
            return pageOf(dest, root, pages, 0)
        }

        private fun pageOf(dest: Any?, root: Map<String, Any?>, pages: Map<Int, Int>, depth: Int): Int {
            if (depth > 3) return -1
            return when (val d = resolve(dest)) {
                is List<*> -> (d.firstOrNull() as? Ref)?.let { pages[it.num] } ?: -1
                is Map<*, *> -> pageOf(d["D"], root, pages, depth + 1)
                is Name -> pageOf(named(d.value.toByteArray(Charsets.ISO_8859_1), root), root, pages, depth + 1)
                is PdfString -> pageOf(named(d.bytes, root), root, pages, depth + 1)
                else -> -1
            }
        }

        private fun named(key: ByteArray, root: Map<String, Any?>): Any? {
            dict(root["Dests"])?.get(String(key, Charsets.ISO_8859_1))?.let { return it }
            val tree = dict(dict(root["Names"])?.get("Dests")) ?: return null
            var found: Any? = null
            val seen = HashSet<Any?>()
            fun walk(node: Map<String, Any?>, depth: Int) {
                if (found != null || depth > 12) return
                (resolve(node["Names"]) as? List<*>)?.let { names ->
                    var i = 0
                    while (i + 1 < names.size) {
                        if ((resolve(names[i]) as? PdfString)?.bytes?.contentEquals(key) == true) {
                            found = names[i + 1]
                            return
                        }
                        i += 2
                    }
                }
                (resolve(node["Kids"]) as? List<*>)?.forEach { kid ->
                    if (kid is Ref && !seen.add(kid.num)) return@forEach
                    dict(kid)?.let { walk(it, depth + 1) }
                }
            }
            walk(tree, 0)
            return found
        }
    }
}
