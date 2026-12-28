package mihon.feature.media.ui.detail

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import kotlinx.serialization.json.longOrNull
import mihon.feature.media.core.MediaStream
import mihon.feature.media.runtime.MediaSourceInfo
import org.junit.jupiter.api.Test
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaEpisode
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import java.io.File
import mihon.feature.media.runtime.MediaEpisode as RemoteEpisode

class MediaSyncTest {

    private fun remote(number: Int, raw: Map<String, Any> = emptyMap()) = RemoteEpisode(
        id = "$number",
        number = number.toDouble(),
        title = "Episode $number",
        url = "/ep/$number",
        thumbnail = "thumb$number",
        raw = JsonObject(
            raw.mapValues { (_, v) ->
                when (v) {
                    is Boolean -> JsonPrimitive(v)
                    is Number -> JsonPrimitive(v)
                    else -> JsonPrimitive(v.toString())
                }
            },
        ),
    )

    @Test
    fun `new episodes are inserted and known ones keep their progress`() {
        val stored = listOf(
            MediaEpisode.create(
                "/ep/1",
                "Old title",
            ).copy(id = 5, mediaId = 9, episodeNumber = 1.0, seen = true, positionMs = 100),
        )
        val diff = MediaSync.diff(
            9,
            stored,
            listOf(
                remote(1),
                remote(
                    2,
                    mapOf(
                        "filler" to true,
                        "season" to 2,
                        "duration" to 1440,
                    ),
                ),
            ),
            77,
        )

        diff.inserts.single().let {
            it.url shouldBe "/ep/2"
            it.mediaId shouldBe 9
            it.filler shouldBe true
            it.seasonNumber shouldBe 2.0
            it.durationMs shouldBe 1_440_000
            it.sourceOrder shouldBe 1
            it.dateFetch shouldBe 77
        }
        diff.updates.single().let {
            it.id shouldBe 5
            it.name shouldBe "Episode 1"
            it.seen shouldBe true
            it.positionMs shouldBe 100
            it.previewUrl shouldBe "thumb1"
        }
    }

    @Test
    fun `an unchanged episode is not rewritten`() {
        val fresh = MediaSync.fromRemote(9, remote(1), 0, 1).copy(id = 3)
        MediaSync.diff(9, listOf(fresh), listOf(remote(1)), 1).updates shouldBe emptyList()
    }

    @Test
    fun `anime sources make anime, others shows or movies`() {
        fun info(
            vararg type: String,
        ) = MediaSourceInfo("S", "en", null, null, type.toList(), null, JsonObject(emptyMap()))
        MediaSync.kindOf(info("anime"), "TV") shouldBe MediaKind.ANIME
        MediaSync.kindOf(null, null) shouldBe MediaKind.ANIME
        MediaSync.kindOf(info("movie", "tv"), "Movie") shouldBe MediaKind.MOVIE
        MediaSync.kindOf(info("tv"), "series") shouldBe MediaKind.TV
    }

    @Test
    fun `streams group by server label`() {
        val streams = listOf(
            MediaStream("u1", quality = "1080p", label = "HD-1"),
            MediaStream("u2", quality = "720p", label = "HD-1"),
            MediaStream("u3", label = null),
            MediaStream("u4", label = "Vidstream"),
        )
        val groups = StreamGroups.group(streams) { "Server $it" }
        groups.map { it.name to it.streams.size } shouldBe listOf("HD-1" to 2, "Server 1" to 1, "Vidstream" to 1)
    }

    @Test
    fun `a dub address of a stored sub episode is the same episode, and stored duplicates are merged`() {
        val sub = MediaEpisode.create(
            "othermedia://sub/874/1",
            "E1",
        ).copy(id = 1, mediaId = 9, episodeNumber = 1.0, seen = true)
        val dupe = MediaEpisode.create("othermedia://dub/874/1", "E1").copy(id = 2, mediaId = 9, episodeNumber = 1.0)
        val dubRemote = remote(1).copy(url = "othermedia://dub/874/1")
        val diff = MediaSync.diff(9, listOf(sub, dupe), listOf(dubRemote), 77)
        diff.inserts shouldBe emptyList()
        diff.deletes shouldBe listOf(2L)
        val fresh = MediaSync.diff(9, listOf(sub), listOf(dubRemote), 77)
        fresh.inserts shouldBe emptyList()
        fresh.deletes shouldBe emptyList()
    }

    private fun stored(id: Long, number: Double, seen: Boolean = false, positionMs: Long = 0) =
        MediaEpisode.create("old/$number", "Old $number")
            .copy(id = id, mediaId = 9, episodeNumber = number, seen = seen, positionMs = positionMs)

    @Test
    fun `switching source keeps progress per episode number`() {
        val old = listOf(stored(1, 1.0, seen = true), stored(2, 2.0, positionMs = 500), stored(3, 3.0))
        val remap = MediaSync.remap(9, old, listOf(remote(1), remote(2), remote(4)), 7)
        remap.updates.map { it.id to it.url } shouldBe listOf(1L to "/ep/1", 2L to "/ep/2")
        remap.updates[0].seen shouldBe true
        remap.updates[1].positionMs shouldBe 500L
        remap.inserts.map { it.url } shouldBe listOf("/ep/4")
        remap.deletes shouldBe listOf(3L)
    }

    /** `contracts/fixtures/cloudstream-anime` "moves" (iOS `MediaMoveTests` and desktop `every_fixture_move`). */
    @Test
    fun `every fixture move`() {
        val fixture = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "contracts/fixtures/cloudstream-anime/cases.json") }
            .first { it.isFile }
            .let { Json.parseToJsonElement(it.readText()).jsonObject }
        val moves = fixture["moves"]!!.jsonArray
        moves.size shouldBe 4
        moves.forEach { element ->
            val case = element.jsonObject
            val name = case["name"]!!.jsonPrimitive.content
            val stored = case["stored"]!!.jsonArray.mapIndexed { i, url ->
                MediaEpisode.create(url.jsonPrimitive.content, "Old")
                    .copy(id = i + 1L, mediaId = 9, episodeNumber = i + 1.0)
            }
            val incoming = case["incoming"]!!.jsonArray.map {
                val episode = it.jsonObject
                remote(episode["number"]!!.jsonPrimitive.int).copy(url = episode["url"]!!.jsonPrimitive.content)
            }
            val remap = MediaSync.remap(9, stored, incoming, 7)
            val after = (remap.updates + remap.inserts).sortedBy { it.sourceOrder }
            val expect = case["expect"]!!.jsonArray.map { it.jsonPrimitive.content }
            (name to after.map { it.url }) shouldBe (name to expect)
            val kept = case["kept"]!!.jsonObject.mapValues { it.value.jsonPrimitive.content }
            val byOldUrl = remap.updates.associate { row -> stored.first { it.id == row.id }.url to row.url }
            (name to byOldUrl) shouldBe (name to kept)
        }
    }

    /** `contracts/fixtures/episode-remap` (iOS `MediaMoveTests` and desktop `tests/episode_remap.rs`). */
    @Test
    fun `every episode remap fixture case`() {
        val fixture = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
            .map { File(it, "contracts/fixtures/episode-remap/cases.json") }
            .first { it.isFile }
            .let { Json.parseToJsonElement(it.readText()).jsonObject }
        val cases = fixture["cases"]!!.jsonArray
        (cases.size >= 10) shouldBe true
        cases.forEach { element ->
            val case = element.jsonObject
            val name = case["name"]!!.jsonPrimitive.content
            val stored = case["stored"]!!.jsonArray.map {
                val row = it.jsonObject
                val id = row["id"]!!.jsonPrimitive.long
                MediaEpisode.create("/a/$id", "Old").copy(
                    id = id,
                    mediaId = 9,
                    episodeNumber = row["number"]!!.jsonPrimitive.double,
                    seasonNumber = row["season"]!!.jsonPrimitive.double,
                    seen = row["seen"]!!.jsonPrimitive.boolean,
                    positionMs = row["positionMs"]!!.jsonPrimitive.long,
                )
            }
            val incoming = case["incoming"]!!.jsonArray.map {
                val episode = it.jsonObject
                RemoteEpisode(
                    id = episode["url"]!!.jsonPrimitive.content,
                    number = episode["number"]!!.jsonPrimitive.double,
                    title = "New",
                    url = episode["url"]!!.jsonPrimitive.content,
                    thumbnail = null,
                    raw = JsonObject(mapOf("season" to JsonPrimitive(episode["season"]!!.jsonPrimitive.double))),
                )
            }
            val remap = MediaSync.remap(9, stored, incoming, 7)
            val pairs = incoming.map { episode -> remap.updates.firstOrNull { it.url == episode.url }?.id }
            val expect = case["pairs"]!!.jsonArray.map { it.jsonPrimitive.longOrNull }
            (name to pairs) shouldBe (name to expect)
            val deletes = case["deletes"]!!.jsonArray.map { it.jsonPrimitive.long }
            (name to remap.deletes) shouldBe (name to deletes)
        }
    }

    @Test
    fun `duplicate incoming urls keep the first`() {
        val incoming = listOf(remote(1).copy(url = "x"), remote(2).copy(url = "x"), remote(3).copy(url = "y"))
        val remap = MediaSync.remap(9, listOf(stored(1, 1.0)), incoming, 7)
        remap.updates.map { it.url } shouldBe listOf("x")
        remap.inserts.map { it.url } shouldBe listOf("y")
    }

    @Test
    fun `a row left on the target gives its progress when it is further`() {
        val mine = listOf(stored(1, 1.0), stored(2, 2.0, positionMs = 900))
        val theirs = listOf(stored(7, 1.0, seen = true), stored(8, 2.0, positionMs = 100))
        val merged = MediaSync.takeProgress(mine, theirs)
        merged[0].seen shouldBe true
        merged[1].positionMs shouldBe 900L
    }

    @Test
    fun `a source that counts on from the previous season pairs up in order`() {
        val old = listOf(stored(1, 13.0, seen = true), stored(2, 14.0))
        val remap = MediaSync.remap(9, old, listOf(remote(1), remote(2)), 7)
        remap.updates.map { it.id to it.episodeNumber } shouldBe listOf(1L to 1.0, 2L to 2.0)
        remap.updates[0].seen shouldBe true
        remap.deletes shouldBe emptyList()
    }

    @Test
    fun `an anime source's flat list is stored in seasons, other titles keep the source's`() {
        val list = (1..3).map { remote(it) } + (1..3).map { remote(it).copy(url = "/s2/$it") }
        MediaSync.diff(9, emptyList(), list, 7, anime = true).inserts.map { it.seasonNumber } shouldBe
            listOf(1.0, 1.0, 1.0, 2.0, 2.0, 2.0)
        MediaSync.diff(9, emptyList(), list, 7).inserts.map { it.seasonNumber } shouldBe List(6) { -1.0 }
        val stremio = Media.create(MediaSources.STREMIO_ID, "u", "T").copy(kind = MediaKind.ANIME)
        MediaSync.splitsSeasons(stremio) shouldBe false
        MediaSync.splitsSeasons(stremio.copy(sourceId = 42)) shouldBe true
        MediaSync.splitsSeasons(stremio.copy(sourceId = 42, kind = MediaKind.TV)) shouldBe false
    }
}
