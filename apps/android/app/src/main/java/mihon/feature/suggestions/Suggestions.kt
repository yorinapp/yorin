package mihon.feature.suggestions

/**
 * The pure rules of the series page's Suggestions section (`docs/suggestions.md`; rules in
 * `contracts/fixtures/suggestions/README.md`). iOS `Suggestions`, desktop `suggestions.rs` and the Flutter app's
 * `suggestions.dart` are the same, checked against `contracts/fixtures/suggestions/cases.json`.
 */
object Suggestions {
    /** Keyword searches per series page. */
    const val MAX_SEARCHES = 6

    /** Keyword searches in flight at once. */
    const val MAX_CONCURRENT = 3

    /** Cards in either row. */
    const val ROW_CAP = 20

    /** Titles in a full list (See all and the series menu's pages). */
    const val FULL_CAP = 300

    /** Pages of each keyword query the full From <source> list asks for. */
    const val FULL_PAGES = 5

    /** The lowest AniList match score that counts. */
    const val ANILIST_THRESHOLD = 0.8

    /** Score added per extra provider recommending the same title. */
    const val AGREE_BONUS = 10

    /** The weight of a provider's first recommendation; each next one weighs 1 less, never under 1. */
    const val RANK_WEIGHT_TOP = 25

    const val RECOMMENDED_TTL = 604_800L
    const val SOURCE_TTL = 86_400L
    const val EMPTY_TTL = 86_400L

    val stopwords: List<String> = listOf(
        "a", "an", "and", "the", "of", "to", "in", "on", "at", "for", "with", "by", "from", "or", "is", "are", "was",
        "be", "as", "it", "its", "my", "your", "his", "her", "our", "their", "this", "that", "no", "wa", "ga", "wo",
        "ni", "de", "mo", "na", "ka", "ya",
    )
    private val stopwordSet = stopwords.toSet()

    private fun String.codePointLength(): Int = codePointCount(0, length)

    /** Lowercase, apostrophes dropped, everything but letters and digits as spaces, spaces collapsed. */
    fun normalise(text: String): String {
        val out = StringBuilder()
        var index = 0
        val lower = text.lowercase()
        while (index < lower.length) {
            val cp = lower.codePointAt(index)
            index += Character.charCount(cp)
            if (cp == '\''.code || cp == '\u2019'.code) continue
            if (Character.isLetter(cp) || Character.isDigit(cp)) out.appendCodePoint(cp) else out.append(' ')
        }
        return out.split(' ').filter { it.isNotEmpty() }.joinToString(" ")
    }

    /** The search queries for the From <source> row, at most [MAX_SEARCHES]. */
    fun keywords(title: String, altTitles: List<String>): List<String> {
        val out = mutableListOf<String>()
        val seen = mutableSetOf<String>()
        fun add(query: String): Boolean {
            val q = query.trim()
            val key = normalise(q)
            if (key.isEmpty() || key in seen || out.size >= MAX_SEARCHES) return false
            seen += key
            out += q
            return true
        }
        add(title)
        for (alt in altTitles) if (add(alt)) break
        val words = mutableListOf<String>()
        for (word in normalise(title).split(' ')) {
            val number = word.isNotEmpty() && word.all { it.isDigit() }
            if (word in stopwordSet || number || word.codePointLength() < 2 || word in words) continue
            words += word
        }
        words.sortedByDescending { it.codePointLength() }.forEach { add(it) }
        return out
    }

    data class SourceEntry(val url: String, val title: String)

    data class SourceSuggestion(val url: String, val title: String, val hits: Int, val inLibrary: Boolean)

    /**
     * One row from the related list (if any, first) and the keyword searches: the series dropped, deduped by URL and
     * title, ranked by hits then source order, at most [cap].
     */
    fun mergeSourceResults(
        series: SourceEntry,
        searches: List<List<SourceEntry>>,
        library: Set<String>,
        cap: Int = ROW_CAP,
    ): List<SourceSuggestion> {
        class Group(val entry: SourceEntry, val order: Int) {
            val hits = mutableSetOf<Int>()
        }
        val selfKey = normalise(series.title)
        val groups = mutableListOf<Group>()
        val byUrl = mutableMapOf<String, Group>()
        val byTitle = mutableMapOf<String, Group>()
        searches.forEachIndexed { index, search ->
            for (entry in search) {
                if (entry.url.isBlank()) continue
                val key = normalise(entry.title)
                if (entry.url == series.url || (key.isNotEmpty() && key == selfKey)) continue
                val group = byUrl[entry.url] ?: key.takeIf { it.isNotEmpty() }?.let { byTitle[it] }
                    ?: Group(entry, groups.size).also { groups += it }
                group.hits += index
                byUrl.putIfAbsent(entry.url, group)
                if (key.isNotEmpty()) byTitle.putIfAbsent(key, group)
            }
        }
        return groups
            .sortedWith(compareByDescending<Group> { it.hits.size }.thenBy { it.order })
            .take(cap)
            .map { SourceSuggestion(it.entry.url, it.entry.title, it.hits.size, it.entry.url in library) }
    }

    data class AniListCandidate(
        val id: Int,
        val idMal: Int?,
        val romaji: String?,
        val english: String?,
        val native: String?,
        val synonyms: List<String>,
    )

    data class AniListMatch(val id: Int, val idMal: Int?, val score: Double)

    /** Sørensen–Dice over character bigrams of two normalised titles, spaces removed; equal is 1. */
    fun similarity(a: String, b: String): Double {
        val left = a.replace(" ", "").codePoints().toArray()
        val right = b.replace(" ", "").codePoints().toArray()
        if (left.contentEquals(right)) return if (left.isEmpty()) 0.0 else 1.0
        if (left.size < 2 || right.size < 2) return 0.0
        val rest = mutableMapOf<Long, Int>()
        for (i in 0 until right.size - 1) {
            val pair = (right[i].toLong() shl 32) or right[i + 1].toLong()
            rest[pair] = (rest[pair] ?: 0) + 1
        }
        var shared = 0
        for (i in 0 until left.size - 1) {
            val pair = (left[i].toLong() shl 32) or left[i + 1].toLong()
            val count = rest[pair] ?: 0
            if (count > 0) {
                rest[pair] = count - 1
                shared++
            }
        }
        return (2.0 * shared) / (left.size - 1 + right.size - 1)
    }

    /** The AniList search result for this series, or null when none reaches [ANILIST_THRESHOLD]. */
    fun matchAniList(candidates: List<AniListCandidate>, title: String, synonyms: List<String>): AniListMatch? {
        val names = (listOf(title) + synonyms).map(::normalise).filter { it.isNotEmpty() }
        var best: AniListCandidate? = null
        var bestScore = -1.0
        for (candidate in candidates) {
            val theirs = (listOfNotNull(candidate.romaji, candidate.english, candidate.native) + candidate.synonyms)
                .map(::normalise).filter { it.isNotEmpty() }
            var score = 0.0
            for (name in names) for (other in theirs) score = maxOf(score, similarity(name, other))
            if (score > bestScore) {
                best = candidate
                bestScore = score
            }
        }
        if (best == null || bestScore < ANILIST_THRESHOLD) return null
        return AniListMatch(best.id, best.idMal, bestScore)
    }

    enum class Provider(val key: String) {
        ANILIST("anilist"),
        MANGAUPDATES("mangaupdates"),
        MYANIMELIST("myanimelist"),
    }

    /** One provider's recommendation; [malId] is AniList's `idMal`, [rating] its net votes (below 0 is dropped). */
    data class Recommendation(
        val id: Int,
        val malId: Int? = null,
        val title: String,
        val altTitles: List<String> = emptyList(),
        val cover: String? = null,
        val rating: Int? = null,
    )

    data class MergedRecommendation(
        val title: String,
        val cover: String?,
        val ids: Map<Provider, Int>,
        val malId: Int?,
        /** The providers that recommend it, in the fixed order. */
        val providers: List<Provider>,
        val score: Int,
    )

    /** The providers' lists as one, at most [cap]. */
    fun mergeRecommendations(
        providers: Map<Provider, List<Recommendation>>,
        cap: Int = ROW_CAP,
    ): List<MergedRecommendation> {
        class Group(val title: String, val order: Int) {
            var cover: String? = null
            val ids = mutableMapOf<Provider, Int>()
            var malId: Int? = null
            val titles = mutableSetOf<String>()
            var weight = 0
        }
        val groups = mutableListOf<Group>()
        for (provider in Provider.entries) {
            var position = 0
            for (item in providers[provider].orEmpty()) {
                if (item.rating != null && item.rating < 0) continue
                if (groups.any { it.ids[provider] == item.id }) continue
                val mal = when (provider) {
                    Provider.ANILIST -> item.malId
                    Provider.MYANIMELIST -> item.id
                    Provider.MANGAUPDATES -> null
                }
                val titles = (listOf(item.title) + item.altTitles).map(::normalise).filter { it.isNotEmpty() }.toSet()
                val group = mal?.let { m -> groups.firstOrNull { provider !in it.ids && it.malId == m } }
                    ?: groups.firstOrNull {
                        provider !in it.ids && it.titles.any(titles::contains) &&
                            !(mal != null && it.malId != null && it.malId != mal)
                    }
                    ?: Group(item.title, groups.size).also { groups += it }
                group.ids[provider] = item.id
                group.weight += maxOf(1, RANK_WEIGHT_TOP - position)
                position++
                group.titles += titles
                if (group.malId == null) group.malId = mal
                if (group.cover == null) group.cover = item.cover
            }
        }
        return groups
            .map { g ->
                g.order to MergedRecommendation(
                    title = g.title,
                    cover = g.cover,
                    ids = g.ids.toMap(),
                    malId = g.malId,
                    providers = Provider.entries.filter { it in g.ids },
                    score = g.weight + AGREE_BONUS * (g.ids.size - 1),
                )
            }
            .sortedWith(compareByDescending<Pair<Int, MergedRecommendation>> { it.second.score }.thenBy { it.first })
            .take(cap)
            .map { it.second }
    }

    enum class Row { RECOMMENDED, SOURCE }

    /** The Recommended cache key, or null when no id is resolved. [kind] is `manga` or `anime`. */
    fun recommendedCacheKey(kind: String, anilistId: Int?, malId: Int?, mangaupdatesId: Int?): String? {
        if (anilistId == null && malId == null && mangaupdatesId == null) return null
        fun part(v: Int?) = v?.toString() ?: "-"
        return "suggestions:rec:$kind:al${part(anilistId)}:mal${part(malId)}:mu${part(mangaupdatesId)}"
    }

    fun sourceCacheKey(sourceId: String, url: String): String = "suggestions:src:$sourceId:$url"

    /** Seconds a cached row lives. */
    fun ttl(row: Row, empty: Boolean): Long = when {
        empty -> EMPTY_TTL
        row == Row.RECOMMENDED -> RECOMMENDED_TTL
        else -> SOURCE_TTL
    }

    fun isFresh(storedAt: Long, now: Long, ttl: Long): Boolean = (now - storedAt).let { it in 0 until ttl }
}
