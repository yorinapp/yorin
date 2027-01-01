package mihon.feature.media.hayase

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import mihon.feature.media.core.StreamContainer
import org.junit.jupiter.api.Test

class HayaseResultsTest {

    private val hash = "0123456789abcdef0123456789abcdef01234567"

    @Test
    fun `an offer with a hash is a torrent stream and one without is a web stream`() {
        val result = Json.parseToJsonElement(
            """
            {"offers":[
              {"title":"[Group] Example Show - 03 [1080p]","url":"magnet:?xt=urn:btih:$hash","infoHash":"$hash",
               "fileIdx":null,"sources":["tracker:udp://tracker.example.test:1337"],"seeders":12,"size":734003200},
              {"title":"[Group] Example Show - 03 [720p] best","infoHash":"${hash.reversed()}","seeders":90,"best":true},
              {"title":"Direct 480p","url":"https://seed.example.test/ep3.mkv","infoHash":null,"direct":true}
            ],"skipped":[{"title":"No hash","reason":"no info hash"}]}
            """.trimIndent(),
        )
        val streams = HayaseResults.streams("Example Torrents", result)
        streams.size shouldBe 3
        // The source's own best pick first, then by seeders
        streams[0].torrent!!.infoHash shouldBe hash.reversed()
        streams[0].quality shouldBe "720p"
        streams[1].torrent!!.infoHash shouldBe hash
        streams[1].torrent!!.seeders shouldBe 12
        streams[1].torrent!!.sources shouldBe listOf("tracker:udp://tracker.example.test:1337")
        streams[1].url shouldBe "magnet:?xt=urn:btih:$hash"
        streams[1].sizeBytes shouldBe 734003200
        streams[1].label shouldBe "Example Torrents"
        streams[2].url shouldBe "https://seed.example.test/ep3.mkv"
        streams[2].torrent shouldBe null
        streams[2].container shouldBe StreamContainer.sniff("https://seed.example.test/ep3.mkv")
    }

    @Test
    fun `subtitle tracks become subtitle refs without repeats`() {
        val tracks = HayaseResults.subtitles(
            Json.parseToJsonElement(
                """[{"url":"https://subs.example.test/3.vtt","lang":"en","label":"English","format":"vtt"},
                   {"url":"https://subs.example.test/3.vtt","lang":"en","label":"Again"},
                   {"url":"https://subs.example.test/3.srt","lang":"und","label":"Other"}]""",
            ),
        )
        tracks.map { it.url } shouldBe listOf("https://subs.example.test/3.vtt", "https://subs.example.test/3.srt")
        tracks[0].lang shouldBe "en"
        tracks[1].lang shouldBe null
    }

    @Test
    fun `the query is what the shim documents`() {
        val json = HayaseQuery(anilistId = 1001, titles = listOf("Example Show"), episode = 3).toJson().toString()
        json shouldBe
            """{"anilistId":1001,"titles":["Example Show"],"episode":3,"resolution":"1080","exclusions":[]}"""
    }
}

class HayaseSettingsTest {
    @Test
    fun `option rows map to the shared setting rows and unknown types are not supported`() {
        val rows = mihon.feature.media.runtime.MediaSettingDef.list(
            Json.parseToJsonElement(
                """[{"key":"a","label":"A","type":"text","default":""},
                    {"key":"b","label":"B","type":"bool","default":false},
                    {"key":"c","label":"C","type":"enum","default":"x","options":[{"value":"x","label":"X"}]},
                    {"key":"d","label":"D","type":"color","default":null}]""",
            ),
        )
        rows.map { HayaseSettings.isSupported(it) } shouldBe listOf(true, true, true, false)
        rows[2].options shouldBe listOf("x" to "X")
    }
}
