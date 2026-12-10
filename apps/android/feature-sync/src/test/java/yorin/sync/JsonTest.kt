package yorin.sync

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class JsonTest {
    @Test
    fun doublesPrintLikeFoundation() {
        swiftDouble(5.0) shouldBe "5"
        swiftDouble(5.5) shouldBe "5.5"
        swiftDouble(-1.0) shouldBe "-1"
        swiftDouble(0.1) shouldBe "0.1"
        swiftDouble(0.0001) shouldBe "0.0001"
        swiftDouble(0.00001) shouldBe "1e-05"
        swiftDouble(1e16) shouldBe "1e+16"
        swiftDouble(1.2345e16) shouldBe "1.2345e+16"
        swiftDouble(9_007_199_254_740_992.0) shouldBe "9007199254740992"
        swiftDouble(5.1f.toDouble()) shouldBe "5.099999904632568"
        swiftDouble(100.0) shouldBe "100"
        swiftDouble(8.5) shouldBe "8.5"
    }

    @Test
    fun stringsAndKeys() {
        val v = obj {
            put("u", J.Str("/a/b"))
            put("b", J.Arr(listOf(J.Bool(true), J.Int(3))))
            put("ab", J.Str("é\"\\\n\u0001"))
        }
        encodeJson(v, false) shouldBe """{"ab":"é\"\\\n\u0001","b":[true,3],"u":"/a/b"}"""
        encodeJson(v, true) shouldBe """{"ab":"é\"\\\n\u0001","b":[true,3],"u":"\/a\/b"}"""
    }

    @Test
    fun tiesCompareFoundationEncodings() {
        // Strings compare as their JSON: "[9]" beats "[10]", true beats false.
        Stamped(9L, 5).merged(Stamped(10L, 5)).value shouldBe 9L
        Stamped(false, 5).merged(Stamped(true, 5)).value shouldBe true
        // Slashes are escaped in the comparison: "\/" (0x5C) sorts after "0".
        Stamped("a0", 1).merged(Stamped("a/", 1)).value shouldBe "a/"
        Stamped(1L, 6).merged(Stamped(9L, 5)).value shouldBe 1L
    }

    @Test
    fun extrasSkipWhatTheyCannotReadAndRoundTrip() {
        val future = """{"st": {"k": [{"z": 1}, 9], "ok": [{"i": 1}, 2]}, "cv": {"1\n/a": [7, 1]}, "new": 1}"""
        val decoded = SyncExtras.fromJ(parseJson(future.toByteArray()))
        decoded.settings.size shouldBe 1
        decoded.settings["ok"] shouldBe Stamped<SyncSettingValue>(SyncSettingValue.Int(1), 2)
        decoded.covers.isEmpty() shouldBe true

        val extras = SyncExtras(
            settings = mapOf(
                "b" to Stamped<SyncSettingValue>(SyncSettingValue.Bool(true), 1),
                "i" to Stamped<SyncSettingValue>(SyncSettingValue.Int(2), 2),
                "d" to Stamped<SyncSettingValue>(SyncSettingValue.Double(2.0), 3),
                "s" to Stamped<SyncSettingValue>(SyncSettingValue.Str("x"), 4),
                "a" to Stamped<SyncSettingValue>(SyncSettingValue.Strings(listOf("y")), 5),
            ),
            covers = mapOf("1\n/a" to Stamped<String?>("abc", 4), "1\n/b" to Stamped<String?>(null, 6)),
        )
        val text = encodeJson(extras.toJ(), false)
        text.contains(""""d":[{"d":2},3]""") shouldBe true
        SyncExtras.fromJ(parseJson(text.toByteArray())) shouldBe extras
    }

    @Test
    fun malformedPositionDeviceCostsNothing() {
        val plain = SyncChapter.fromJ(parseJson("""{"u": "/c/1", "p": [3, 5]}""".toByteArray()))
        plain.lastPageDevice shouldBe null
        plain.lastPageRead shouldBe Stamped(3L, 5)
        val odd = SyncChapter.fromJ(parseJson("""{"u": "/c/1", "p": [3, 5], "pd": 7}""".toByteArray()))
        odd.lastPageDevice shouldBe null
        odd.lastPageRead.value shouldBe 3L
    }

    @Test
    fun defaultsAreLeftOut() {
        val read = chapter("/c/1", true, 9)
        val entry = SyncManga(
            key = SyncMangaKey(7, "/m/1"),
            title = "Title",
            library = Stamped(SyncLibraryState(true, 100), 1),
            chapters = listOf(SyncChapter("/c/untouched"), read),
            customInfo = Stamped(SyncCustomInfo(title = "Edited", status = 2), 3),
        )
        val snapshot = SyncSnapshot(listOf(SyncCategory("x", Stamped("A", 1))), listOf(entry))
        val text = encodeJson(snapshot.toJ(), false)
        text.contains("\"b\"") shouldBe false
        SyncSnapshot.fromJ(parseJson(text.toByteArray())) shouldBe snapshot
    }

    @Test
    fun watchClockFormats() {
        watchClock(751_000) shouldBe "12:31"
        watchClock(3_725_000) shouldBe "1:02:05"
        watchClock(-5) shouldBe "0:00"
    }

    @Test
    fun placeholderNames() {
        placeholderTarget(".AAA.json.icloud", "json") shouldBe "AAA.json"
        placeholderTarget("AAA.json", "json") shouldBe null
        placeholderTarget(".other.txt.icloud", "json") shouldBe null
        placeholderTarget(".AAA.json.gz.icloud", "json.gz") shouldBe "AAA.json.gz"
        placeholderTarget(".AAA.json.icloud", "json.gz") shouldBe null
        isPlaceholder(".cover.jpg.icloud") shouldBe true
        isPlaceholder("AAA.json") shouldBe false
        isPlaceholder(".icloud") shouldBe false
    }
}
