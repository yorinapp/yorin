package mihon.feature.suggestions

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

/** Recorded (shortened, made-up) answers of the three public APIs. */
class SuggestionsParsingTest {

    @Test
    fun `AniList search candidates`() {
        val body = """
            {"data":{"Page":{"media":[
              {"id":101,"idMal":5001,"title":{"romaji":"Rantan Atorie","english":"Lantern Atelier","native":null},
               "synonyms":["Lantern Studio"]},
              {"id":102,"idMal":null,"title":{"romaji":"Other","english":null,"native":"別"},"synonyms":[]},
              {"title":{"romaji":"No id"}}
            ]}}}
        """.trimIndent()
        SuggestionsParsing.aniListCandidates(body) shouldBe listOf(
            Suggestions.AniListCandidate(101, 5001, "Rantan Atorie", "Lantern Atelier", null, listOf("Lantern Studio")),
            Suggestions.AniListCandidate(102, null, "Other", null, "別", emptyList()),
        )
    }

    @Test
    fun `AniList recommendations keep rating, MAL id, covers and the English title`() {
        val body = """
            {"data":{"Media":{"recommendations":{"nodes":[
              {"rating":12,"mediaRecommendation":{"id":7,"idMal":70,
                "title":{"userPreferred":"Fude no Hono","romaji":"Fude no Hono","english":"Brushfire Saga","native":"筆"},
                "synonyms":["Brushfire"],"coverImage":{"large":"https://img.example/7.jpg"}}},
              {"rating":-3,"mediaRecommendation":{"id":8,"idMal":null,
                "title":{"userPreferred":"Down Voted","romaji":null,"english":null,"native":null},
                "synonyms":[],"coverImage":null}},
              {"rating":1,"mediaRecommendation":null}
            ]}}}}
        """.trimIndent()
        val parsed = SuggestionsParsing.aniListRecommendations(body)
        parsed.items shouldBe listOf(
            Suggestions.Recommendation(
                id = 7,
                malId = 70,
                title = "Fude no Hono",
                altTitles = listOf("Brushfire Saga", "筆", "Brushfire"),
                cover = "https://img.example/7.jpg",
                rating = 12,
            ),
            Suggestions.Recommendation(id = 8, title = "Down Voted", rating = -3),
        )
        parsed.english shouldBe mapOf(7 to "Brushfire Saga")
    }

    @Test
    fun `AniList answers without data are empty`() {
        SuggestionsParsing.aniListRecommendations("""{"data":{"Media":null}}""").items shouldBe emptyList()
        SuggestionsParsing.aniListCandidates("""{"data":{"Page":{"media":[]}}}""") shouldBe emptyList()
    }

    @Test
    fun `MangaUpdates search and recommendations`() {
        SuggestionsParsing.mangaUpdatesCandidates(
            """{"total_hits":2,"results":[{"record":{"series_id":55,"title":"Lantern Atelier"}},{"hit_title":"x"}]}""",
        ) shouldBe listOf(MangaUpdatesCandidate(55, "Lantern Atelier"))

        val series = """
            {"series_id":55,
             "recommendations":[{"series_name":"Low","series_id":1,"weight":2},{"series_name":"High","series_id":2,"weight":9}],
             "category_recommendations":[{"series_name":"High","series_id":2,"weight":4},{"series_name":"Cat","series_id":3,"weight":1}]}
        """.trimIndent()
        SuggestionsParsing.mangaUpdatesRecommendations(series).map { it.id to it.title } shouldBe
            listOf(2 to "High", 1 to "Low", 3 to "Cat")
    }

    @Test
    fun `Jikan recommendations`() {
        val body = """
            {"data":[
              {"entry":{"mal_id":70,"title":"Brushfire Saga","images":{"jpg":{"image_url":"https://img.example/70.jpg"}}},"votes":9},
              {"entry":{"mal_id":71,"title":"No Image","images":{}},"votes":2},
              {"entry":{"title":"No id"}}
            ]}
        """.trimIndent()
        SuggestionsParsing.jikanRecommendations(body) shouldBe listOf(
            Suggestions.Recommendation(70, title = "Brushfire Saga", cover = "https://img.example/70.jpg"),
            Suggestions.Recommendation(71, title = "No Image"),
        )
    }
}
