package mihon.feature.suggestions

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.delay
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import java.io.IOException
import java.util.concurrent.atomic.AtomicInteger

class SuggestionsLoadersTest {

    private class FakeRemote(
        var candidates: List<Suggestions.AniListCandidate> = emptyList(),
        var anilist: List<Suggestions.Recommendation> = emptyList(),
        var english: Map<Int, String> = emptyMap(),
        var muSearch: List<MangaUpdatesCandidate> = emptyList(),
        var mangaUpdates: List<Suggestions.Recommendation> = emptyList(),
        var jikan: List<Suggestions.Recommendation> = emptyList(),
        var failing: Set<String> = emptySet(),
    ) : SuggestionsRemote {
        val calls = mutableListOf<String>()

        private fun call(name: String) {
            calls += name
            if (name in failing) throw IOException(name)
        }

        override suspend fun aniListSearch(title: String, kind: SuggestionKind): List<Suggestions.AniListCandidate> {
            call("al-search")
            return candidates
        }

        override suspend fun aniListRecommendations(id: Int, kind: SuggestionKind): ProviderRecommendations {
            call("al-recs:$id")
            return ProviderRecommendations(anilist, english)
        }

        override suspend fun mangaUpdatesSearch(title: String): List<MangaUpdatesCandidate> {
            call("mu-search")
            return muSearch
        }

        override suspend fun mangaUpdatesRecommendations(id: Int): List<Suggestions.Recommendation> {
            call("mu-recs:$id")
            return mangaUpdates
        }

        override suspend fun jikanRecommendations(malId: Int, kind: SuggestionKind): List<Suggestions.Recommendation> {
            call("jikan:$malId")
            return jikan
        }
    }

    private fun rec(id: Int, title: String, mal: Int? = null) = Suggestions.Recommendation(id, mal, title)

    private val cache = MemorySuggestionsCache()
    private var clock = 1_000L

    private fun loader(remote: SuggestionsRemote) = RecommendedLoader(remote, cache, { clock })

    @Test
    fun `tracker ids skip the searches and the providers merge`() = runTest {
        val remote = FakeRemote(
            anilist = listOf(rec(1, "Brushfire Saga", mal = 70), rec(2, "Atlas of Wands")),
            english = mapOf(1 to "Brushfire Saga EN"),
            mangaUpdates = listOf(rec(9, "Brushfire Saga")),
            jikan = listOf(rec(70, "Brushfire Saga")),
        )
        val result = loader(remote).load(
            RecommendedInput(SuggestionKind.MANGA, "Lantern Atelier", anilistId = 5, malId = 50, mangaUpdatesId = 55),
        )
        result.failed shouldBe emptyList()
        remote.calls.filter { it.endsWith("search") } shouldBe emptyList()
        result.items.map { it.title } shouldBe listOf("Brushfire Saga", "Atlas of Wands")
        result.items[0].providers shouldBe listOf("anilist", "mangaupdates", "myanimelist")
        result.items[0].englishTitle shouldBe "Brushfire Saga EN"
        result.items[0].displayTitle(english = true) shouldBe "Brushfire Saga EN"
        result.items[1].displayTitle(english = true) shouldBe "Atlas of Wands"
    }

    @Test
    fun `an untracked series is matched on AniList, which feeds MyAnimeList`() = runTest {
        val remote = FakeRemote(
            candidates = listOf(Suggestions.AniListCandidate(5, 50, "Lantern Atelier", null, null, emptyList())),
            anilist = listOf(rec(1, "A")),
            jikan = listOf(rec(70, "B")),
            muSearch = listOf(MangaUpdatesCandidate(55, "Lantern Atelier")),
            mangaUpdates = listOf(rec(9, "C")),
        )
        val result = loader(remote).load(RecommendedInput(SuggestionKind.MANGA, "Lantern Atelier"))
        remote.calls shouldBe listOf("al-search", "mu-search", "al-recs:5", "mu-recs:55", "jikan:50")
        result.items.size shouldBe 3
    }

    @Test
    fun `no match under the threshold means no ids and an empty row`() = runTest {
        val remote = FakeRemote(
            candidates = listOf(Suggestions.AniListCandidate(5, 50, "Something Else", null, null, emptyList())),
            muSearch = listOf(MangaUpdatesCandidate(55, "Entirely Different")),
        )
        val result = loader(remote).load(RecommendedInput(SuggestionKind.MANGA, "Lantern Atelier"))
        result.items shouldBe emptyList()
        result.failed shouldBe emptyList()
    }

    @Test
    fun `a provider fails alone and the row is not cached`() = runTest {
        val remote = FakeRemote(
            anilist = listOf(rec(1, "A")),
            failing = setOf("mu-recs:55"),
            mangaUpdates = listOf(rec(9, "C")),
        )
        val input = RecommendedInput(SuggestionKind.MANGA, "Lantern Atelier", anilistId = 5, mangaUpdatesId = 55)
        val first = loader(remote).load(input)
        first.items.map { it.title } shouldBe listOf("A")
        first.failed shouldBe listOf(Suggestions.Provider.MANGAUPDATES)

        remote.failing = emptySet()
        val second = loader(remote).load(input)
        second.failed shouldBe emptyList()
        second.items.map { it.title }.toSet() shouldBe setOf("A", "C")
    }

    @Test
    fun `a good answer is cached for seven days`() = runTest {
        val remote = FakeRemote(anilist = listOf(rec(1, "A")))
        val input =
            RecommendedInput(SuggestionKind.MANGA, "T", anilistId = 5, providers = setOf(Suggestions.Provider.ANILIST))
        loader(remote).load(input)
        loader(remote).load(input)
        remote.calls.count { it.startsWith("al-recs") } shouldBe 1

        clock += Suggestions.RECOMMENDED_TTL - 1
        loader(remote).load(input)
        remote.calls.count { it.startsWith("al-recs") } shouldBe 1
        clock += 1
        loader(remote).load(input)
        remote.calls.count { it.startsWith("al-recs") } shouldBe 2
    }

    @Test
    fun `an empty answer is cached for one day`() = runTest {
        val remote = FakeRemote()
        val input =
            RecommendedInput(SuggestionKind.MANGA, "T", anilistId = 5, providers = setOf(Suggestions.Provider.ANILIST))
        loader(remote).load(input)
        clock += Suggestions.EMPTY_TTL - 1
        loader(remote).load(input)
        remote.calls.size shouldBe 1
        clock += 1
        loader(remote).load(input)
        remote.calls.size shouldBe 2
    }

    @Test
    fun `a switched off provider is not asked`() = runTest {
        val remote = FakeRemote(anilist = listOf(rec(1, "A")))
        loader(remote).load(
            RecommendedInput(
                SuggestionKind.MANGA,
                "T",
                anilistId = 5,
                malId = 50,
                mangaUpdatesId = 55,
                providers = setOf(Suggestions.Provider.ANILIST),
            ),
        )
        remote.calls shouldBe listOf("al-recs:5")
    }

    @Test
    fun `anime has no MangaUpdates`() = runTest {
        val remote = FakeRemote(anilist = listOf(rec(1, "A")))
        loader(remote).load(RecommendedInput(SuggestionKind.ANIME, "T", anilistId = 5, mangaUpdatesId = 55))
        remote.calls shouldBe listOf("al-recs:5")
    }

    @Test
    fun `anime recommendations use AniList and Jikan and their own cache key`() = runTest {
        val remote = FakeRemote(anilist = listOf(rec(1, "A", mal = 70)), jikan = listOf(rec(70, "A"), rec(71, "B")))
        val input = RecommendedInput(SuggestionKind.ANIME, "Lantern Atelier", anilistId = 5, malId = 50)
        val result = loader(remote).load(input)
        result.items.map { it.title } shouldBe listOf("A", "B")
        result.items[0].providers shouldBe listOf("anilist", "myanimelist")
        remote.calls shouldBe listOf("al-recs:5", "jikan:50")
        Suggestions.recommendedCacheKey("anime", 5, 50, null) shouldBe "suggestions:rec:anime:al5:mal50:mu-"
        // The manga row of the same ids is a different cache entry (MAL ids repeat between the two).
        loader(remote).load(input.copy(kind = SuggestionKind.MANGA))
        remote.calls.count { it.startsWith("al-recs") } shouldBe 2
    }

    @Test
    fun `provider links follow the kind`() {
        val card =
            RecommendedCard(
                "A",
                null,
                listOf("anilist", "myanimelist"),
                mapOf("anilist" to 1, "myanimelist" to 2),
                2,
                5,
            )
        card.providerUrl(Suggestions.Provider.ANILIST, SuggestionKind.ANIME) shouldBe "https://anilist.co/anime/1"
        card.providerUrl(Suggestions.Provider.MYANIMELIST, SuggestionKind.MANGA) shouldBe
            "https://myanimelist.net/manga/2"
        card.providerUrl(Suggestions.Provider.MANGAUPDATES, SuggestionKind.MANGA) shouldBe null
    }

    // From <source>

    private fun hit(url: String, title: String) = SourceHit(url, title, "https://img.example/$url.jpg")

    @Test
    fun `source row runs at most six searches, three at a time, retrying empty ones without filters`() = runTest {
        val running = AtomicInteger()
        var peak = 0
        val queries = mutableListOf<Pair<String, Boolean>>()
        val loader = SourceRowLoader(cache, { clock }) { query, filtered ->
            queries += query to filtered
            peak = maxOf(peak, running.incrementAndGet())
            delay(10)
            running.decrementAndGet()
            when {
                query == "The Lantern Keeper's Daughter" && filtered -> emptyList()
                else -> listOf(hit("/a", "Ink & Ember"), hit("/b-$query", "Other $query"))
            }
        }
        val cards = loader.load(
            "42",
            SourceHit("/self", "The Lantern Keeper's Daughter", null),
            listOf("Lantern Daughter Alt"),
        )
        (queries.size <= 6 + 1) shouldBe true
        queries.first { it.first == "The Lantern Keeper's Daughter" && !it.second }.second shouldBe false
        (peak <= Suggestions.MAX_CONCURRENT) shouldBe true
        cards.first().url shouldBe "/a"
        cards.first().hits shouldBe queries.map { it.first }.distinct().size
        cards.first().cover shouldBe "https://img.example//a.jpg"
        (cards.size <= Suggestions.ROW_CAP) shouldBe true
    }

    @Test
    fun `a media source search that ignores filters is not repeated`() = runTest {
        val queries = mutableListOf<String>()
        val loader = SourceRowLoader(cache, { clock }) { query, filtered ->
            if (filtered) queries += query
            if (filtered) listOf(hit("/n-$query", "Neighbour $query")) else emptyList()
        }
        val cards = loader.load("9", SourceHit("/series", "Lantern Atelier", null), listOf("Alt Name"))
        queries.distinct().size shouldBe queries.size
        cards.size shouldBe queries.size
    }

    @Test
    fun `source row drops the series itself`() = runTest {
        val loader = SourceRowLoader(cache, { clock }) { _, _ ->
            listOf(hit("/self", "Lantern Atelier"), hit("/copy", "lantern atelier!"), hit("/x", "Glass Garden"))
        }
        loader.load("42", SourceHit("/self", "Lantern Atelier", null), emptyList()).map { it.url } shouldBe listOf("/x")
    }

    @Test
    fun `source row is cached for a day by source and url`() = runTest {
        var calls = 0
        val loader = SourceRowLoader(cache, { clock }) { _, _ ->
            calls++
            listOf(hit("/x", "Glass Garden"))
        }
        val series = SourceHit("/self", "Lantern", null)
        loader.load("42", series, emptyList())
        val after = calls
        loader.load("42", series, emptyList())
        calls shouldBe after
        loader.load("43", series, emptyList())
        (calls > after) shouldBe true
        clock += Suggestions.SOURCE_TTL
        val again = calls
        loader.load("42", series, emptyList())
        (calls > again) shouldBe true
    }

    @Test
    fun `source row fails only when every search fails`() = runTest {
        val allFail = SourceRowLoader(cache, { clock }) { _, _ -> throw IOException("down") }
        shouldThrow<IOException> { allFail.load("1", SourceHit("/s", "Lantern Atelier", null), emptyList()) }

        val someFail = SourceRowLoader(cache, { clock }) { query, _ ->
            if (query == "Lantern Atelier") throw IOException("down") else listOf(hit("/x", "Glass Garden"))
        }
        someFail.load("2", SourceHit("/s", "Lantern Atelier", null), emptyList()).map { it.url } shouldBe listOf("/x")
    }

    // The full From <source> list

    @Test
    fun `the full list pages each query until an empty or repeated page and keeps what it showed in place`() = runTest {
        val asked = mutableListOf<Pair<String, Int>>()
        val list = SourceFullList(SourceHit("/self", "Lantern Atelier", null), emptyList()) { query, page, _ ->
            asked += query to page
            when {
                query == "Lantern Atelier" && page < 3 -> listOf(hit("/a$page", "First $page"))
                query == "Lantern Atelier" -> emptyList()
                // The other queries ignore the page number.
                else -> listOf(hit("/$query", "Word $query"))
            }
        }
        val first = list.loadNext()
        val second = list.loadNext()
        second.take(first.size) shouldBe first
        second.drop(first.size).map { it.url } shouldBe listOf("/a2")
        list.hasMore shouldBe true
        list.loadNext() shouldBe second
        list.hasMore shouldBe false
        asked.count { it.first == "Lantern Atelier" } shouldBe 3
        asked.filter { it.first != "Lantern Atelier" }.maxOf { it.second } shouldBe 2
    }

    @Test
    fun `the full list stops at its page and title caps`() = runTest {
        var size = 1
        fun list() = SourceFullList(SourceHit("/self", "Lantern", null), emptyList()) { _, page, _ ->
            List(size) { hit("/$page-$it", "Title $page $it") }
        }
        val few = list()
        repeat(Suggestions.FULL_PAGES + 1) { few.loadNext() }
        few.loadNext().size shouldBe Suggestions.FULL_PAGES
        few.hasMore shouldBe false

        size = 200
        val many = list()
        many.loadNext()
        many.loadNext().size shouldBe Suggestions.FULL_CAP
        many.hasMore shouldBe false
    }
}
