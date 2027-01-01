package mihon.feature.media.stremio

import io.kotest.matchers.nulls.shouldBeNull
import io.kotest.matchers.shouldBe
import mihon.feature.media.core.CinemetaClient
import org.junit.jupiter.api.Test

class EngineTitleIdsTest {

    @Test
    fun `engine ids are the cs3 ones`() {
        EngineTitleIds.isEngineId("cs3:ext:YWJj") shouldBe true
        EngineTitleIds.isEngineId("tt0944947") shouldBe false
    }

    @Test
    fun `saved IMDb and TMDB ids are used and invalid ones dropped`() {
        EngineTitleIds.known(mapOf("imdb" to "tt1234567", "tmdb" to "99")) shouldBe
            EngineTitleIds.Ids("tt1234567", "99")
        EngineTitleIds.known(mapOf("imdb" to "nope", "tmdb" to "99")) shouldBe EngineTitleIds.Ids(null, "99")
        EngineTitleIds.known(mapOf("imdb" to "tt", "tmdb" to "x")).shouldBeNull()
        EngineTitleIds.known(emptyMap()).shouldBeNull()
    }

    @Test
    fun `add-ons are asked by series IMDb id with season and episode, or movie id`() {
        val ids = EngineTitleIds.Ids("tt1234567", null)
        EngineTitleIds.ref(ids, movie = false, season = 2, episode = 5) shouldBe StremioRef("series", "tt1234567:2:5")
        EngineTitleIds.ref(ids, movie = false, season = 0, episode = 0) shouldBe StremioRef("series", "tt1234567:1:1")
        EngineTitleIds.ref(ids, movie = true, season = 1, episode = 1) shouldBe StremioRef("movie", "tt1234567")
    }

    @Test
    fun `no IMDb id means no add-on lane request`() {
        EngineTitleIds.ref(EngineTitleIds.Ids(null, "99"), movie = true, season = 1, episode = 1).shouldBeNull()
        EngineTitleIds.ref(null, movie = false, season = 1, episode = 1).shouldBeNull()
    }

    private val body = """{"metas":[
        {"id":"tt0000001","type":"series","name":"Tulsa King","releaseInfo":"2022-"},
        {"id":"tt0000002","type":"movie","name":"Tulsa King","releaseInfo":"2022"},
        {"id":"tt0000003","type":"series","name":"Tulsa Kingdom","releaseInfo":"2022"}
    ]}"""

    @Test
    fun `a name lookup takes only the same type, title and a year within one`() {
        CinemetaClient.closeImdb(body, "tulsa king!", 2022, "series") shouldBe "tt0000001"
        CinemetaClient.closeImdb(body, "Tulsa King", 2023, "series") shouldBe "tt0000001"
        CinemetaClient.closeImdb(body, "Tulsa King", 2024, "series").shouldBeNull()
        CinemetaClient.closeImdb(body, "Tulsa King", 2022, "movie") shouldBe "tt0000002"
        CinemetaClient.closeImdb(body, "Other", 2022, "series").shouldBeNull()
        CinemetaClient.closeImdb("not json", "Tulsa King", 2022, "series").shouldBeNull()
    }
}
