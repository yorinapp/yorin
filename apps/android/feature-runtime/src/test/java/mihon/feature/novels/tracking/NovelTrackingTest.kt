package mihon.feature.novels.tracking

import eu.kanade.tachiyomi.data.track.anilist.AnilistNovelRequests
import eu.kanade.tachiyomi.data.track.anime.AnimeStatus
import eu.kanade.tachiyomi.data.track.myanimelist.MyAnimeListNovelRequests
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.jsonObject
import okio.Buffer
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelTrack
import java.time.ZoneOffset

class NovelTrackingTest {

    private fun track(
        status: AnimeStatus = AnimeStatus.PLAN_TO_WATCH,
        last: Double = 0.0,
        total: Long = 0,
        start: Long = 0,
        finish: Long = 0,
    ) = NovelTrack(1, 5, 2, 100, null, "T", last, total, status.value, 0.0, "u", start, finish, false)

    @Test
    fun `reading moves a tracker forward only`() {
        val first = NovelTrackingRules.onChapterRead(track(), 3, now = 1000)!!
        first.lastChapterRead shouldBe 3.0
        first.status shouldBe AnimeStatus.WATCHING.value
        first.startDate shouldBe 1000

        NovelTrackingRules.onChapterRead(first, 3, 2000) shouldBe null
        NovelTrackingRules.onChapterRead(first, 2, 2000) shouldBe null
        NovelTrackingRules.onChapterRead(first, 0, 2000) shouldBe null
        NovelTrackingRules.onChapterRead(first, 4, 2000)!!.startDate shouldBe 1000
    }

    @Test
    fun `the last chapter completes and a completed entry stays`() {
        val done = NovelTrackingRules.onChapterRead(track(total = 5, last = 4.0), 5, 3000)!!
        done.status shouldBe AnimeStatus.COMPLETED.value
        done.finishDate shouldBe 3000
        NovelTrackingRules.onChapterRead(done, 6, 4000) shouldBe null
    }

    @Test
    fun `rereading keeps its status`() {
        val again = track(status = AnimeStatus.REWATCHING, last = 2.0, total = 10, start = 5)
        NovelTrackingRules.onChapterRead(again, 3, 9)!!.status shouldBe AnimeStatus.REWATCHING.value
    }

    @Test
    fun `a status picked in the sheet fills what it implies`() {
        val completed = NovelTrackingRules.withStatus(track(total = 12), AnimeStatus.COMPLETED, 7)
        completed.lastChapterRead shouldBe 12.0
        completed.finishDate shouldBe 7
        NovelTrackingRules.withStatus(track(last = 4.0), AnimeStatus.REWATCHING, 7).lastChapterRead shouldBe 0.0
        NovelTrackingRules.withProgress(track(), 6, 8).status shouldBe AnimeStatus.WATCHING.value
        NovelTrackingRules.withProgress(track(last = 6.0), 2, 8).lastChapterRead shouldBe 2.0
    }

    @Test
    fun `chapter numbers are whole and at least one`() {
        NovelTrackingRules.trackerChapter(3.0) shouldBe 3
        NovelTrackingRules.trackerChapter(12.5) shouldBe 12
        NovelTrackingRules.trackerChapter(0.5) shouldBe null
        NovelTrackingRules.trackerChapter(-1.0) shouldBe null
        val chapters = listOf(
            NovelChapter.create("/a", "A", number = 2.0).copy(read = true),
            NovelChapter.create("/b", "B", number = 9.0),
            NovelChapter.create("/c", "C", number = 4.0).copy(read = true),
        )
        NovelTrackingRules.localProgress(chapters) shouldBe 4
    }

    @Test
    fun `a new entry is Reading when chapters are read, else Plan to read`() {
        val read = NovelTrackingRules.fresh(5, 2, 100, "T", 20, "u", localProgress = 3, now = 50)
        read.status shouldBe AnimeStatus.WATCHING.value
        read.lastChapterRead shouldBe 3.0
        NovelTrackingRules.fresh(5, 2, 100, "T", 20, "u", 0, 50).status shouldBe AnimeStatus.PLAN_TO_WATCH.value
    }

    @Test
    fun `AniList asks for novels and keeps only novels`() {
        val body = Buffer().also { AnilistNovelRequests.search("tower").body!!.writeTo(it) }.readUtf8()
        body shouldContain "type: MANGA, format: NOVEL"
        val entry = Buffer().also { AnilistNovelRequests.entry(1, 5).body!!.writeTo(it) }.readUtf8()
        entry shouldContain "type: MANGA"

        val list = Json.parseToJsonElement(
            """{"MediaListCollection":{"lists":[{"entries":[
              {"id":1,"status":"CURRENT","progress":4,"score":80,"private":false,"updatedAt":10,
               "media":{"id":5,"idMal":55,"title":{"userPreferred":"A Novel"},"chapters":40,"format":"NOVEL","siteUrl":"https://anilist.co/manga/5"}},
              {"id":2,"status":"PLANNING","progress":0,"score":0,"media":{"id":6,"title":{"userPreferred":"A Manga"},"format":"MANGA"}}
            ]}]}}""",
        ).jsonObject
        val novels = AnilistNovelRequests.parseList(list)
        novels.map { it.remoteId } shouldContainExactly listOf(5L)
        novels.single().progress shouldBe 4
        novels.single().totalEpisodes shouldBe 40
        novels.single().score shouldBe 8.0
        novels.single().malId shouldBe 55
    }

    @Test
    fun `AniList saves chapters read as progress`() {
        val request = AnilistNovelRequests.save(track(status = AnimeStatus.WATCHING, last = 7.0))
        val sent = Json.parseToJsonElement(Buffer().also { request.body!!.writeTo(it) }.readUtf8()).jsonObject
        sent["variables"]!!.jsonObject["progress"].toString() shouldBe "7"
        sent["variables"]!!.jsonObject["status"].toString() shouldBe "\"CURRENT\""
    }

    @Test
    fun `MyAnimeList files novels under manga and leaves other manga out`() {
        val root = Json.parseToJsonElement(
            """{"data":[
              {"node":{"id":3,"title":"Some Novel","media_type":"light_novel","num_chapters":0,"start_date":"2019-04-01"},
               "list_status":{"status":"plan_to_read","num_chapters_read":0,"score":0,"is_rereading":false}},
              {"node":{"id":4,"title":"Some Manga","media_type":"manga"},"list_status":{"status":"reading","num_chapters_read":9}},
              {"node":{"id":7,"title":"Web Thing","media_type":"novel","num_chapters":12},
               "list_status":{"status":"reading","num_chapters_read":5,"score":9,"is_rereading":true,"start_date":"2020-02"}}
            ],"paging":{}}""",
        ).jsonObject
        val entries = MyAnimeListNovelRequests.parseList(root, ZoneOffset.UTC)
        entries.map { it.remoteId } shouldContainExactly listOf(3L, 7L)
        entries[0].status shouldBe AnimeStatus.PLAN_TO_WATCH
        entries[0].year shouldBe 2019
        entries[1].status shouldBe AnimeStatus.REWATCHING
        entries[1].progress shouldBe 5
        entries[1].totalEpisodes shouldBe 12
        MyAnimeListNovelRequests.parseSearch(root).map { it.remoteId } shouldContainExactly listOf(3L, 7L)
        MyAnimeListNovelRequests.search("x").url.encodedPath shouldBe "/v2/manga"
    }

    @Test
    fun `MyAnimeList sends chapters and the reading status names`() {
        val request = MyAnimeListNovelRequests.save(
            track(status = AnimeStatus.REWATCHING, last = 5.0).copy(score = 7.0),
            ZoneOffset.UTC,
        )
        request.url.encodedPath shouldBe "/v2/manga/100/my_list_status"
        val form = Buffer().also { request.body!!.writeTo(it) }.readUtf8()
        form shouldContain "status=reading"
        form shouldContain "is_rereading=true"
        form shouldContain "num_chapters_read=5"
        form shouldContain "score=7"
        MyAnimeListNovelRequests.statusName(AnimeStatus.PLAN_TO_WATCH) shouldBe "plan_to_read"
    }
}
