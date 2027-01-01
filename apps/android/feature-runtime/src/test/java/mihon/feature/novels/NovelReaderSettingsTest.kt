package mihon.feature.novels

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test
import java.io.File
import kotlin.math.abs

/** `contracts/fixtures/novels/reader/settings-cases.json`: the same cases the shared reader's tests run. */
class NovelReaderSettingsTest {

    private val fixture = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .map { File(it, "contracts/fixtures/novels/reader/settings-cases.json") }
        .first { it.isFile }
        .let { Json.parseToJsonElement(it.readText()).jsonObject }

    private val defaults = NovelReaderSettings.CONTRACT_DEFAULTS

    private fun same(actual: JsonElement?, expected: JsonElement?, context: String) {
        val a = actual as? JsonPrimitive
        val e = expected as? JsonPrimitive
        if (a != null && e != null && !a.isString && !e.isString && a.content.toDoubleOrNull() != null &&
            e.content.toDoubleOrNull() != null
        ) {
            check(abs(a.content.toDouble() - e.content.toDouble()) < 1e-9) { "$context: $a != $e" }
        } else {
            check(actual == expected) { "$context: $actual != $expected" }
        }
    }

    private fun check(settings: NovelReaderSettings, expected: JsonObject, context: String) {
        val expectedAll = defaults.toJson().toMutableMap().also { it.putAll(expected) }
        val actual = settings.toJson()
        expectedAll.forEach { (key, value) -> same(actual[key], value, "$context / $key") }
    }

    @Test
    fun `settings cases`() {
        val cases = fixture.getValue("cases").jsonArray
        cases.forEach { element ->
            val case = element.jsonObject
            val name = case.getValue("name").jsonPrimitive.content
            val prev = case["prev"]?.let { defaults.apply(it) } ?: defaults
            check(prev.apply(case["input"]), case.getValue("expected").jsonObject, name)
        }
        (cases.size > 30) shouldBe true
    }

    @Test
    fun `contrast cases`() {
        fixture.getValue("contrast").jsonObject.getValue("cases").jsonArray.forEach { element ->
            val case = element.jsonObject
            val fg = case.getValue("fg").jsonPrimitive.content
            val bg = case.getValue("bg").jsonPrimitive.content
            val ratio = case.getValue("ratio").jsonPrimitive.content.toDouble()
            (abs(Math.round(NovelReaderSettings.contrastRatio(fg, bg) * 100) / 100.0 - ratio) < 1e-9) shouldBe true
            NovelReaderSettings.ensureContrast(fg, bg) shouldBe case.getValue("adjusted").jsonPrimitive.content
        }
    }

    @Test
    fun `profile cases`() {
        fixture.getValue("profiles").jsonObject.getValue("cases").jsonArray.forEach { element ->
            val case = element.jsonObject
            val name = case.getValue("name").jsonPrimitive.content
            val result = NovelReaderProfiles.parse(case.getValue("input").jsonPrimitive.content)
            val expected = case.getValue("expected").jsonArray
            result.size shouldBe expected.size
            result.zip(expected).forEach { (profile, want) ->
                profile.name shouldBe want.jsonObject.getValue("name").jsonPrimitive.content
                check(profile.settings, want.jsonObject.getValue("settings").jsonObject, name)
            }
        }
    }

    @Test
    fun `stored form round trips`() {
        val changed = defaults.with("fontSize", 31).with("theme", "custom").with("lineSpacing", 1.85)
        NovelReaderSettings.parse(changed.toJson().toString()) shouldBe changed
    }

    @Test
    fun `a stored speed does not start auto-scroll by itself`() {
        val settings = defaults.with("autoScroll", 4)
        val idle = NovelReaderSettings.Runtime(systemDark = false, reduceMotion = false)
        settings.toBridge(idle).getValue("autoScroll") shouldBe JsonPrimitive(0)
        settings.toBridge(idle.copy(autoRunning = true)).getValue("autoScroll") shouldBe JsonPrimitive(4)
    }

    @Test
    fun `a custom font that is gone falls back to the default one`() {
        val settings = defaults.with("font", "custom").with("customFontName", "Mine")
        val runtime = NovelReaderSettings.Runtime(systemDark = true, reduceMotion = false)
        settings.toBridge(runtime).getValue("font") shouldBe JsonPrimitive("newsreader")
        settings.toBridge(runtime.copy(customFontReady = true)).getValue("font") shouldBe JsonPrimitive("custom")
        settings.toBridge(runtime).getValue("systemDark") shouldBe JsonPrimitive(true)
    }

    @Test
    fun `colours follow the system with day and night themes`() {
        val settings = NovelReaderSettings.INITIAL.with("dayTheme", "sepia").with("nightTheme", "black")
        settings.colours(systemDark = false).background shouldBe NovelReaderTheme.SEPIA.background
        settings.colours(systemDark = true).background shouldBe NovelReaderTheme.BLACK.background
        settings.colours(systemDark = true).dark shouldBe true
    }
}
