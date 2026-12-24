package yorin.core.translation

/** One chat turn for a local model. */
data class ChatTurn(val role: String, val text: String)

/**
 * Small local models (about 2B parameters and under): one plain request per line, and the rule for "this line
 * failed". The JSON batch prompt of [TranslationLlm] is for hosted models. Mirrors `yorin-translate/small.rs`.
 */
object TranslationSmall {
    /** Sampling for these requests: no randomness, and a penalty on tokens among the last [PENALTY_WINDOW]. */
    const val REPEAT_PENALTY = 1.1f
    const val PENALTY_WINDOW = 64

    /** Why a line was rejected. */
    enum class Reject { EMPTY, IDENTICAL, SOURCE_LANGUAGE, WRONG_SCRIPT, TOO_LONG, PLACEHOLDERS }

    sealed interface Validation {
        data class Ok(val text: String) : Validation
        data class Rejected(val reason: Reject) : Validation
    }

    private enum class Script { LATIN, CYRILLIC, GREEK, ARABIC, HEBREW, DEVANAGARI, THAI, CJK, HANGUL }

    /** The system prompt for one line; [noThink] (Qwen 3) appends ` /no_think`. */
    fun lineSystem(source: String, target: String, noThink: Boolean = false): String {
        val base = "You translate comic dialogue from ${TranslationLanguages.promptName(source)} to " +
            "${TranslationLanguages.promptName(target)}. Reply with the translation only."
        return if (noThink) "$base /no_think" else base
    }

    private const val ALPHABET_LINE = " Write in the Latin alphabet only, never in Cyrillic."

    /** The second try: the plain prompt, a line on the alphabet for Latin targets. */
    fun retrySystem(source: String, target: String, noThink: Boolean = false): String {
        val base = "You translate comic dialogue from ${TranslationLanguages.promptName(source)} to " +
            "${TranslationLanguages.promptName(target)}. Reply with the translation only."
        val s = if (targetScript(target) == Script.LATIN) base + ALPHABET_LINE else base
        return if (noThink) "$s /no_think" else s
    }

    /** Solved example lines (English original, translation) for the retry; none for languages without a set. */
    fun examples(target: String): List<Pair<String, String>> = when (target) {
        "sr-Latn" -> listOf(
            "Where are you going?" to "Kuda ideš?",
            "I won't lose to you!" to "Neću izgubiti od tebe!",
            "...Understood, Captain." to "...Razumem, kapetane.",
        )
        "hr", "bs" -> listOf(
            "Where are you going?" to "Kamo ideš?",
            "I won't lose to you!" to "Neću izgubiti od tebe!",
            "...Understood, Captain." to "...Razumijem, kapetane.",
        )
        else -> emptyList()
    }

    /** Upper limit for the answer's tokens: the original's length in characters plus 32. */
    fun maxTokens(input: String): Int = input.codePointCount(0, input.length) + 32

    /** Whether the line has anything to translate (a line of only "...", "?!" or digits is kept without asking). */
    fun needsModel(input: String): Boolean = letters(input) > 0

    /** The chat turns of attempt 1 (plain) or 2 (retry: alphabet line and examples) for [input]. */
    fun turns(attempt: Int, source: String, target: String, input: String, noThink: Boolean = false): List<ChatTurn> {
        val t = ArrayList<ChatTurn>()
        if (attempt <= 1) {
            t += ChatTurn("system", lineSystem(source, target, noThink))
        } else {
            t += ChatTurn("system", retrySystem(source, target, noThink))
            for ((user, answer) in examples(target)) {
                t += ChatTurn("user", user)
                t += ChatTurn("assistant", answer)
            }
        }
        t += ChatTurn("user", input)
        return t
    }

    private fun scriptOf(u: Int): Script? = when (u) {
        in 0x41..0x5A, in 0x61..0x7A, in 0xC0..0x24F, in 0x1E00..0x1EFF -> Script.LATIN
        in 0x370..0x3FF -> Script.GREEK
        in 0x400..0x52F -> Script.CYRILLIC
        in 0x590..0x5FF -> Script.HEBREW
        in 0x600..0x6FF, in 0x750..0x77F -> Script.ARABIC
        in 0x900..0x97F -> Script.DEVANAGARI
        in 0xE00..0xE7F -> Script.THAI
        in 0x3040..0x30FF, in 0x3400..0x9FFF -> Script.CJK
        in 0xAC00..0xD7AF -> Script.HANGUL
        else -> null
    }

    private fun targetScript(target: String): Script = when (target.substringBefore('-')) {
        "ru", "uk", "bg", "be", "mk", "kk", "mn" -> Script.CYRILLIC
        "sr" -> if (!target.contains("Latn")) Script.CYRILLIC else Script.LATIN
        "el" -> Script.GREEK
        "ar", "fa", "ur" -> Script.ARABIC
        "he" -> Script.HEBREW
        "hi", "mr", "ne" -> Script.DEVANAGARI
        "th" -> Script.THAI
        "zh", "ja" -> Script.CJK
        "ko" -> Script.HANGUL
        else -> Script.LATIN
    }

    /** Common English words that are not also common words of the Slavic, Romance or Germanic targets. */
    private val ENGLISH = setOf(
        "the", "you", "and", "is", "are", "was", "were", "it", "this", "that", "what", "why", "how", "who", "where",
        "when", "i'm", "i'll", "i've", "i'd", "don't", "can't", "won't", "didn't", "isn't", "not", "with", "for",
        "have", "has", "will", "we", "they", "he", "she", "my", "your", "his", "her", "of", "at", "be", "been", "but",
        "if", "just", "from", "out", "up", "there", "here", "now", "get", "go", "let", "let's", "stop", "wait", "run",
        "help", "please", "sorry", "thank", "thanks", "yes", "all", "one", "did", "does", "come", "want", "know",
        "see", "look", "take", "can", "would", "could", "should", "about", "never", "really", "going", "gonna",
        "back", "an", "or", "me", "us", "them", "our", "their", "its", "than", "then", "too", "very", "more", "some",
        "any", "no",
    )

    /** English words that are also a word of some target language. */
    private val AMBIGUOUS =
        setOf("me", "no", "on", "a", "i", "to", "do", "so", "in", "an", "or", "us", "all", "one", "can")

    private fun words(s: String): List<String> {
        val out = ArrayList<String>()
        val cur = StringBuilder()
        fun flush() {
            if (cur.isNotEmpty()) {
                val w = cur.toString().trim('\'').replace('’', '\'').lowercase()
                if (w.isNotEmpty()) out += w
                cur.setLength(0)
            }
        }
        s.codePoints().forEach { cp ->
            if (Character.isLetterOrDigit(cp) || cp == '\''.code || cp == 0x2019) cur.appendCodePoint(cp) else flush()
        }
        flush()
        return out
    }

    private fun englishShare(text: String): Float {
        val w = words(text)
        if (w.isEmpty()) return 0f
        return w.count { it in ENGLISH && it !in AMBIGUOUS }.toFloat() / w.size
    }

    private fun letters(s: String): Int = s.codePoints().filter { Character.isLetter(it) }.count().toInt()

    private fun normalized(s: String): String {
        val b = StringBuilder()
        s.codePoints().filter {
            Character.isLetterOrDigit(it)
        }.forEach { b.append(String(Character.toChars(it)).lowercase()) }
        return b.toString()
    }

    private fun placeholders(s: String): List<String> {
        val out = ArrayList<String>()
        var rest = s
        while (true) {
            val a = rest.indexOf('⟦')
            if (a < 0) break
            val b = rest.indexOf('⟧', a)
            if (b < 0) break
            out += rest.substring(a, b + 1)
            rest = rest.substring(b + 1)
        }
        return out.sorted()
    }

    /** What a model adds around the translation: quotes, a "Translation:" label, a trailing note, code fences. */
    fun cleanLine(reply: String): String {
        var s = reply.trim()
        if (s.startsWith("```")) s = s.trim('`').trim()
        for (label in listOf("Translation:", "Prijevod:", "Prevod:", "Translated:")) {
            if (s.startsWith(label)) s = s.removePrefix(label).trim()
        }
        val i = s.indexOf("\n\n")
        if (i >= 0) s = s.substring(0, i)
        s = s.trim()
        val first = s.firstOrNull()
        val last = s.lastOrNull()
        val wrapped = s.length > 2 && first != null && last != null && (
            (first == '"' && last == '"') ||
                (first == '“' && last == '”') ||
                (first == '„' && last == '“') ||
                (first == '„' && last == '”')
            ) && first !in s.substring(1, s.length - 1)
        if (wrapped) s = s.substring(1, s.length - 1)
        return s.trim()
    }

    /**
     * Checks one translated line and returns it cleaned (in the target's script for `sr-Latn`), or why it failed.
     * [input] is the original text of the line.
     */
    fun validate(input: String, output: String, source: String, target: String): Validation {
        val raw = cleanLine(output)
        val out = TranslationLanguages.scriptOutput(raw, target)
        fun no(r: Reject) = Validation.Rejected(r)
        if (out.isBlank()) return no(Reject.EMPTY)
        if (placeholders(input) != placeholders(out)) return no(Reject.PLACEHOLDERS)
        val want = targetScript(target)
        var right = 0
        var wrong = 0
        raw.codePoints().forEach { cp ->
            val s = scriptOf(cp)
            if (s == want) {
                right++
            } else if (s != null) {
                wrong++
            }
        }
        // Latin targets take no other letters at all; the others tolerate a name or two in Latin letters.
        if (wrong > 0 && (want == Script.LATIN || wrong > right || right == 0)) return no(Reject.WRONG_SCRIPT)
        if (out.codePointCount(0, out.length) > input.codePointCount(0, input.length) * 3 + 24) {
            return no(Reject.TOO_LONG)
        }
        val inputWords = words(input)
        if (normalized(input) == normalized(out)) {
            // A name, a sound or "..." may stay as it is; a sentence or a plain English word may not.
            val plainWord = source == "en" && inputWords.size == 1 && inputWords[0] in ENGLISH
            if (letters(input) > 0 && !plainWord && (inputWords.size >= 2 || targetScript(target) != Script.LATIN)) {
                return no(Reject.IDENTICAL)
            }
            if (plainWord && source == "en" && !target.startsWith("en")) return no(Reject.IDENTICAL)
            return Validation.Ok(out)
        }
        if (letters(out) >= 6 && englishShare(out) >= 0.5f && source == "en" && !target.startsWith("en")) {
            return no(Reject.SOURCE_LANGUAGE)
        }
        return Validation.Ok(out)
    }
}
