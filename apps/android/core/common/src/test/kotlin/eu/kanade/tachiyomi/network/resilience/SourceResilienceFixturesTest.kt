package eu.kanade.tachiyomi.network.resilience

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.intOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Test
import java.io.File
import java.time.Instant

/** Runs every case of `contracts/fixtures/sources/resilience`, the same files iOS, desktop and Flutter run. */
class SourceResilienceFixturesTest {

    private fun load(name: String): JsonObject {
        val dir = requireNotNull(System.getProperty("yorin.resilience.fixtures")) { "fixtures dir not set" }
        return Json.parseToJsonElement(File(dir, name).readText()).jsonObject
    }

    private fun JsonObject.str(key: String) = this[key]?.jsonPrimitive?.contentOrNull
    private fun JsonObject.cases() = this["cases"]!!.jsonArray.map { it.jsonObject }

    private fun headers(o: JsonObject?): Map<String, String> =
        o?.mapValues { it.value.jsonPrimitive.content }.orEmpty()

    @Test
    fun `timings match the fixture`() {
        val t = load("timings.json")
        assertEquals(t["hiddenAttemptSeconds"]!!.jsonPrimitive.doubleOrNull, ResilienceTimings.HIDDEN_ATTEMPT_SECONDS)
        assertEquals(
            t["dismissCooldownSeconds"]!!.jsonPrimitive.doubleOrNull,
            ResilienceTimings.DISMISS_COOLDOWN_SECONDS,
        )
        assertEquals(
            t["defaultRetryAfterSeconds"]!!.jsonPrimitive.intOrNull,
            ResilienceTimings.DEFAULT_RETRY_AFTER_SECONDS,
        )
        assertEquals(t["minRetryAfterSeconds"]!!.jsonPrimitive.intOrNull, ResilienceTimings.MIN_RETRY_AFTER_SECONDS)
        assertEquals(t["maxRetryAfterSeconds"]!!.jsonPrimitive.intOrNull, ResilienceTimings.MAX_RETRY_AFTER_SECONDS)
        assertEquals(
            t["downloadRetriesAfterPause"]!!.jsonPrimitive.intOrNull,
            ResilienceTimings.DOWNLOAD_RETRIES_AFTER_PAUSE,
        )
        assertEquals(t["bodySniffBytes"]!!.jsonPrimitive.intOrNull, ResilienceTimings.BODY_SNIFF_BYTES)
    }

    @Test
    fun classify() {
        val file = load("classify-cases.json")
        val now = Instant.parse(file.str("now")).epochSecond
        for (c in file.cases()) {
            val outcome = SourceResilience.classify(
                c["status"]!!.jsonPrimitive.intOrNull!!,
                headers(c["headers"]?.jsonObject),
                c.str("body").orEmpty(),
                now,
            )
            val expected = c["expected"]!!.jsonObject
            val actual = when (outcome) {
                ResponseOutcome.Ok -> "ok"
                ResponseOutcome.Challenge -> "challenge"
                ResponseOutcome.Blocked -> "blocked"
                is ResponseOutcome.RateLimited -> "rateLimited"
                is ResponseOutcome.HttpError -> "httpError"
            }
            assertEquals(expected.str("kind"), actual, c.str("name"))
            if (outcome is ResponseOutcome.RateLimited) {
                assertEquals(
                    expected["retryAfterSeconds"]!!.jsonPrimitive.intOrNull,
                    outcome.retryAfterSeconds,
                    c.str("name"),
                )
            }
            if (outcome is ResponseOutcome.HttpError) {
                assertEquals(expected["status"]!!.jsonPrimitive.intOrNull, outcome.status, c.str("name"))
            }
        }
    }

    @Test
    fun challengeSolved() {
        val file = load("solved-cases.json")
        val now = file["now"]!!.jsonPrimitive.longOrNull!!
        for (c in file.cases()) {
            val cookies = c["cookies"]!!.jsonArray.map {
                val o = it.jsonObject
                SourceResilience.ClearanceCookie(
                    o.str("name")!!,
                    o.str("value")!!,
                    o.str("domain")!!,
                    o["expires"]?.jsonPrimitive?.longOrNull,
                )
            }
            val host = java.net.URI(c.str("url")!!).host
            assertEquals(
                c["expected"]!!.jsonPrimitive.content.toBoolean(),
                SourceResilience.challengeSolved(cookies, host, c.str("before"), now),
                c.str("name"),
            )
        }
    }

    @Test
    fun gate() {
        for (c in load("gate-cases.json").cases()) {
            val gate = ChallengeGate()
            for (e in c["events"]!!.jsonArray.map { it.jsonObject }) {
                val t = e["t"]!!.jsonPrimitive.doubleOrNull!!
                val host = e.str("host")!!
                val id = e.str("id")
                val retried = e["retried"]?.jsonPrimitive?.content == "true"
                val answer = when (e.str("op")) {
                    "request" -> gate.request(host, id!!, t)
                    "challenge" -> gate.challenge(host, id!!, t, retried)
                    "tick" -> gate.tick(host, t)
                    "cleared" -> gate.cleared(host, t)
                    "dismissed" -> gate.dismissed(host, t)
                    "unsolved" -> gate.unsolved(host, t)
                    else -> error("unknown op")
                }
                val label = "${c.str("name")} @$t"
                val expected = e["expected"]!!.jsonObject
                when (expected.str("action")) {
                    "send" -> assertEquals(GateAnswer.Send, answer, label)
                    "wait" -> assertEquals(GateAnswer.Wait, answer, label)
                    "startHidden" -> assertEquals(GateAnswer.StartHidden, answer, label)
                    "showSheet" -> assertEquals(GateAnswer.ShowSheet, answer, label)
                    "none" -> assertEquals(GateAnswer.None, answer, label)
                    "fail" -> assertEquals(GateAnswer.Fail(), answer, label)
                    "retry" -> assertEquals(GateAnswer.Retry(ids(expected)), answer, label)
                    "failQueued" -> assertEquals(
                        GateAnswer.FailQueued(ids(expected), expected["cooldownUntil"]!!.jsonPrimitive.doubleOrNull!!),
                        answer,
                        label,
                    )
                    else -> error("unknown action")
                }
            }
        }
    }

    private fun ids(o: JsonObject) = (o["ids"] as JsonArray).map { it.jsonPrimitive.content }

    @Test
    fun rateLimit() {
        for (c in load("rate-limit-cases.json").cases()) {
            val pause = RateLimitPause()
            for (e in c["events"]!!.jsonArray.map { it.jsonObject }) {
                val t = e["t"]!!.jsonPrimitive.doubleOrNull!!
                val host = e.str("host")!!
                val download = e.str("kind") == "download"
                val answer = if (e.str("op") == "request") {
                    pause.request(host, download, t)
                } else {
                    pause.response(
                        host,
                        download,
                        e["attempt"]!!.jsonPrimitive.intOrNull!!,
                        e["status"]!!.jsonPrimitive.intOrNull!!,
                        headers(e["headers"]?.jsonObject),
                        t,
                    )
                }
                val label = "${c.str("name")} @$t"
                val expected = e["expected"]!!.jsonObject
                when (expected.str("action")) {
                    "send" -> assertEquals(GateAnswer.Send, answer, label)
                    "done" -> assertEquals(GateAnswer.Done, answer, label)
                    "waitUntil" -> assertEquals(
                        GateAnswer.WaitUntil(expected["until"]!!.jsonPrimitive.doubleOrNull!!),
                        answer,
                        label,
                    )
                    "retryAt" -> assertEquals(
                        GateAnswer.RetryAt(expected["at"]!!.jsonPrimitive.doubleOrNull!!),
                        answer,
                        label,
                    )
                    "fail" -> assertEquals(
                        GateAnswer.Fail(
                            expected["message"]!!.jsonObject["seconds"]!!.jsonPrimitive.intOrNull,
                            expected["pausedUntil"]!!.jsonPrimitive.doubleOrNull,
                        ),
                        answer,
                        label,
                    )
                    else -> error("unknown action")
                }
            }
        }
    }

    @Test
    fun listState() {
        for (c in load("empty-cases.json").cases()) {
            val state = SourceResilience.listState(
                c["page"]!!.jsonPrimitive.intOrNull!!,
                c["itemCount"]!!.jsonPrimitive.intOrNull!!,
                c["hasSite"]!!.jsonPrimitive.content.toBoolean(),
            )
            val expected = c["expected"]!!.jsonObject
            val kind = when (state.kind) {
                SourceResilience.ListKind.Results -> "results"
                SourceResilience.ListKind.EmptyFirstPage -> "emptyFirstPage"
                SourceResilience.ListKind.Empty -> "empty"
                SourceResilience.ListKind.EndOfList -> "endOfList"
            }
            assertEquals(expected.str("state"), kind, c.str("name"))
            assertEquals(
                expected["actions"]!!.jsonArray.map { (it as JsonPrimitive).content },
                state.actions.map { if (it == SourceResilience.ListAction.Retry) "retry" else "openInWebView" },
                c.str("name"),
            )
            assertEquals(expected.str("hint"), state.hintKey, c.str("name"))
        }
    }
}
