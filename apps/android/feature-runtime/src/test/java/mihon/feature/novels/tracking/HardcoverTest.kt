package mihon.feature.novels.tracking

import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverNovelApi
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverRequests
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverSession
import eu.kanade.tachiyomi.data.track.hardcover.HardcoverTransport
import eu.kanade.tachiyomi.network.HttpException
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonObject
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelKind
import shiori.domain.novel.model.NovelTrack
import java.io.IOException

/** The answers are recorded in the shape of the API's (desktop's `hardcover.rs` samples); the titles are invented. */
class HardcoverTest {

    private fun resource(name: String) = javaClass.getResource("/novels/hardcover/$name")!!.readText()

    private val rowReading = resource("row_reading.json")

    private class Session(var token: String? = "tok", var user: Long? = 42) : HardcoverSession {
        override val isLoggedIn get() = token != null
        override fun token() = token
        override fun userId() = user
        override fun save(token: String, userId: Long, username: String) {
            this.token = token
            user = userId
        }
    }

    /** Answers by a part of the query; keeps every request that was sent. */
    private class Mock(private val answers: List<Pair<String, String>>) : HardcoverTransport {
        val sent = mutableListOf<Triple<String, String, JsonObject>>()

        override suspend fun run(token: String, query: String, variables: JsonObject): JsonObject {
            sent += Triple(token, query, variables)
            val answer = answers.firstOrNull { query.contains(it.first) }?.second
                ?: error("no answer for $query")
            return Json.parseToJsonElement(answer).jsonObject
        }

        fun bodies(part: String) = sent.filter { it.second.contains(part) }.map { it.third.toString() }
    }

    private fun track(progress: Double = 5.0, score: Double = 0.0, status: Long = 1, libraryId: Long? = 900) =
        NovelTrack(1, 5, 7702, 77, libraryId, "The Lantern Year", progress, 20, status, score, "u", 0, 0, false)

    @Test
    fun `statuses map both ways`() {
        for ((stored, hc) in listOf(1L to 2, 5L to 1, 2L to 3, 3L to 4, 4L to 5)) {
            HardcoverRequests.hcStatus(stored) shouldBe hc
            HardcoverRequests.storedStatus(hc).value shouldBe stored
        }
        HardcoverRequests.storedStatus(HardcoverRequests.IGNORED) shouldBe AnimeStatus.DROPPED
        HardcoverRequests.hcStatus(6) shouldBe HardcoverRequests.CURRENTLY_READING
    }

    @Test
    fun `tokens are cleaned`() {
        HardcoverRequests.cleanToken("  Bearer abc.def \n") shouldBe "abc.def"
        HardcoverRequests.cleanToken("\"abc\"") shouldBe "abc"
        HardcoverRequests.cleanToken("abc") shouldBe "abc"
    }

    @Test
    fun `progress converts through pages`() {
        HardcoverRequests.chaptersFor(100, 400, 20) shouldBe 5
        HardcoverRequests.pagesFor(5.0, 20, 400) shouldBe 100
        HardcoverRequests.pagesFor(25.0, 20, 400) shouldBe 400
        HardcoverRequests.pagesFor(5.0, 0, 400) shouldBe 0
        HardcoverRequests.chaptersFor(10, 0, 20) shouldBe 0
        HardcoverRequests.ratingOf(8.0) shouldBe 4.0
        HardcoverRequests.ratingOf(7.0) shouldBe 3.5
        HardcoverRequests.ratingOf(0.0) shouldBe null
    }

    @Test
    fun `a row becomes an entry`() {
        val row = Json.parseToJsonElement(rowReading).jsonObject
        val e = HardcoverRequests.entryOf(row, 20)!!
        e.libraryId shouldBe 900
        e.remoteId shouldBe 77
        e.status shouldBe AnimeStatus.WATCHING
        // 100 of the edition's 400 pages is a quarter of 20 chapters
        e.progress shouldBe 5
        e.score shouldBe 7.0
        e.remoteUrl shouldBe "https://hardcover.app/books/the-lantern-year"
        (e.updatedAt > 0) shouldBe true
        (e.startDate > 0) shouldBe true
        e.cover shouldBe "https://assets.example/c.jpg"
        // Without a chapter total the progress stays unknown
        HardcoverRequests.entryOf(row, 0)!!.progress shouldBe 0
        // Read means every chapter
        val done = Json.parseToJsonElement(rowReading.replace("\"status_id\":2", "\"status_id\":3")).jsonObject
        HardcoverRequests.entryOf(done, 20)!!.progress shouldBe 20
    }

    @Test
    fun `search documents become cards`() = runTest {
        val body = """{"search":{"error":null,"results":${resource("search.json")}}}"""
        val http = Mock(listOf("query_type" to body))
        val api = HardcoverNovelApi(Session(), http)
        val hits = api.search("lantern year")
        hits.size shouldBe 2
        hits[0].remoteId shouldBe 77
        hits[0].year shouldBe 2019
        hits[1].remoteUrl shouldBe "https://hardcover.app/id/book/78"
        http.sent[0].first shouldBe "tok"
        http.bodies("query_type")[0] shouldContain "lantern year"
        // The same results as JSON text
        val asText = JsonPrimitive(resource("search.json")).toString()
        HardcoverNovelApi(Session(), Mock(listOf("query_type" to """{"search":{"results":$asText}}""")))
            .search("x").size shouldBe 2
    }

    @Test
    fun `a login reads me and keeps the cleaned token`() = runTest {
        val session = Session(token = null, user = null)
        val http = Mock(listOf("me {" to """{"me":[{"id":42,"username":"reader"}]}"""))
        HardcoverNovelApi(session, http).login("Bearer secret")
        session.token shouldBe "secret"
        session.user shouldBe 42
        http.sent[0].first shouldBe "secret"
    }

    @Test
    fun `responses are judged`() {
        shouldThrow<AnimeTrackerAuthException> { HardcoverRequests.judge(401, "{}") }
        shouldThrow<AnimeTrackerAuthException> {
            HardcoverRequests.judge(
                200,
                """{"errors":[{"message":"Could not verify JWT: JWTExpired","extensions":{"code":"invalid-jwt"}}]}""",
            )
        }
        shouldThrow<HttpException> { HardcoverRequests.judge(429, "{}") }.code shouldBe 429
        shouldThrow<IOException> { HardcoverRequests.judge(403, "{}") }.message shouldContain "refused this token"
        shouldThrow<IOException> {
            HardcoverRequests.judge(200, """{"errors":[{"message":"nope"}]}""")
        }.message shouldContain "nope"
        HardcoverRequests.judge(200, """{"data":{"a":1}}""").toString() shouldBe """{"a":1}"""
    }

    @Test
    fun `an existing row is taken, else the book is added as Want to read`() = runTest {
        val found = Mock(listOf("user_books(where" to """{"user_books":[$rowReading]}"""))
        val entry = HardcoverNovelApi(Session(), found).getEntry(77, 20)!!
        (entry.libraryId to entry.progress) shouldBe (900L to 5)

        val none = Mock(
            listOf(
                "user_books(where" to """{"user_books":[]}""",
                "insert_user_book" to """{"insert_user_book":{"error":null,"id":901,"user_book":null}}""",
                "user_books_by_pk" to """{"user_books_by_pk":${resource("row_new.json")}}""",
            ),
        )
        val api = HardcoverNovelApi(Session(), none)
        api.getEntry(77, 20) shouldBe null
        val saved = api.save(track(progress = 0.0, status = 5, libraryId = null))
        saved.libraryId shouldBe 901
        val sent = none.bodies("insert_user_book")[0]
        sent shouldContain "\"status_id\":1"
        sent shouldContain "\"book_id\":77"
    }

    @Test
    fun `a mutation error is reported`() = runTest {
        val http = Mock(
            listOf(
                "user_books(where" to """{"user_books":[]}""",
                "insert_user_book" to """{"insert_user_book":{"error":"Book not found","id":null,"user_book":null}}""",
            ),
        )
        shouldThrow<IOException> { HardcoverNovelApi(Session(), http).save(track(libraryId = null)) }
            .message shouldContain "Book not found"
    }

    @Test
    fun `save sends only what changed and reads before it writes`() = runTest {
        val http = Mock(
            listOf(
                "user_books_by_pk" to """{"user_books_by_pk":$rowReading}""",
                "update_user_book_read" to resource("update_read.json"),
                "update_user_book(" to resource("update_rating.json"),
            ),
        )
        // Reading as it is, a new rating (8 of 10 is 4 stars) and chapter 10 of 20 (200 of 400 pages)
        val saved = HardcoverNovelApi(Session(), http).save(track(progress = 10.0, score = 8.0))
        saved.libraryId shouldBe 900
        val update = http.bodies("update_user_book(")[0]
        update shouldContain "\"rating\":4.0"
        update shouldNotContain "status_id"
        val read = http.bodies("update_user_book_read")[0]
        read shouldContain "\"progress_pages\":200"
    }

    @Test
    fun `save with nothing new writes nothing`() = runTest {
        val http = Mock(listOf("user_books_by_pk" to """{"user_books_by_pk":$rowReading}"""))
        // 5 of 20 chapters is page 100 already, and 7 of 10 is the 3.5 stars it has
        HardcoverNovelApi(Session(), http).save(track(progress = 5.0, score = 7.0))
        http.sent.size shouldBe 1
    }

    @Test
    fun `a changed status is sent and without pages progress is skipped`() = runTest {
        val http = Mock(
            listOf(
                "user_books_by_pk" to """{"user_books_by_pk":${resource("row_want.json")}}""",
                "update_user_book(" to resource("update_status.json"),
            ),
        )
        HardcoverNovelApi(Session(), http).save(track())
        http.sent.size shouldBe 2
        http.bodies("update_user_book(")[0] shouldContain "\"status_id\":2"
    }

    @Test
    fun `delete and list`() = runTest {
        val read = """{"id":901,"status_id":3,"book":{"id":78,"title":"Read"}}"""
        val http = Mock(
            listOf(
                "delete_user_book" to """{"delete_user_book":{"id":900}}""",
                "\$offset" to """{"user_books":[$rowReading,$read]}""",
            ),
        )
        val api = HardcoverNovelApi(Session(), http)
        api.delete(track())
        http.bodies("delete_user_book")[0] shouldContain "\"id\":900"
        val items = api.list()
        items.map { it.remoteId } shouldBe listOf(77L, 78L)
        items[0].cover shouldBe "https://assets.example/c.jpg"
        http.sent.last().second shouldContain "_in: [1, 2, 3, 4, 5]"
    }

    @Test
    fun `books list Hardcover first and other novels last`() {
        val ids = listOf(2L, 1L, 7702L)
        NovelTrackingRules.order(ids, NovelKind.BOOK) { it } shouldBe listOf(7702L, 2L, 1L)
        NovelTrackingRules.order(ids, NovelKind.LIGHT) { it } shouldBe listOf(2L, 1L, 7702L)
        NovelTrackingRules.order(listOf(7702L, 2L), NovelKind.WEB) { it } shouldBe listOf(2L, 7702L)
    }
}
