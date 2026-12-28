package mihon.feature.media.core

/**
 * What a stream's text says about it: the debrid service and whether the file is cached there, size, resolution,
 * HDR, codec, bit depth, audio formats and languages. Rules: `contracts/fixtures/stremio/README.md` ("Stream facts,
 * exactly"), fixture `stremio/stream-facts.json`; iOS `StreamFacts.swift`.
 */
data class StreamFacts(
    /** `rd`, `ad`, `pm`, `tb`, `dl`, `oc`, `ed`, `unknown` (debrid markers without a service) or `none`. */
    val debrid: String,
    /** null = unknown (always for `debrid == "none"`). */
    val cached: Boolean?,
    val sizeBytes: Long?,
    val resolution: String?,
    /** `none`, `hdr10`, `hdr10plus`, `dv`. */
    val hdr: String,
    /** `h264`, `h265`, `av1`, `other`. */
    val codec: String,
    val tenBit: Boolean,
    /** In the order aac, ac3, eac3, dts, truehd, atmos. */
    val audio: List<String>,
    /** ISO 639-1 codes in the table's order, `mul` for multi / dual audio. */
    val languages: List<String>,
) {
    val isDebrid: Boolean get() = debrid != "none"
    val isUncachedDebrid: Boolean get() = isDebrid && cached == false

    companion object {
        private val SHORT_CODES = setOf("rd", "ad", "pm", "tb", "dl", "oc", "ed")
        private val LONG_NAMES = linkedMapOf(
            "realdebrid" to "rd",
            "alldebrid" to "ad",
            "premiumize" to "pm",
            "torbox" to "tb",
            "debridlink" to "dl",
            "offcloud" to "oc",
            "easydebrid" to "ed",
        )
        private val RESOLUTIONS = mapOf(
            "4320p" to "4320p", "2160p" to "2160p", "4k" to "2160p", "uhd" to "2160p", "1440p" to "1440p",
            "1080p" to "1080p", "720p" to "720p", "576p" to "576p", "480p" to "480p", "360p" to "360p",
            "240p" to "240p",
        )
        private val UNITS = mapOf(
            "kb" to 1024.0,
            "kib" to 1024.0,
            "mb" to 1_048_576.0,
            "mib" to 1_048_576.0,
            "gb" to 1_073_741_824.0,
            "gib" to 1_073_741_824.0,
            "tb" to 1_099_511_627_776.0,
            "tib" to 1_099_511_627_776.0,
        )
        private val LANGUAGES: List<Triple<String, Set<String>, List<String>>> = listOf(
            Triple("en", setOf("english", "eng"), listOf("🇬🇧", "🇺🇸")),
            Triple("ja", setOf("japanese", "jpn", "jap"), listOf("🇯🇵")),
            Triple("fr", setOf("french", "fre", "fra", "vff", "vf"), listOf("🇫🇷")),
            Triple("de", setOf("german", "ger", "deu"), listOf("🇩🇪")),
            Triple("es", setOf("spanish", "spa", "esp", "latino", "castellano"), listOf("🇪🇸", "🇲🇽")),
            Triple("it", setOf("italian", "ita"), listOf("🇮🇹")),
            Triple("pt", setOf("portuguese", "por"), listOf("🇵🇹", "🇧🇷")),
            Triple("ru", setOf("russian", "rus"), listOf("🇷🇺")),
            Triple("ko", setOf("korean", "kor"), listOf("🇰🇷")),
            Triple("zh", setOf("chinese", "chs", "cht", "mandarin"), listOf("🇨🇳", "🇹🇼")),
            Triple("hi", setOf("hindi", "hin"), listOf("🇮🇳")),
            Triple("ar", setOf("arabic", "ara"), listOf("🇸🇦")),
            Triple("mul", setOf("multi", "dual"), emptyList()),
        )
        private const val SEPARATORS = " \t\n\r[](){}|/,:"
        private val MARKS = setOf("+", "⚡", "️")

        /** Maximal runs of ASCII letters and digits. */
        fun tokens(text: String): List<String> =
            text.split(Regex("[^a-z0-9]+")).filter { it.isNotEmpty() }

        fun parse(
            name: String?,
            title: String?,
            description: String?,
            filename: String?,
            videoSize: Long?,
        ): StreamFacts {
            val text = listOf(name, title, description, filename).filter { !it.isNullOrEmpty() }.joinToString("\n")
            val lower = text.lowercase()
            val norm = lower.replace("dd+", "ddp").replace("hdr10+", "hdr10plus")
            val tokens = tokens(norm)
            val tokenSet = tokens.toSet()
            fun has(t: String) = t in tokenSet
            fun pair(a: String, b: String) = tokens.zipWithNext().any { it.first == a && it.second == b }

            // Service tags in the name: "[RD+]", "TB⚡", "[RD download]".
            val nameLower = (name ?: "").lowercase()
            var service: String? = null
            var cachedTag = false
            var bareTag = false
            for (piece in nameLower.split(*SEPARATORS.toCharArray()).filter { it.isNotEmpty() }) {
                var base = piece
                var marked = false
                while (base.isNotEmpty() && base.last().toString() in MARKS) {
                    marked = marked || base.last() != '️'
                    base = base.dropLast(1)
                }
                while (base.isNotEmpty() && base.first().toString() in MARKS) {
                    marked = marked || base.first() != '️'
                    base = base.drop(1)
                }
                if (base !in SHORT_CODES) continue
                if (service == null) service = base
                if (marked) cachedTag = true else bareTag = true
            }
            if (service == null) {
                for ((i, token) in tokens.withIndex()) {
                    val next = tokens.getOrNull(i + 1)
                    val code = LONG_NAMES[token] ?: next?.let { LONG_NAMES[token + it] }
                    if (code != null) {
                        service = code
                        break
                    }
                }
            }
            val uncachedMark = "⏳" in text || "⬇" in text || has("uncached") || pair("not", "cached")
            val cachedMark = "⚡" in text || cachedTag || has("cached") || has("instant")
            val debrid = service ?: if (uncachedMark || cachedMark) "unknown" else "none"
            val cached = when {
                debrid == "none" -> null
                uncachedMark -> false
                cachedMark -> true
                "download" in tokens(nameLower) || bareTag -> false
                else -> null
            }
            val size = videoSize?.takeIf { it > 0 } ?: size(lower)
            val resolution = tokens.firstNotNullOfOrNull { RESOLUTIONS[it] }
            val hdr = when {
                has("dv") || has("dovi") || has("dolbyvision") || pair("dolby", "vision") -> "dv"
                has("hdr10plus") -> "hdr10plus"
                has("hdr") || has("hdr10") -> "hdr10"
                else -> "none"
            }
            val codec = when {
                has("av1") -> "av1"
                has("x265") || has("h265") || has("hevc") || pair("h", "265") -> "h265"
                has("x264") || has("h264") || has("avc") || pair("h", "264") -> "h264"
                else -> "other"
            }
            val tenBit = has("10bit") || has("10bits") || has("hi10p") || has("hi10") || pair("10", "bit") ||
                pair("10", "bits")
            val audio = buildList {
                if (tokens.any { it.startsWith("aac") }) add("aac")
                if (has("ac3") || tokens.any { it.startsWith("dd") && it.drop(2).all { c -> c in '0'..'9' } }) {
                    add("ac3")
                }
                if (has("eac3") || tokens.any { it.startsWith("ddp") }) add("eac3")
                if (tokens.any { it.startsWith("dts") }) add("dts")
                if (has("truehd") || pair("true", "hd")) add("truehd")
                if (has("atmos")) add("atmos")
            }
            val languages = LANGUAGES.filter { (_, words, flags) ->
                words.any(::has) || flags.any { it in text }
            }.map { it.first }
            return StreamFacts(debrid, cached, size, resolution, hdr, codec, tenBit, audio, languages)
        }

        /** The first "1.2 GB" / "734,5 MiB" in the lowercased text, in bytes (powers of 1024). */
        fun size(lower: String): Long? {
            val chars = lower.codePoints().toArray()
            fun digit(i: Int) = i < chars.size && chars[i] in '0'.code..'9'.code
            var i = 0
            while (i < chars.size) {
                val prev = if (i > 0) chars[i - 1] else ' '.code
                if (!digit(i) || prev in '0'.code..'9'.code || prev == '.'.code || prev == ','.code) {
                    i++
                    continue
                }
                var end = i
                while (digit(end)) end++
                val number = StringBuilder(String(chars, i, end - i))
                if (end < chars.size && (chars[end] == '.'.code || chars[end] == ','.code) && digit(end + 1)) {
                    var frac = end + 1
                    while (digit(frac)) frac++
                    number.append('.').append(String(chars, end + 1, frac - end - 1))
                    end = frac
                }
                var unitStart = end
                while (unitStart < chars.size && chars[unitStart] == ' '.code) unitStart++
                var unitEnd = unitStart
                while (unitEnd < chars.size && chars[unitEnd] in 'a'.code..'z'.code) unitEnd++
                val unit = String(chars, unitStart, unitEnd - unitStart)
                val multiplier = UNITS[unit]
                val value = number.toString().toDoubleOrNull()
                if (multiplier != null && value != null) return (value * multiplier).toLong()
                i = end
            }
            return null
        }
    }
}
