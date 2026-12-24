package yorin.core.translation

import java.security.MessageDigest

/** Request batching (README, "Batches"). */
data class TranslationBatchOptions(
    val maxChars: Int,
    val maxSegments: Int,
    val contextLines: Int,
    val separatorCost: Int,
) {
    companion object {
        /** Google free: about 4,500 characters a request, joined with `\n|||\n`. */
        val ONLINE = TranslationBatchOptions(4500, 100, 0, 5)

        /** LLM providers: 40 segments or 6,000 characters, with the 3 lines before as context. */
        val LLM = TranslationBatchOptions(6000, 40, 3, 0)

        /** On-device models (4,096-token context, small): 12 segments or 1,500 characters, 2 lines of context. */
        val LOCAL = TranslationBatchOptions(1500, 12, 2, 0)
        val DEEPL = TranslationBatchOptions(4500, 50, 0, 0)

        fun preset(name: String): TranslationBatchOptions? = when (name) {
            "online" -> ONLINE
            "llm" -> LLM
            "deepl" -> DEEPL
            else -> null
        }
    }
}

data class TranslationSegmentText(val id: Int, val text: String)

data class TranslationBatch(val ids: List<Int>, val chars: Int, val contextIds: List<Int>)

object TranslationBatching {
    fun batch(segments: List<TranslationSegmentText>, o: TranslationBatchOptions): List<TranslationBatch> {
        val items = segments.filter { TranslationText.trim(it.text).isNotEmpty() }
        val groups = ArrayList<Pair<List<Int>, Int>>()
        var cur = ArrayList<Int>()
        var chars = 0
        for (s in items) {
            val n = TranslationText.length(s.text)
            var add = n + if (cur.isEmpty()) 0 else o.separatorCost
            if (cur.isNotEmpty() && (chars + add > o.maxChars || cur.size + 1 > o.maxSegments)) {
                groups += cur to chars
                cur = ArrayList()
                chars = 0
                add = n
            }
            cur += s.id
            chars += add
        }
        if (cur.isNotEmpty()) groups += cur to chars
        var pos = 0
        return groups.map { (ids, c) ->
            val context = if (o.contextLines >
                0
            ) {
                items.subList(maxOf(0, pos - o.contextLines), pos).map { it.id }
            } else {
                emptyList()
            }
            pos += ids.size
            TranslationBatch(ids, c, context)
        }
    }

    /** One text per segment: its translation, or its own text. */
    fun assemble(segments: List<TranslationSegmentText>, translated: Map<Int, String>): List<String> =
        segments.map { translated[it.id] ?: it.text }
}

object TranslationCache {
    /** Hex SHA-256 of the trimmed text, languages, engine and model joined with U+001F (README, "Cache key"). */
    fun key(text: String, source: String, target: String, engine: String, model: String): String {
        val joined = listOf(
            TranslationText.trim(TranslationText.normalizeNewlines(text)),
            source,
            target,
            engine,
            model,
        )
            .joinToString("\u001F")
        return MessageDigest.getInstance("SHA-256").digest(joined.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it.toInt() and 0xff) }
    }
}
