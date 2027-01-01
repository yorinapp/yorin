package mihon.feature.media.core

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonObject
import mihon.feature.media.stremio.StremioManifest
import mihon.feature.media.stremio.StremioParser
import mihon.feature.media.stremio.StremioRoutes
import mihon.feature.media.torbox.TorBoxApi
import mihon.feature.media.torbox.TorBoxFile
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test

/**
 * `docs/streaming-reliability.md`: routes, manifest answers, stream facts and fields, the TorBox file pick, the
 * playback error policy and failover candidates (copies of `contracts/fixtures` in the test resources).
 */
class StreamingReliabilityTest {
    private fun text(path: String): String =
        requireNotNull(javaClass.getResource("/$path")) { "missing fixture $path" }.readText()

    private fun json(path: String): JsonObject = Json.parseToJsonElement(text(path)).jsonObject

    @Test
    fun `routes keep the manifest query`() {
        for (case in json("stremio/routes.json")["cases"].objects()) {
            val manifest = case["manifestUrl"].string()!!
            val name = case["_case"].string()
            assertEquals(case["base"].string(), StremioRoutes.baseUrl(manifest), name)
            val extras = case["extras"].list().map { it.list()[0].string()!! to it.list()[1].string()!! }
            assertEquals(
                case["url"].string(),
                StremioRoutes.resource(
                    manifest,
                    case["resource"].string()!!,
                    case["type"].string()!!,
                    case["id"].string()!!,
                    extras,
                ),
                name,
            )
        }
    }

    @Test
    fun `manifest answers over every entry`() {
        for (case in json("stremio/manifest-answers.json")["cases"].objects()) {
            val manifest = StremioManifest.parse(case["manifest"].toString())
            for (q in case["queries"].objects()) {
                assertEquals(
                    q["answers"].bool(),
                    manifest.answers(q["resource"].string()!!, q["type"].string()!!, q["id"].string()),
                    "${case["_case"].string()} $q",
                )
            }
        }
    }

    @Test
    fun `stream facts`() {
        for (row in json("stremio/stream-facts.json")["rows"].objects()) {
            val stream = row["stream"].obj()!!
            val hints = stream["behaviorHints"].obj()
            val facts = StreamFacts.parse(
                stream["name"].string(),
                stream["title"].string(),
                stream["description"].string(),
                hints?.get("filename").string(),
                hints?.get("videoSize").long(),
            )
            val want = row["facts"].obj()!!
            val name = row["_case"].string()
            assertEquals(want["debrid"].string(), facts.debrid, name)
            assertEquals(want["cached"].primitive()?.booleanOrNull, facts.cached, name)
            assertEquals(want["sizeBytes"].long(), facts.sizeBytes, name)
            assertEquals(want["resolution"].string(), facts.resolution, name)
            assertEquals(want["hdr"].string(), facts.hdr, name)
            assertEquals(want["codec"].string(), facts.codec, name)
            assertEquals(want["tenBit"].bool(), facts.tenBit, name)
            assertEquals(want["audio"].list().map { it.string() }, facts.audio, name)
            assertEquals(want["languages"].list().map { it.string() }, facts.languages, name)
        }
    }

    @Test
    fun `stream fields`() {
        val fixture = json("stremio/stream-fields.json")
        val streams = StremioParser.streams(fixture["response"].toString())
        val expected = fixture["expected"].objects()
        assertEquals(expected.size, streams.size)
        fun map(o: JsonObject?) = o.orEmpty().mapValues { it.value.string() }
        streams.zip(expected).forEach { (stream, want) ->
            assertEquals(map(want["requestHeaders"].obj()), stream.headers)
            assertEquals(map(want["responseHeaders"].obj()), stream.responseHeaders)
            val subs = want["subtitles"].objects()
            assertEquals(subs.map { it["url"].string() }, stream.subtitles.map { it.url })
            assertEquals(subs.map { it["lang"].string() }, stream.subtitles.map { it.lang })
            assertEquals(subs.map { it["label"].string() }, stream.subtitles.map { it.label })
        }
    }

    @Test
    fun `torbox file pick`() {
        val fixture = json("torbox/pick.json")
        val torrents = fixture["torrents"].obj()!!
        for (case in fixture["cases"].objects()) {
            val files = torrents[case["torrent"].string()!!].objects().map {
                TorBoxFile(it["id"].long()!!, it["name"].string()!!, it["size"].long()!!)
            }
            val episode = case["episode"].list().takeIf { it.size == 2 }?.let { it[0].int()!! to it[1].int()!! }
            assertEquals(
                case["fileId"].long(),
                TorBoxApi.pickFile(files, case["fileIdx"].int(), case["filename"].string(), episode),
                case["_case"].string(),
            )
        }
    }

    @Test
    fun `playback error policy`() {
        val fixture = json("playback/error-policy.json")
        fun kind(raw: String?) = PlaybackPolicy.FailureKind.valueOf(raw!!.uppercase())
        for (c in fixture["classify"].objects()) {
            assertEquals(
                c["permanent"].bool(),
                PlaybackPolicy.isPermanent(kind(c["kind"].string()), c["status"].int()),
                c.toString(),
            )
        }
        for (c in fixture["expiringCredentials"].objects()) {
            val url = c["url"].string()!!
            assertEquals(c["expiring"].bool(), PlaybackPolicy.hasExpiringCredentials(url), url)
        }
        for (c in fixture["decide"].objects()) {
            val input = c["input"].obj()!!
            val decision = PlaybackPolicy.decide(
                PlaybackPolicy.Failure(
                    kind = kind(input["kind"].string()),
                    status = input["status"].int(),
                    phase = PlaybackPolicy.Phase.valueOf(input["phase"].string()!!.uppercase()),
                    retriesUsed = input["retriesUsed"].int() ?: 0,
                    engineSwitchAvailable = input["engineSwitchAvailable"].bool(),
                    urlHasExpiringCredentials = input["urlHasExpiringCredentials"].bool(),
                    linkRefreshed = input["linkRefreshed"].bool(),
                ),
            )
            val want = c["expect"].obj()!!
            val name = c["_case"].string()
            assertEquals(want["action"].string(), decision.action.wire, name)
            assertEquals(want["delayMs"].int(), decision.delayMs, name)
            assertEquals(want["recordMirrorFailure"].bool(), decision.recordMirrorFailure, name)
        }
        for (c in fixture["watchdog"].objects()) {
            val name = c["_case"].string()
            val cap = PlaybackPolicy.startCapMs(
                c["url"].string()!!,
                c["container"].string(),
                c["sizeBytes"].long(),
                c["height"].int(),
                c["remux"].bool(),
            )
            assertEquals(c["capMs"].long(), cap, name)
            val failed = PlaybackPolicy.startTimedOut(c["elapsedMs"].long()!!, c["sinceBufferGrowthMs"].long()!!, cap)
            assertEquals(c["result"].string(), if (failed) "fail" else "wait", name)
        }
        for (c in fixture["stall"].objects()) {
            val input = c["input"].obj()!!
            val (action, seek) = PlaybackPolicy.stall(
                input["stallsHandled"].int()!!,
                input["positionMs"].long()!!,
                input["bufferedEndMs"].long()!!,
            )
            val want = c["expect"].obj()!!
            assertEquals(want["action"].string(), action.wire, c["_case"].string())
            assertEquals(want["seekToMs"].long(), seek, c["_case"].string())
        }
    }

    @Test
    fun `failover candidates`() {
        val fixture = json("playback/failover.json")
        fun candidate(o: JsonObject) = FailoverCandidates.Candidate(
            id = o["id"].string()!!,
            provider = o["provider"].string()!!,
            infoHash = o["infoHash"].string(),
            fileIdx = o["fileIdx"].int(),
            uncachedDebrid = o["uncachedDebrid"].bool(),
        )
        val candidates = fixture["candidates"].objects().map(::candidate)
        for (c in fixture["cases"].objects()) {
            val next = FailoverCandidates.next(
                candidate(c["failed"].obj()!!),
                candidates,
                c["tried"].objects().map(::candidate),
            )
            assertEquals(c["order"].list().map { it.string() }, next.map { it.id }, c["_case"].string())
        }
    }

    @Test
    fun `failover goes by kind`() {
        val section = json("playback/failover.json")["byKind"].obj()!!
        fun candidate(o: JsonObject) = FailoverCandidates.Candidate(
            id = o["id"].string()!!,
            provider = o["provider"].string()!!,
            kind = when (o["kind"].string()) {
                "extension" -> FailoverCandidates.Kind.EXTENSION
                "torrent" -> FailoverCandidates.Kind.TORRENT
                else -> FailoverCandidates.Kind.ADDON
            },
        )
        val candidates = section["candidates"].objects().map(::candidate)
        for (c in section["cases"].objects()) {
            val tried = c["tried"].list().map { id -> candidates.first { it.id == id.string() } }
            val next = FailoverCandidates.next(candidate(c["failed"].obj()!!), candidates, tried)
            assertEquals(c["order"].list().map { it.string() }, next.map { it.id }, c["_case"].string())
        }
    }
}
