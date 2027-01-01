package mihon.feature.suggestions

import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withPermit
import kotlinx.serialization.builtins.ListSerializer
import kotlinx.serialization.json.Json

/** A title as a source search returned it. */
data class SourceHit(val url: String, val title: String, val cover: String?)

/**
 * The From <source> row: keyword searches in the series' own source, merged by `Suggestions.mergeSourceResults`.
 * [search] runs one query with the source's default filters (`filtered`) or none; an empty filtered answer is tried
 * once without filters. A search that throws counts as empty unless every one throws.
 */
class SourceRowLoader(
    private val cache: SuggestionsCache,
    private val now: () -> Long,
    private val json: Json = Json,
    private val search: suspend (query: String, filtered: Boolean) -> List<SourceHit>,
) {
    private val serializer = ListSerializer(SourceCard.serializer())

    suspend fun load(sourceId: String, series: SourceHit, altTitles: List<String>): List<SourceCard> {
        val key = Suggestions.sourceCacheKey(sourceId, series.url)
        cache.get(key, now())?.let { return json.decodeFromString(serializer, it) }

        val queries = Suggestions.keywords(series.title, altTitles)
        val gate = Semaphore(Suggestions.MAX_CONCURRENT)
        val answers = coroutineScope {
            queries.map { query ->
                async {
                    gate.withPermit {
                        runCatching {
                            search(query, true).ifEmpty { search(query, false) }
                        }.onFailure { if (it is CancellationException) throw it }
                    }
                }
            }.awaitAll()
        }
        if (answers.isNotEmpty() && answers.all { it.isFailure }) throw answers.first().exceptionOrNull()!!

        val lists = answers.map { it.getOrNull().orEmpty() }
        val covers = mutableMapOf<String, String?>()
        lists.flatten().forEach { covers.putIfAbsent(it.url, it.cover) }
        val merged = Suggestions.mergeSourceResults(
            series = Suggestions.SourceEntry(series.url, series.title),
            searches = lists.map { list -> list.map { Suggestions.SourceEntry(it.url, it.title) } },
            library = emptySet(),
        ).map { SourceCard(it.url, it.title, covers[it.url], it.hits) }
        cache.put(
            key,
            json.encodeToString(serializer, merged),
            Suggestions.ttl(Suggestions.Row.SOURCE, merged.isEmpty()),
            now(),
        )
        return merged
    }
}

/**
 * The full From <source> list: the row's keyword searches, then their next pages a round at a time, merged by the
 * same rule up to `Suggestions.FULL_CAP`. An empty or repeated page ends its query. Titles already listed keep their
 * place and new ones follow, so the grid never moves under the user.
 */
class SourceFullList(
    private val series: SourceHit,
    altTitles: List<String>,
    private val search: suspend (query: String, page: Int, filtered: Boolean) -> List<SourceHit>,
) {
    private class Query(val text: String) {
        val hits = mutableListOf<SourceHit>()
        val urls = mutableSetOf<String>()
        var filtered = true
        var done = false
    }

    private val queries = Suggestions.keywords(series.title, altTitles).map(::Query)
    private var page = 0
    private var cards = emptyList<SourceCard>()

    val hasMore: Boolean
        get() = cards.size < Suggestions.FULL_CAP && page < Suggestions.FULL_PAGES && queries.any { !it.done }

    /** The list with the next page of every live query; throws only when every search of the first page fails. */
    suspend fun loadNext(): List<SourceCard> {
        if (!hasMore) return cards
        val next = page + 1
        val live = queries.filterNot { it.done }
        val gate = Semaphore(Suggestions.MAX_CONCURRENT)
        val answers = coroutineScope {
            live.map { query ->
                async {
                    gate.withPermit {
                        runCatching {
                            val hits = search(query.text, next, query.filtered)
                            if (next > 1 || hits.isNotEmpty()) {
                                hits
                            } else {
                                query.filtered = false
                                search(query.text, next, false)
                            }
                        }.onFailure { if (it is CancellationException) throw it }
                    }
                }
            }.awaitAll()
        }
        if (next == 1 && answers.isNotEmpty() && answers.all { it.isFailure }) {
            throw answers.first().exceptionOrNull()!!
        }
        page = next
        live.zip(answers).forEach { (query, answer) ->
            val hits = answer.getOrNull().orEmpty()
            val unseen = hits.filter { query.urls.add(it.url) }
            if (unseen.isEmpty()) query.done = true else query.hits += unseen
        }
        append()
        return cards
    }

    private fun append() {
        val covers = mutableMapOf<String, String?>()
        queries.forEach { query -> query.hits.forEach { covers.putIfAbsent(it.url, it.cover) } }
        val urls = cards.mapTo(HashSet()) { it.url }
        val titles = cards.mapTo(HashSet()) { Suggestions.normalise(it.title) }
        titles.remove("")
        val added = Suggestions.mergeSourceResults(
            series = Suggestions.SourceEntry(series.url, series.title),
            searches = queries.map { query -> query.hits.map { Suggestions.SourceEntry(it.url, it.title) } },
            library = emptySet(),
            cap = Suggestions.FULL_CAP,
        )
            .filter { it.url !in urls && Suggestions.normalise(it.title) !in titles }
            .map { SourceCard(it.url, it.title, covers[it.url], it.hits) }
        cards = (cards + added).take(Suggestions.FULL_CAP)
    }
}

/** What the Recommended row needs to know about the series; ids come from its trackers. */
data class RecommendedInput(
    val kind: SuggestionKind,
    val title: String,
    val synonyms: List<String> = emptyList(),
    val anilistId: Int? = null,
    val malId: Int? = null,
    val mangaUpdatesId: Int? = null,
    /** The providers the user left on. */
    val providers: Set<Suggestions.Provider> = Suggestions.Provider.entries.toSet(),
)

data class RecommendedResult(val items: List<RecommendedCard>, val failed: List<Suggestions.Provider>)

/**
 * The Recommended row: resolves the ids (trackers first, else an AniList search scored over the titles and a
 * MangaUpdates search), asks the providers in parallel and merges them. Each provider fails alone.
 */
class RecommendedLoader(
    private val remote: SuggestionsRemote,
    private val cache: SuggestionsCache,
    private val now: () -> Long,
    private val json: Json = Json,
) {
    private val serializer = ListSerializer(RecommendedCard.serializer())

    suspend fun load(input: RecommendedInput): RecommendedResult {
        val failed = mutableSetOf<Suggestions.Provider>()
        val wantAniList = Suggestions.Provider.ANILIST in input.providers
        val wantMangaUpdates =
            Suggestions.Provider.MANGAUPDATES in input.providers && input.kind == SuggestionKind.MANGA
        val wantMal = Suggestions.Provider.MYANIMELIST in input.providers

        var anilistId = input.anilistId
        var malId = input.malId
        if (anilistId == null && (wantAniList || (wantMal && malId == null))) {
            try {
                val match = Suggestions.matchAniList(
                    remote.aniListSearch(input.title, input.kind),
                    input.title,
                    input.synonyms,
                )
                anilistId = match?.id
                malId = malId ?: match?.idMal
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                if (wantAniList) failed += Suggestions.Provider.ANILIST
            }
        }
        var mangaUpdatesId = input.mangaUpdatesId
        if (mangaUpdatesId == null && wantMangaUpdates) {
            try {
                mangaUpdatesId = remote.mangaUpdatesSearch(input.title)
                    .map {
                        it to
                            Suggestions.similarity(Suggestions.normalise(input.title), Suggestions.normalise(it.title))
                    }
                    .filter { it.second >= Suggestions.ANILIST_THRESHOLD }
                    .maxByOrNull { it.second }?.first?.id
            } catch (e: Exception) {
                if (e is CancellationException) throw e
                failed += Suggestions.Provider.MANGAUPDATES
            }
        }

        val key = Suggestions.recommendedCacheKey(input.kind.key, anilistId, malId, mangaUpdatesId)
            ?: return RecommendedResult(emptyList(), failed.toList())
        if (failed.isEmpty()) {
            cache.get(key, now())?.let { return RecommendedResult(json.decodeFromString(serializer, it), emptyList()) }
        }

        val answers = coroutineScope {
            listOf(
                Suggestions.Provider.ANILIST to anilistId.takeIf { wantAniList },
                Suggestions.Provider.MANGAUPDATES to mangaUpdatesId.takeIf { wantMangaUpdates },
                Suggestions.Provider.MYANIMELIST to malId.takeIf { wantMal },
            ).mapNotNull { (provider, id) ->
                if (id == null) return@mapNotNull null
                provider to async {
                    runCatching {
                        when (provider) {
                            Suggestions.Provider.ANILIST -> remote.aniListRecommendations(id, input.kind)
                            Suggestions.Provider.MANGAUPDATES ->
                                ProviderRecommendations(remote.mangaUpdatesRecommendations(id))
                            Suggestions.Provider.MYANIMELIST ->
                                ProviderRecommendations(remote.jikanRecommendations(id, input.kind))
                        }
                    }.onFailure { if (it is CancellationException) throw it }
                }
            }.map { (provider, deferred) -> provider to deferred.await() }
        }
        val lists = mutableMapOf<Suggestions.Provider, List<Suggestions.Recommendation>>()
        var english = emptyMap<Int, String>()
        for ((provider, result) in answers) {
            result.onSuccess {
                lists[provider] = it.items
                if (provider == Suggestions.Provider.ANILIST) english = it.english
            }.onFailure { failed += provider }
        }
        val items = Suggestions.mergeRecommendations(lists, Suggestions.FULL_CAP).map { merged ->
            RecommendedCard(
                title = merged.title,
                cover = merged.cover,
                providers = merged.providers.map { it.key },
                ids = merged.ids.mapKeys { it.key.key },
                malId = merged.malId,
                score = merged.score,
                englishTitle = merged.ids[Suggestions.Provider.ANILIST]?.let(english::get),
            )
        }
        if (failed.isEmpty()) {
            cache.put(
                key,
                json.encodeToString(serializer, items),
                Suggestions.ttl(Suggestions.Row.RECOMMENDED, items.isEmpty()),
                now(),
            )
        }
        return RecommendedResult(items, Suggestions.Provider.entries.filter { it in failed })
    }
}
