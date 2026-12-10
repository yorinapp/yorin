package mihon.feature.habits

import kotlinx.serialization.json.JsonObject
import mihon.feature.media.core.Fixtures
import mihon.feature.media.core.bool
import mihon.feature.media.core.int
import mihon.feature.media.core.list
import mihon.feature.media.core.long
import mihon.feature.media.core.objects
import mihon.feature.media.core.string
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.time.ZoneId

/** The `readingPlan` group of `logic-cases.json`, the cases iOS runs too. */
class ReadingPlanTest {

    private val cases = Fixtures.json("logic-cases.json")["readingPlan"] as JsonObject

    private fun zone(item: JsonObject) = ZoneId.of(item["timeZone"].string())

    @Test
    fun `daily count`() {
        for (pair in cases["dailyCount"].list()) {
            val raw = pair.list()[0].int()
            assertEquals(pair.list()[1].int(), ReadingPlan.dailyCount(raw), "raw $raw")
        }
    }

    @Test
    fun `plan progress`() {
        for (item in cases["planProgress"].objects()) {
            val queue = item["queue"].objects().map {
                ReadingPlan.Entry(it["series"].string()!!, it["dailyCount"].int(), it["left"].int()!!)
            }
            val finished = item["finishedToday"].objects().map {
                ReadingPlan.Finished(it["series"].string()!!, it["chapter"].string()!!)
            }
            val expect = item["expect"] as JsonObject
            val actual = ReadingPlan.planProgress(queue, finished)
            val name = item["name"].string()
            assertEquals(
                expect["rows"].objects().map {
                    ReadingPlan.Row(it["series"].string()!!, it["done"].int()!!, it["target"].int()!!)
                },
                actual.rows,
                name,
            )
            assertEquals(expect["skipped"].list().map { it.string() }, actual.skipped, name)
            assertEquals(expect["done"].int(), actual.done, name)
            assertEquals(expect["target"].int(), actual.target, name)
            assertEquals(expect["met"].bool(), actual.met, name)
        }
    }

    @Test
    fun `local day`() {
        for (item in cases["localDay"].objects()) {
            assertEquals(
                item["expect"].string(),
                ReadingPlan.localDay(item["at"].long()!!, zone(item)),
                item.toString(),
            )
        }
    }

    @Test
    fun streak() {
        for (item in cases["streak"].objects()) {
            val actual = ReadingPlan.streak(
                item["now"].long()!!,
                zone(item),
                item["metDays"].list().mapNotNull { it.string() },
            )
            val expect = item["expect"] as JsonObject
            val name = item["name"].string()
            assertEquals(expect["current"].int(), actual.current, name)
            assertEquals(expect["longest"].int(), actual.longest, name)
        }
    }

    @Test
    fun `lock state`() {
        for (item in cases["lockState"].objects()) {
            val actual = ReadingPlan.lockState(
                now = item["now"].long()!!,
                lockOn = item["lockOn"].bool(),
                goalMet = item["goalMet"].bool(),
                unlockedUntil = item["unlockedUntil"].long(),
                inChapter = item["inChapter"].bool(),
            )
            assertEquals(item["expect"].string(), actual.name.lowercase(), item["name"].string())
        }
    }

    @Test
    fun `unlock until`() {
        for (item in cases["unlockUntil"].objects()) {
            assertEquals(
                item["expect"].long(),
                ReadingPlan.unlockUntil(item["now"].long()!!, zone(item)),
                item["name"].string(),
            )
        }
    }

    @Test
    fun `pin reset`() {
        for (item in cases["pinReset"].objects()) {
            val actual = ReadingPlan.pinReset(item["requestedAt"].long()!!, item["now"].long()!!)
            val expect = item["expect"] as JsonObject
            val name = item["name"].string()
            assertEquals(expect["readyAt"].long(), actual.readyAt, name)
            assertEquals(expect["ready"].bool(), actual.ready, name)
            assertEquals(expect["remainingMs"].long(), actual.remainingMs, name)
        }
    }

    @Test
    fun `pin valid`() {
        for (pair in cases["pinValid"].list()) {
            val pin = pair.list()[0].string().orEmpty()
            assertEquals(pair.list()[1].bool(), ReadingPlan.pinValid(pin), "pin '$pin'")
        }
    }
}
