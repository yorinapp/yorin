package yorin.core.translation

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull

/** What is being translated; it names the content in the prompt. */
enum class TranslationContentKind(val id: String, val promptDescription: String) {
    SUBTITLES("subtitles", "subtitle lines from a video"),
    BOOK("book", "paragraphs from a book"),
    MANGA("manga", "speech balloons from a comic page (in reading order)"),
    ;

    companion object {
        fun of(id: String): TranslationContentKind? = entries.firstOrNull { it.id == id }
    }
}

enum class TranslationReplyError(val code: String) {
    INVALID_JSON("invalidJson"),
    DUPLICATE_ID("duplicateId"),
    UNKNOWN_ID("unknownId"),
    MISSING_ID("missingId"),
}

/** The texts of a reply, or why the batch failed. */
sealed interface TranslationReply {
    data class Texts(val texts: List<String>) : TranslationReply
    data class Failed(val error: TranslationReplyError) : TranslationReply
}

/** The fixed LLM prompt, the user message and the reply parser (README, "LLM prompt and reply"). */
object TranslationLlm {
    val SYSTEM_TEMPLATE = "You translate {kind} from {source} into {target}.\n" +
        "Reply with JSON only, in exactly this form: {\"t\":[{\"id\":1,\"text\":\"...\"}]}, " +
        "with one entry for every id " +
        "you were given, in the same order, and nothing else.\n" +
        "Rules:\n" +
        "- Translate the meaning naturally and keep the tone, as a professional translator would.\n" +
        "- Write natural, grammatical {target} as a native writer would: reorder or restructure sentences " +
        "where {target} grammar needs it instead of translating word for word.\n" +
        "- Keep line breaks (\\n) where they are.\n" +
        "- Keep every placeholder like \u27E61\u27E7 exactly as written, at the matching place in the sentence.\n" +
        "- Keep the names of people and places; write them as they are usually written in {target}.\n" +
        "- The text may come from OCR or automatic captions and contain misread letters or words " +
        "(like VAMPZRE for VAMPIRE): translate the word that was meant, and leave nothing in the source " +
        "language except names.\n" +
        "- Do not add notes, explanations or romanisation, and do not merge or split entries.\n" +
        "- \"context\" holds the text just before these entries, for reference only: do not translate it or return it."

    /** The system prompt for language codes (`auto` for Detect). */
    fun systemPrompt(kind: TranslationContentKind, source: String, target: String): String = SYSTEM_TEMPLATE
        .replace("{kind}", kind.promptDescription)
        .replace("{source}", TranslationLanguages.promptName(source))
        .replace("{target}", TranslationLanguages.promptName(target))

    /** A JSON string literal with the contract's escaping (not kotlinx's encoder). */
    fun jsonString(s: String): String {
        val out = StringBuilder("\"")
        for (c in s) {
            when {
                c == '"' -> out.append("\\\"")
                c == '\\' -> out.append("\\\\")
                c == '\n' -> out.append("\\n")
                c == '\r' -> out.append("\\r")
                c == '\t' -> out.append("\\t")
                c.code < 0x20 -> out.append("\\u%04x".format(c.code))
                else -> out.append(c)
            }
        }
        return out.append('"').toString()
    }

    /** `{"context":[…],"t":[{"id":1,"text":…},…]}`, context left out when empty. */
    fun userMessage(texts: List<String>, context: List<String>): String {
        val parts = ArrayList<String>()
        if (context.isNotEmpty()) parts += "\"context\":[" + context.joinToString(",", transform = ::jsonString) + "]"
        parts +=
            "\"t\":[" +
            texts.withIndex().joinToString(",") { "{\"id\":${it.index + 1},\"text\":${jsonString(it.value)}}" } +
            "]"
        return "{" + parts.joinToString(",") + "}"
    }

    private fun matchingBrace(s: String, start: Int): Int {
        var depth = 0
        var inString = false
        var escaped = false
        for (i in start until s.length) {
            val c = s[i]
            if (inString) {
                when {
                    escaped -> escaped = false
                    c == '\\' -> escaped = true
                    c == '"' -> inString = false
                }
                continue
            }
            when (c) {
                '"' -> inString = true
                '{' -> depth++
                '}' -> {
                    depth--
                    if (depth == 0) return i
                }
            }
        }
        return -1
    }

    private fun entryId(v: JsonElement?): Int? {
        if (v !is JsonPrimitive) return null
        val c = v.content
        if (v.isString) {
            return if (c.isNotEmpty() &&
                c.all { it in '0'..'9' }
            ) {
                c.toIntOrNull() ?: Int.MAX_VALUE
            } else {
                null
            }
        }
        if (c == "true" || c == "false" || c == "null") return null
        c.toLongOrNull()?.let { return if (it in Int.MIN_VALUE..Int.MAX_VALUE) it.toInt() else Int.MAX_VALUE }
        val d = c.toDoubleOrNull() ?: return null
        return if (d.isFinite() && d == Math.floor(d)) d.toInt() else null
    }

    fun parseReply(reply: String, count: Int): TranslationReply {
        var list: JsonArray? = null
        for (j in reply.indices) {
            if (reply[j] != '{') continue
            val e = matchingBrace(reply, j)
            if (e < 0) continue
            val o = runCatching { Json.parseToJsonElement(reply.substring(j, e + 1)) }.getOrNull() as? JsonObject
            val t = o?.get("t") as? JsonArray
            if (t != null) {
                list = t
                break
            }
        }
        list ?: return TranslationReply.Failed(TranslationReplyError.INVALID_JSON)
        val entries = ArrayList<Pair<Int, String>>()
        for (e in list) {
            val o = e as? JsonObject ?: return TranslationReply.Failed(TranslationReplyError.INVALID_JSON)
            val text = (o["text"] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull
                ?: return TranslationReply.Failed(TranslationReplyError.INVALID_JSON)
            val id = entryId(o["id"]) ?: return TranslationReply.Failed(TranslationReplyError.INVALID_JSON)
            entries += id to text
        }
        val seen = HashSet<Int>()
        if (entries.any { !seen.add(it.first) }) return TranslationReply.Failed(TranslationReplyError.DUPLICATE_ID)
        if (entries.any {
                it.first < 1 || it.first > count
            }
        ) {
            return TranslationReply.Failed(TranslationReplyError.UNKNOWN_ID)
        }
        if (entries.size != count) return TranslationReply.Failed(TranslationReplyError.MISSING_ID)
        return TranslationReply.Texts(entries.sortedBy { it.first }.map { it.second })
    }
}

data class TranslationGoogleRequest(val method: String, val url: String, val contentType: String, val body: String)

sealed interface TranslationGoogleResult {
    data class Texts(val texts: List<String>, val detected: String?) : TranslationGoogleResult

    /** `invalidResponse` or `separatorMismatch`. */
    data class Failed(val error: String) : TranslationGoogleResult
}

/** Google's free web endpoint (README, "Google free"). */
object TranslationGoogle {
    const val URL_TEMPLATE = "https://translate.googleapis.com/translate_a/single?client=gtx&sl={sl}&tl={tl}&dt=t"
    const val SEPARATOR = "\n|||\n"
    const val CONTENT_TYPE = "application/x-www-form-urlencoded;charset=UTF-8"

    fun percentEncode(s: String): String {
        val out = StringBuilder()
        for (b in s.toByteArray(Charsets.UTF_8)) {
            val v = b.toInt() and 0xff
            val c = v.toChar()
            if (c in 'A'..'Z' || c in 'a'..'z' || c in '0'..'9' || c == '-' || c == '.' || c == '_' || c == '~') {
                out.append(c)
            } else {
                out.append('%').append("%02X".format(v))
            }
        }
        return out.toString()
    }

    /** [sl]/[tl] are Google codes ([TranslationLanguages.googleCode]). */
    fun request(texts: List<String>, sl: String, tl: String) = TranslationGoogleRequest(
        method = "POST",
        url = URL_TEMPLATE.replace("{sl}", percentEncode(sl)).replace("{tl}", percentEncode(tl)),
        contentType = CONTENT_TYPE,
        body = "q=" + percentEncode(texts.joinToString(SEPARATOR)),
    )

    /** Splits at `|||` (WS allowed between the bars) and trims each part. */
    fun splitSeparated(text: String): List<String> {
        val s = text.codePoints().toArray()
        val parts = ArrayList<String>()
        val cur = StringBuilder()
        var i = 0
        while (i < s.size) {
            if (s[i] == '|'.code) {
                var pipes = 0
                var j = i
                var k = i
                while (j < s.size && pipes < 3) {
                    if (s[j] == '|'.code) {
                        pipes++
                        j++
                        k = j
                    } else if (TranslationText.isWs(s[j])) {
                        j++
                    } else {
                        break
                    }
                }
                if (pipes == 3) {
                    parts += cur.toString()
                    cur.setLength(0)
                    i = k
                    continue
                }
            }
            cur.appendCodePoint(s[i])
            i++
        }
        parts += cur.toString()
        return parts.map(TranslationText::trim)
    }

    fun parse(body: String, count: Int): TranslationGoogleResult {
        val data = runCatching { Json.parseToJsonElement(body) }.getOrNull() as? JsonArray
        val chunks = data?.firstOrNull() as? JsonArray ?: return TranslationGoogleResult.Failed("invalidResponse")
        val t = StringBuilder()
        for (c in chunks) {
            val first = (c as? JsonArray)?.firstOrNull() as? JsonPrimitive
            if (first != null && first.isString) t.append(first.content)
        }
        val detected = (data.getOrNull(2) as? JsonPrimitive)?.takeIf { it.isString }?.content
        val parts = splitSeparated(TranslationText.normalizeNewlines(t.toString()))
        if (parts.size != count) return TranslationGoogleResult.Failed("separatorMismatch")
        return TranslationGoogleResult.Texts(parts, detected)
    }
}
