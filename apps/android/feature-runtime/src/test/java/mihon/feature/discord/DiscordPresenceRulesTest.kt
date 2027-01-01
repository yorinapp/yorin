package mihon.feature.discord

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import org.junit.jupiter.api.Test
import java.io.File

class DiscordPresenceRulesTest {

    private fun JsonObject.string(key: String) = this[key]?.takeIf { it !is JsonNull }?.jsonPrimitive?.contentOrNull
    private fun JsonObject.long(key: String) = this[key]?.jsonPrimitive?.longOrNull
    private fun JsonObject.double(key: String) = this[key]?.jsonPrimitive?.doubleOrNull
    private fun JsonObject.bool(key: String, default: Boolean) = this[key]?.jsonPrimitive?.booleanOrNull ?: default

    private fun event(o: JsonObject) = PresenceEvent(
        kind = when (o.string("kind")) {
            "episode" -> PresenceEvent.Kind.EPISODE
            "movie" -> PresenceEvent.Kind.MOVIE
            "manga" -> PresenceEvent.Kind.MANGA
            else -> PresenceEvent.Kind.NOVEL
        },
        title = o.string("title").orEmpty(),
        playing = o.string("playback") != "paused",
        season = o.double("season"),
        episode = o.double("episode"),
        unitTitle = o.string("unitTitle"),
        year = o.long("year")?.toInt(),
        positionMs = o.long("positionMs") ?: 0,
        durationMs = o.long("durationMs") ?: 0,
        page = o.long("page")?.toInt(),
        pageCount = o.long("pageCount")?.toInt(),
        percent = o.long("percent")?.toInt(),
        openedAtMs = o.long("openedAtMs"),
        cover = o.string("cover"),
        resolvedCover = o.string("resolvedCover"),
        anilistId = o.long("anilistId"),
        adult = o.bool("adult", false),
        incognito = o.bool("incognito", false),
        friends = o.bool("friends", false),
    )

    private fun settings(o: JsonObject) = PresenceSettings(
        enabled = o.bool("enabled", false),
        showTitles = o.bool("showTitles", true),
        showCovers = o.bool("showCovers", true),
        anilistButton = o.bool("anilistButton", true),
        hideAdult = o.bool("hideAdult", true),
        shareVideo = o.bool("shareVideo", true),
        shareManga = o.bool("shareManga", true),
        shareBooks = o.bool("shareBooks", true),
    )

    @Test
    fun `every discordPresence fixture case`() {
        val file = File(System.getProperty("yorin.contributors.json")).parentFile
            .resolve("fixtures/logic-cases.json")
        val cases = Json.parseToJsonElement(file.readText()).jsonObject
            .getValue("discordPresence").jsonObject.getValue("activity").jsonArray
        (cases.size > 20) shouldBe true
        cases.forEach { case ->
            val c = case.jsonObject
            val name = c.getValue("name").jsonPrimitive.content
            val got = DiscordPresenceRules.discordActivity(
                event(c.getValue("event").jsonObject),
                settings(c.getValue("settings").jsonObject),
                c.getValue("now").jsonPrimitive.content.toLong(),
            )
            val expect = c.getValue("expect")
            withClue(name) {
                if (expect is JsonNull) {
                    got shouldBe null
                    return@withClue
                }
                val e = expect.jsonObject
                got!!
                got.watching shouldBe (e.string("type") == "watching")
                got.details shouldBe e.string("details")
                got.state shouldBe e.string("state")
                got.startMs shouldBe e.long("startMs")
                got.endMs shouldBe e.long("endMs")
                got.largeImage shouldBe e.string("largeImage")
                got.largeText shouldBe e.string("largeText")
                got.smallImage shouldBe e.string("smallImage")
                got.smallText shouldBe e.string("smallText")
                got.buttons shouldBe e["buttons"]?.jsonArray.orEmpty().map {
                    DiscordActivity.Button(it.jsonObject.string("label")!!, it.jsonObject.string("url")!!)
                }
            }
        }
    }

    @Test
    fun `covers are public https hosts only`() {
        DiscordPresenceRules.publicCover("https://s4.anilist.co/file/x.jpg") shouldBe true
        DiscordPresenceRules.publicCover("https://image.tmdb.org/t/p/w500/a.jpg") shouldBe true
        DiscordPresenceRules.publicCover("http://s4.anilist.co/x.jpg") shouldBe false
        DiscordPresenceRules.publicCover("https://s4.anilist.co@evil.example/x.jpg") shouldBe false
        DiscordPresenceRules.publicCover("https://my-addon.example/poster.jpg") shouldBe false
        DiscordPresenceRules.publicCover("https://s4.anilist.co.evil.example/x.jpg") shouldBe false
    }
}
