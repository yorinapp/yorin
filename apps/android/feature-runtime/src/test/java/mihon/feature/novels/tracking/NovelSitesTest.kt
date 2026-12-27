package mihon.feature.novels.tracking

import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerAuthException
import eu.kanade.tachiyomi.data.track.novel.RequestGate
import eu.kanade.tachiyomi.data.track.novel.WebReply
import eu.kanade.tachiyomi.data.track.novel.WebSession
import eu.kanade.tachiyomi.data.track.novel.WebTransport
import eu.kanade.tachiyomi.data.track.novellist.NovelListApi
import eu.kanade.tachiyomi.data.track.novellist.NovelListAuth
import eu.kanade.tachiyomi.data.track.novellist.NovelListIds
import eu.kanade.tachiyomi.data.track.novellist.NovelListPages
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesApi
import eu.kanade.tachiyomi.data.track.novelupdates.NovelUpdatesPages
import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import io.kotest.matchers.string.shouldNotContain
import kotlinx.coroutines.test.runTest
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.FormBody
import okhttp3.Request
import okio.Buffer
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelTrack
import java.io.IOException
import java.util.Base64

/** Novel Updates and NovelList: the pages and answers are small invented samples in the shape the sites use. */
class NovelSitesTest {

    private class Session(var value: String? = "secret") : WebSession {
        override val isLoggedIn get() = value != null
        override fun secret() = value
        override fun save(secret: String) {
            value = secret
        }
    }

    /** Answers by a scripted function and keeps every request. */
    private class Script(private val answer: (Request) -> WebReply) : WebTransport {
        val sent = mutableListOf<Request>()

        override suspend fun send(request: Request): WebReply {
            sent += request
            return answer(request)
        }
    }

    private fun form(request: Request): Map<String, String> {
        val body = request.body as FormBody
        return (0 until body.size).associate { body.name(it) to body.value(it) }
    }

    private fun bodyText(request: Request): String = Buffer().also { request.body!!.writeTo(it) }.readUtf8()

    private fun track(status: AnimeStatus, chapters: Double, remoteId: Long = 77, url: String = "") = NovelTrack(
        id = 1,
        novelId = 1,
        trackerId = 7710,
        remoteId = remoteId,
        libraryId = null,
        title = "Sample",
        lastChapterRead = chapters,
        totalChapters = 0,
        status = status.value,
        score = 0.0,
        remoteUrl = url,
        startDate = 0,
        finishDate = 0,
        private = false,
    )

    // Novel Updates

    private val searchHtml = """
        <html><body>
        <div class="search_main_box_nu">
          <div class="search_img_nu"><img src="/img/a.jpg"></div>
          <div class="search_body_nu">
            <div class="search_title"><span class="rl_icons_en" id="sid1234"></span>
              <a href="https://www.novelupdates.com/series/sample-one/">Sample One</a></div>
          </div>
        </div>
        <div class="search_main_box_nu">
          <div class="search_title"><a href="/series/no-id/">No Id</a></div>
        </div>
        <div class="search_main_box_nu">
          <div class="search_title"><span id="sid55"></span><a href="/series/sample-two/">Sample Two</a></div>
        </div>
        </body></html>
    """.trimIndent()

    @Test
    fun `search results keep numeric ids and drop the ones without`() {
        val hits = NovelUpdatesPages.parseSearch(searchHtml)
        hits.map { it.id to it.title } shouldBe listOf(1234L to "Sample One", 55L to "Sample Two")
        hits[0].url shouldBe "https://www.novelupdates.com/series/sample-one/"
        hits[0].cover shouldBe "https://www.novelupdates.com/img/a.jpg"
        hits[1].url shouldBe "https://www.novelupdates.com/series/sample-two/"
        NovelUpdatesPages.parseSearch("<html>nothing</html>") shouldBe emptyList()
    }

    @Test
    fun `series id from the shortlink, the stats link or the hidden input`() {
        val shortlink = """<link rel="shortlink" href="https://www.novelupdates.com/?p=4321">"""
        NovelUpdatesPages.parseSeriesId(shortlink) shouldBe 4321
        NovelUpdatesPages.parseSeriesId("""<a href="/activity-stats/?seriesid=99">x</a>""") shouldBe 99
        NovelUpdatesPages.parseSeriesId("""<input id="mypostid" value="12">""") shouldBe 12
        NovelUpdatesPages.parseSeriesId("<p>none</p>") shouldBe null
    }

    @Test
    fun `listing tells not listed, a list, or unknown`() {
        NovelUpdatesPages.parseListing("""<div class="sticon"><img src="/i/addme.png"></div>""") shouldBe
            NovelUpdatesPages.Listing.NotListed
        NovelUpdatesPages.parseListing(
            """<div class="sticon"><span class="sttitle"><a href="/reading-list/?list=3">On Hold</a></span></div>""",
        ) shouldBe NovelUpdatesPages.Listing.On(3)
        NovelUpdatesPages.parseListing("<div>login please</div>") shouldBe NovelUpdatesPages.Listing.Unknown
        NovelUpdatesPages.parseListing("""<div class="sticon"><b>?</b></div>""") shouldBe
            NovelUpdatesPages.Listing.Unknown
    }

    @Test
    fun `lists map to statuses and back`() {
        listOf(0, 1, 2, 3, 4).map { NovelUpdatesPages.statusOfList(it) } shouldBe listOf(
            AnimeStatus.WATCHING,
            AnimeStatus.COMPLETED,
            AnimeStatus.PLAN_TO_WATCH,
            AnimeStatus.ON_HOLD,
            AnimeStatus.DROPPED,
        )
        AnimeStatus.entries.map { NovelUpdatesPages.listOfStatus(it) } shouldBe listOf(0, 1, 3, 4, 2, 0)
        NovelUpdatesPages.statusOfList(9) shouldBe AnimeStatus.WATCHING
    }

    @Test
    fun `login cookie is the wordpress one`() {
        NovelUpdatesPages.isLoggedInCookie("a=1; wordpress_logged_in_abc=xyz") shouldBe true
        NovelUpdatesPages.isLoggedInCookie("a=1; cf_clearance=2") shouldBe false
        NovelUpdatesPages.isLoggedInCookie(null) shouldBe false
    }

    @Test
    fun `notes answer is read with the stray zero`() {
        val answer = """{"notes":"loved it\nTotal Chapters Read: 12","tags":"fav, long"}0"""
        val notes = NovelUpdatesPages.parseNotes(answer)!!
        notes.tags shouldBe "fav, long"
        NovelUpdatesPages.progressOf(notes.notes) shouldBe 12
        NovelUpdatesPages.parseNotes("""{"notes":"","tags":""}""") shouldBe NovelUpdatesPages.Notes("", "")
        NovelUpdatesPages.parseNotes("0") shouldBe null
        NovelUpdatesPages.parseNotes("<html>login</html>") shouldBe null
        NovelUpdatesPages.parseNotes("""{"other":1}""") shouldBe null
    }

    @Test
    fun `progress is written into the notes and the rest stays`() {
        NovelUpdatesPages.withProgress("", 5) shouldBe "total chapters read: 5"
        NovelUpdatesPages.withProgress("my words", 5) shouldBe "my words\ntotal chapters read: 5"
        NovelUpdatesPages.withProgress("my words<br/>more", 5) shouldBe "my words<br/>more<br/>total chapters read: 5"
        NovelUpdatesPages.withProgress("a\nTotal chapters read: 2\nb", 9) shouldBe "a\ntotal chapters read: 9\nb"
        NovelUpdatesPages.progressOf("nothing here") shouldBe 0
    }

    private val notesAnswer = """{"notes":"keep me\ntotal chapters read: 3","tags":"t1,t2"}0"""

    private fun updatesApi(session: Session, answer: (Request) -> WebReply): Pair<NovelUpdatesApi, Script> {
        val script = Script(answer)
        return NovelUpdatesApi(session, script, RequestGate(0)) to script
    }

    @Test
    fun `a chapter read moves the list once and writes the notes with the user's text kept`() = runTest {
        val (api, script) = updatesApi(Session("wordpress_logged_in_x=1")) { request ->
            when {
                request.url.encodedPath == "/updatelist.php" -> WebReply(200, "ok")
                request.method == "POST" && form(request)["action"] == "wi_notestagsfic" -> WebReply(200, notesAnswer)
                else -> WebReply(200, "0")
            }
        }
        api.save(track(AnimeStatus.WATCHING, 8.0))
        script.sent.size shouldBe 3
        script.sent[0].url.toString() shouldContain "sid=77&lid=0&act=move"
        script.sent[0].header("Cookie") shouldBe "wordpress_logged_in_x=1"
        script.sent[0].header("Referer") shouldBe "https://www.novelupdates.com/"
        script.sent[0].header("User-Agent") shouldContain "Mozilla"
        val write = form(script.sent[2])
        write["action"] shouldBe "wi_rlnotes"
        write["strSID"] shouldBe "77"
        write["strNotes"] shouldBe "keep me\ntotal chapters read: 8"
        write["strTags"] shouldBe "t1,t2"

        // The same list again: no move; the same chapters: no write
        script.sent.clear()
        api.save(track(AnimeStatus.WATCHING, 3.0))
        script.sent.size shouldBe 1
        script.sent[0].method shouldBe "POST"
    }

    @Test
    fun `an unreadable notes answer stops before anything is written`() = runTest {
        val (api, script) = updatesApi(Session()) { request ->
            if (request.url.encodedPath == "/updatelist.php") WebReply(200, "ok") else WebReply(200, "0")
        }
        shouldThrow<IOException> { api.save(track(AnimeStatus.WATCHING, 8.0)) }
        script.sent.none { it.body != null && form(it)["action"] == "wi_rlnotes" } shouldBe true
    }

    @Test
    fun `entry reads the list and the chapters, or null when not listed`() = runTest {
        val listed =
            """<div class="sticon"><span class="sttitle"><a href="/reading-list/?list=1">Done</a></span></div>"""
        val (api, _) = updatesApi(Session()) { request ->
            if (request.method == "GET") WebReply(200, listed) else WebReply(200, notesAnswer)
        }
        val entry = api.getEntry(5)!!
        entry.status shouldBe AnimeStatus.COMPLETED
        entry.progress shouldBe 3

        val (empty, _) = updatesApi(Session()) { WebReply(200, """<div class="sticon"><img src="addme.png"></div>""") }
        empty.getEntry(5) shouldBe null
    }

    @Test
    fun `a challenge or a logged out page asks for a new login`() = runTest {
        val (blocked, _) = updatesApi(Session()) { WebReply(403, "<title>Just a moment...</title>") }
        shouldThrow<AnimeTrackerAuthException> { blocked.getEntry(5) }
            .message shouldContain "Log in to Novel Updates again"
        val (out, _) = updatesApi(Session()) { WebReply(200, "<html>Log in</html>") }
        shouldThrow<AnimeTrackerAuthException> { out.getEntry(5) }
        val (none, _) = updatesApi(Session(null)) { WebReply(200, "") }
        shouldThrow<AnimeTrackerAuthException> { none.search("x") }
    }

    @Test
    fun `search sends the finder query and a changed page is a readable error`() = runTest {
        val (api, script) = updatesApi(Session()) { WebReply(200, searchHtml) }
        val results = api.search("Sample & more")
        results.map { it.remoteId } shouldBe listOf(1234L, 55L)
        script.sent[0].url.queryParameter("sh") shouldBe "Sample & more"
        script.sent[0].url.queryParameter("sf") shouldBe "1"

        val (odd, _) = updatesApi(Session()) { WebReply(200, "<html>totally different</html>") }
        shouldThrow<IOException> { odd.search("x") }.message shouldContain "can't read"
    }

    // NovelList

    private val jwt = "eyJhbGciOiJIUzI1NiJ9." +
        Base64.getUrlEncoder().withoutPadding().encodeToString("""{"exp":4102444800,"sub":"u"}""".toByteArray()) +
        ".sig"

    private val session = """{"access_token":"$jwt","token_type":"bearer","refresh_token":"r","user":{"id":"x"}}"""
    private val blob = "base64-" + Base64.getUrlEncoder().withoutPadding().encodeToString(session.toByteArray())

    @Test
    fun `token comes from a single cookie`() {
        NovelListAuth.tokenFromCookies("a=1; novellist=$blob; b=2") shouldBe jwt
        NovelListAuth.tokenFromCookies("a=1; other_novellist=$blob") shouldBe null
        NovelListAuth.tokenFromCookies("a=1") shouldBe null
        NovelListAuth.tokenFromCookies(null) shouldBe null
    }

    @Test
    fun `token comes from chunked cookies in order`() {
        val parts = blob.chunked(40)
        val header = parts.withIndex().reversed().joinToString("; ") { "novellist.${it.index}=${it.value}" }
        NovelListAuth.tokenFromCookies("x=1; $header") shouldBe jwt
    }

    @Test
    fun `token comes from a first chunk that is cut off`() {
        val first = blob.take(200)
        NovelListAuth.tokenFromCookies("novellist.0=$first") shouldBe jwt
    }

    @Test
    fun `token comes from a percent encoded value, plain JSON and a bare jwt`() {
        NovelListAuth.tokenFromSession(blob.replace("-", "%2D")) shouldBe jwt
        NovelListAuth.tokenFromSession(session) shouldBe jwt
        NovelListAuth.tokenFromSession("Bearer $jwt") shouldBe jwt
        NovelListAuth.tokenFromSession("hello") shouldBe null
    }

    @Test
    fun `token expiry is read from the payload`() {
        NovelListAuth.expiresAt(jwt) shouldBe 4102444800L
        NovelListAuth.isExpired(jwt, 1_000) shouldBe false
        NovelListAuth.isExpired(jwt, 4102444800L) shouldBe true
        NovelListAuth.isExpired("not-a-jwt") shouldBe false
    }

    private val filterAnswer = """
        [{"id":"0f3a9c1e-1111-4222-8333-444455556666","slug":"sample-novel","english_title":"Sample Novel",
          "raw_title":"Raw Sample","cover_image_link":"https://img.example/c.jpg"},
         {"slug":"no-id","english_title":"No Id"},
         {"id":"aaaaaaaa-0000-4000-8000-000000000001","title":"Other"}]
    """.trimIndent()

    @Test
    fun `search results carry the uuid in the url and a stable remote id`() {
        val hits = NovelListPages.parseSearch(filterAnswer)
        hits.map { it.title } shouldBe listOf("Sample Novel", "Other")
        hits[0].url shouldBe "https://www.novellist.co/novels/sample-novel#0f3a9c1e-1111-4222-8333-444455556666"
        hits[0].altTitles shouldBe listOf("Raw Sample")
        hits[0].remoteId shouldBe NovelListPages.remoteIdOf("0f3a9c1e-1111-4222-8333-444455556666")
        (hits[0].remoteId > 0) shouldBe true
        NovelListPages.uuidOfUrl(hits[0].url) shouldBe hits[0].uuid
        NovelListPages.parseSearch("""{"novels":[{"id":"u1","english_title":"W"}]}""").size shouldBe 1
        NovelListPages.parseSearch("<html>") shouldBe emptyList()
    }

    @Test
    fun `entry and update body follow the api`() {
        NovelListPages.parseEntry("""{"status":"COMPLETED","chapter_count":40,"rating":9}""") shouldBe
            NovelListPages.Entry(AnimeStatus.COMPLETED, 40, 9)
        NovelListPages.parseEntry("""{"status":"IN_PROGRESS","chapter_count":"7"}""")!!.chapters shouldBe 7
        NovelListPages.parseEntry("""{}""") shouldBe null
        NovelListPages.parseEntry("nope") shouldBe null

        val noRating = NovelListPages.updateBody(AnimeStatus.WATCHING, 5, 0)
        noRating["status"]!!.jsonPrimitive.content shouldBe "IN_PROGRESS"
        noRating["chapter_count"]!!.jsonPrimitive.int shouldBe 5
        noRating.containsKey("rating") shouldBe false
        NovelListPages.updateBody(AnimeStatus.PLAN_TO_WATCH, 0, 8)["rating"]!!.jsonPrimitive.int shouldBe 8
        val statuses = listOf(AnimeStatus.COMPLETED, AnimeStatus.DROPPED, AnimeStatus.ON_HOLD)
        statuses.map { NovelListPages.apiOfStatus(it) } shouldBe listOf("COMPLETED", "DROPPED", "PLANNED")
        NovelListPages.statusOfApi("PLANNED") shouldBe AnimeStatus.PLAN_TO_WATCH
    }

    private class Ids : NovelListIds {
        val map = mutableMapOf<Long, String>()
        override fun get(remoteId: Long) = map[remoteId]
        override fun put(remoteId: Long, uuid: String) {
            map[remoteId] = uuid
        }
    }

    @Test
    fun `save sends the bearer token and the body to the entry's path`() = runTest {
        val script = Script { WebReply(200, "{}") }
        val api = NovelListApi(Session(jwt), script, Ids(), gate = RequestGate(0))
        val url = "https://www.novellist.co/novels/s#0f3a9c1e-1111-4222-8333-444455556666"
        api.save(track(AnimeStatus.WATCHING, 4.0, remoteId = 9, url = url))
        val request = script.sent.single()
        request.method shouldBe "PUT"
        request.url.encodedPath shouldBe "/api/users/current/reading-list/0f3a9c1e-1111-4222-8333-444455556666"
        request.header("Authorization") shouldBe "Bearer $jwt"
        request.header("Origin") shouldBe "https://www.novellist.co"
        bodyText(request).let {
            it shouldContain "\"chapter_count\":4"
            it shouldNotContain "rating"
        }
    }

    @Test
    fun `save without a known uuid is a readable error`() = runTest {
        val api = NovelListApi(Session(jwt), Script { WebReply(200, "{}") }, Ids(), gate = RequestGate(0))
        shouldThrow<IOException> { api.save(track(AnimeStatus.WATCHING, 4.0)) }.message shouldContain "pick this novel"
    }

    @Test
    fun `a refused token is renewed from the cookies once, else the user logs in again`() = runTest {
        val fresh = "base64-" + Base64.getUrlEncoder().withoutPadding().encodeToString(
            """{"access_token":"${jwt.replace("sig", "sig2")}"}""".toByteArray(),
        )
        val script = Script { request ->
            if (request.header("Authorization")!!.endsWith("sig2")) WebReply(200, "{}") else WebReply(401, "")
        }
        val session = Session(jwt)
        val api = NovelListApi(session, script, Ids(), cookies = { "novellist=$fresh" }, gate = RequestGate(0))
        val url = "https://www.novellist.co/novels/s#u-1"
        api.save(track(AnimeStatus.WATCHING, 1.0, url = url))
        session.value shouldBe jwt.replace("sig", "sig2")
        script.sent.size shouldBe 2

        val stuck = NovelListApi(Session(jwt), Script { WebReply(401, "") }, Ids(), gate = RequestGate(0))
        shouldThrow<AnimeTrackerAuthException> { stuck.save(track(AnimeStatus.WATCHING, 1.0, url = url)) }
            .message shouldContain "Log in to NovelList again"
    }

    @Test
    fun `entry is null when the novel is not on the list`() = runTest {
        val ids = Ids().apply { put(5, "u-5") }
        val api = NovelListApi(Session(jwt), Script { WebReply(404, "") }, ids, gate = RequestGate(0))
        api.getEntry(5) shouldBe null
        api.getEntry(6) shouldBe null
        val listed = NovelListApi(
            Session(jwt),
            Script { WebReply(200, """{"status":"IN_PROGRESS","chapter_count":12,"rating":7}""") },
            ids,
            gate = RequestGate(0),
        )
        val entry = listed.getEntry(5)!!
        entry.progress shouldBe 12
        entry.score shouldBe 7.0
        entry.status shouldBe AnimeStatus.WATCHING
    }

    @Test
    fun `filter request is the documented body`() = runTest {
        val script = Script { WebReply(200, filterAnswer) }
        val ids = Ids()
        val api = NovelListApi(Session(jwt), script, ids, gate = RequestGate(0))
        val results = api.search("sample")
        results.size shouldBe 2
        ids.map.size shouldBe 2
        val sent = kotlinx.serialization.json.Json.parseToJsonElement(bodyText(script.sent.single())).jsonObject
        sent["title_search_query"]!!.jsonPrimitive.content shouldBe "sample"
        sent["sort_order"]!!.jsonPrimitive.content shouldBe "MOST_TRENDING"
        script.sent.single().url.encodedPath shouldBe "/api/novels/filter"
    }
}
