package yorin.core.translation

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.double
import kotlinx.serialization.json.int
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertNull
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import java.io.File
import kotlin.math.abs

/** `contracts/fixtures/translation` against its answer keys (iOS and desktop check the same). */
class TranslationFixturesTest {
    private fun json(name: String): JsonObject {
        val dir = requireNotNull(System.getProperty("yorin.translation.fixtures")) {
            "yorin.translation.fixtures not set"
        }
        return Json.parseToJsonElement(File(dir, name).readText()).jsonObject
    }

    private val JsonElement?.s: String get() = this!!.jsonPrimitive.content
    private val JsonElement?.arr: JsonArray get() = this!!.jsonArray
    private val JsonElement?.obj: JsonObject get() = this!!.jsonObject
    private val JsonElement?.i: Int get() = this!!.jsonPrimitive.int
    private val JsonElement?.d: Double get() = this!!.jsonPrimitive.double
    private val JsonElement?.b: Boolean get() = this!!.jsonPrimitive.boolean
    private val JsonElement?.strings: List<String> get() = arr.map { it.s }
    private fun JsonElement?.nullableString(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun close(a: Double, b: Double) = abs(a - b) <= 1e-9

    private fun segment(v: JsonElement?) = TranslationSegment(
        v.obj["text"].s,
        v.obj["prefix"].s,
        v.obj["suffix"].s,
        v.obj["tags"].strings,
    )

    @Test
    fun `languages match the table`() {
        val f = json("languages.json")
        val rows = f["languages"].arr
        assertEquals(TranslationLanguages.all.size, rows.size)
        rows.zip(TranslationLanguages.all).forEach { (j, l) ->
            assertEquals(
                TranslationLanguage(
                    j.obj["code"].s,
                    j.obj["name"].s,
                    j.obj["google"].s,
                    j.obj["deeplSource"].nullableString(),
                    j.obj["deeplTarget"].nullableString(),
                    j.obj["rtl"].b,
                    j.obj["promptName"].nullableString(),
                    j.obj["script"].nullableString(),
                ),
                l,
            )
        }
        assertEquals(TranslationLanguages.AUTO_SOURCE_NAME, f["auto"].obj["promptName"].s)
        for (c in f["appLanguage"].obj["cases"].arr) {
            assertEquals(c.obj["target"].s, TranslationLanguages.appTarget(c.obj["locale"].s), c.toString())
        }
    }

    @Test
    fun `serbian latin`() {
        val f = json("serbian-latin.json")
        val cases = f["cases"].arr
        assertTrue(cases.isNotEmpty())
        for (c in cases) {
            assertEquals(c.obj["latin"].s, TranslationLanguages.serbianLatin(c.obj["text"].s), c.toString())
        }
        for (c in f["scriptOutput"].arr) {
            assertEquals(
                c.obj["result"].s,
                TranslationLanguages.scriptOutput(c.obj["text"].s, c.obj["target"].s),
                c.toString(),
            )
        }
        assertEquals("sr", TranslationLanguages.baseCode("sr-Latn"))
        assertEquals("zh-Hans", TranslationLanguages.baseCode("zh-Hans"))
    }

    @Test
    fun `protect, restore and round trip`() {
        val f = json("segment.json")
        for (c in f["protect"].arr) {
            val fmt = TranslationFormat.of(c.obj["format"].s)!!
            val seg = TranslationSegments.protect(c.obj["raw"].s, fmt)
            assertEquals(segment(c.obj["segment"]), seg, c.toString())
            assertEquals(c.obj["roundTrip"].s, TranslationSegments.restore(seg, seg.text, fmt), c.toString())
        }
        for (c in f["restore"].arr) {
            val fmt = TranslationFormat.of(c.obj["format"].s)!!
            assertEquals(
                c.obj["raw"].s,
                TranslationSegments.restore(segment(c.obj["segment"]), c.obj["translated"].s, fmt),
                c.toString(),
            )
        }
        for ((k, v) in f["breaks"].obj) assertEquals(v.s, TranslationFormat.of(k)!!.lineBreak)
    }

    @Test
    fun `subtitle files`() {
        for (c in json("segment.json")["files"].arr) {
            val name = c.obj["name"].s
            val fmt = TranslationFormat.of(c.obj["format"].s)!!
            val file = TranslationSubtitleFile(c.obj["input"].s, fmt)
            assertEquals(c.obj["cues"].strings, file.cues, name)
            val segs = file.cues.map { TranslationSegments.protect(it, fmt) }
            assertEquals(c.obj["segments"].strings, segs.map { it.text }, name)
            assertEquals(
                c.obj["identityOutput"].s,
                file.write(
                    segs.map {
                        TranslationSegments.restore(it, it.text, fmt)
                    },
                ),
                name,
            )
            val tr = c.obj["translations"].obj
            val out = segs.mapIndexed { i, s -> TranslationSegments.restore(s, tr[i.toString()]?.s ?: s.text, fmt) }
            assertEquals(c.obj["output"].s, file.write(out), name)
        }
    }

    private fun segmentTexts(v: JsonElement?) = v.arr.map { TranslationSegmentText(it.obj["id"].i, it.obj["text"].s) }

    private fun options(v: JsonElement?): TranslationBatchOptions {
        if (v is JsonPrimitive) return TranslationBatchOptions.preset(v.content)!!
        val o = v.obj
        return TranslationBatchOptions(o["maxChars"].i, o["maxSegments"].i, o["contextLines"].i, o["separatorCost"].i)
    }

    @Test
    fun batches() {
        val f = json("batch.json")
        for ((name, p) in f["presets"].obj) assertEquals(options(p), TranslationBatchOptions.preset(name), name)
        for (c in f["cases"].arr) {
            val want = c.obj["batches"].arr.map { b ->
                TranslationBatch(b.obj["ids"].arr.map { it.i }, b.obj["chars"].i, b.obj["contextIds"].arr.map { it.i })
            }
            assertEquals(
                want,
                TranslationBatching.batch(segmentTexts(c.obj["segments"]), options(c.obj["options"])),
                c.obj["name"].s,
            )
        }
        for (c in f["assemble"].arr) {
            val tr = c.obj["translated"].obj.entries.associate { it.key.toInt() to it.value.s }
            assertEquals(c.obj["texts"].strings, TranslationBatching.assemble(segmentTexts(c.obj["segments"]), tr))
        }
    }

    @Test
    fun `llm prompt and replies`() {
        val f = json("llm.json")
        assertEquals(f["systemTemplate"].s, TranslationLlm.SYSTEM_TEMPLATE)
        for ((k, v) in f["kinds"].obj) assertEquals(v.s, TranslationContentKind.of(k)!!.promptDescription)
        for (c in f["prompts"].arr) {
            val kind = TranslationContentKind.of(c.obj["kind"].s)!!
            assertEquals(c.obj["system"].s, TranslationLlm.systemPrompt(kind, c.obj["source"].s, c.obj["target"].s))
        }
        for (c in f["userMessages"].arr) {
            assertEquals(c.obj["user"].s, TranslationLlm.userMessage(c.obj["texts"].strings, c.obj["context"].strings))
        }
        for (c in f["parseReply"].arr) {
            val got = TranslationLlm.parseReply(c.obj["reply"].s, c.obj["count"].i)
            val err = c.obj["error"].nullableString()
            val want = if (err != null) {
                TranslationReply.Failed(TranslationReplyError.entries.first { it.code == err })
            } else {
                TranslationReply.Texts(c.obj["texts"].strings)
            }
            assertEquals(want, got, c.obj["name"].s)
        }
    }

    @Test
    fun `google free`() {
        val f = json("google-free.json")
        assertEquals(f["urlTemplate"].s, TranslationGoogle.URL_TEMPLATE)
        assertEquals(f["separator"].s, TranslationGoogle.SEPARATOR)
        for (c in f["requests"].arr) {
            val w = c.obj["request"].obj
            assertEquals(
                TranslationGoogleRequest(w["method"].s, w["url"].s, w["contentType"].s, w["body"].s),
                TranslationGoogle.request(c.obj["texts"].strings, c.obj["sl"].s, c.obj["tl"].s),
            )
        }
        for (c in f["parse"].arr) {
            val err = c.obj["error"].nullableString()
            val want = if (err != null) {
                TranslationGoogleResult.Failed(err)
            } else {
                TranslationGoogleResult.Texts(c.obj["texts"].strings, c.obj["detected"].nullableString())
            }
            assertEquals(want, TranslationGoogle.parse(c.obj["body"].s, c.obj["count"].i), c.obj["name"].s)
        }
        for (c in f["split"].arr) {
            assertEquals(
                c.obj["parts"].strings,
                TranslationGoogle.splitSeparated(c.obj["text"].s),
                c.toString(),
            )
        }
    }

    @Test
    fun `cache keys`() {
        for (c in json("cache-key.json")["cases"].arr) {
            val o = c.obj
            assertEquals(
                o["key"].s,
                TranslationCache.key(o["text"].s, o["source"].s, o["target"].s, o["engine"].s, o["model"].s),
                c.toString(),
            )
        }
    }

    @Test
    fun books() {
        val f = json("books.json")
        val blocks = f["blocks"].arr.map {
            TranslationBookBlock(it.obj["index"].i, it.obj["tag"].s, it.obj["text"].s, it.obj["html"].s)
        }
        val got = TranslationBooks.segments(blocks)
        val want = f["segments"].arr.map { w ->
            TranslationBookSegment(w.obj["index"].i, if (w.obj["skip"].b) null else segment(w))
        }
        assertEquals(want, got)
        for (r in f["restore"].arr) {
            val seg = got.first { it.index == r.obj["index"].i }.segment!!
            assertEquals(
                r.obj["html"].s,
                TranslationSegments.restore(seg, r.obj["translated"].s, TranslationFormat.HTML),
            )
        }
        for (w in f["window"].arr) {
            val o = w.obj
            val got2 = TranslationBooks.aheadWindow(
                blocks,
                o["position"].i,
                o["done"].arr.map {
                    it.i
                }.toSet(),
                o["k"].i,
            )
            assertEquals(o["translate"].arr.map { it.i }, got2, w.toString())
        }
    }

    @Test
    fun manga() {
        val f = json("manga.json")
        for (c in f["pages"].arr) {
            val o = c.obj
            val name = o["name"].s
            val p = o["page"].obj
            val page = TranslationPage(
                p["width"].d,
                p["height"].d,
                p["lines"].arr.map {
                    val l = it.obj
                    TranslationOcrLine(l["x"].d, l["y"].d, l["w"].d, l["h"].d, l["text"].s, l["confidence"].d)
                },
            )
            val mode = TranslationReadingMode.valueOf(o["mode"].s.uppercase())
            val got = TranslationManga.balloons(page, mode, o["minConfidence"].d, o["gapFactor"].d)
            val want = o["balloons"].arr
            assertEquals(want.size, got.size, name)
            got.zip(want).forEach { (g, w0) ->
                val w = w0.obj
                assertEquals(w["id"].i, g.id, name)
                assertEquals(w["text"].s, g.text, name)
                assertEquals(w["vertical"].b, g.vertical, name)
                assertEquals(w["lines"].arr.map { it.i }, g.lines, name)
                for ((a, k) in listOf(g.x to "x", g.y to "y", g.w to "w", g.h to "h")) {
                    assertTrue(close(a, w[k].d), "$name $k")
                }
            }
        }
        for (c in f["fit"].arr) {
            val o = c.obj
            val input = TranslationFitInput(
                o["width"].d,
                o["height"].d,
                o["text"].s,
                o["charWidthRatio"].d,
                o["lineHeight"].d,
                o["padding"].d,
                o["minSize"].i,
                o["maxSize"].i,
            )
            val r = o["result"].obj
            assertEquals(
                TranslationFitResult(r["fontSize"].i, r["lines"].strings, r["overflow"].b, r["rtl"].b),
                TranslationManga.fitText(input),
                c.toString(),
            )
        }
    }

    @Test
    fun providers() {
        val f = json("providers.json")
        assertEquals(f["deeplFreeBaseUrl"].s, TranslationProviders.DEEPL_FREE_BASE_URL)
        val rows = f["providers"].arr
        assertEquals(TranslationProviders.all.size, rows.size)
        rows.zip(TranslationProviders.all).forEach { (j0, p) ->
            val j = j0.obj
            assertEquals(
                TranslationProvider(
                    j["id"].s,
                    j["name"].s,
                    j["mode"].s,
                    j["family"].s,
                    j["baseUrl"].s,
                    j["baseUrlEditable"].b,
                    j["key"].s,
                    j["defaultModel"].s,
                    j["modelsPath"].nullableString(),
                    j["jsonMode"].b,
                    j["freeTier"].b,
                    j["keyUrl"].nullableString(),
                    j["batch"].s,
                ),
                p,
            )
        }
        for (c in f["requests"].arr) {
            val o = c.obj
            val p = TranslationProviders.provider(o["provider"].s)!!
            val r = TranslationProviders.llmRequest(
                p,
                o["baseUrl"].s,
                o["model"].s,
                o["key"].s,
                o["system"].s,
                o["user"].s,
            )!!
            val w = o["request"].obj
            assertEquals(w["url"].s, r.url, c.toString())
            assertEquals(w["headers"].obj.mapValues { it.value.s }, r.headers, c.toString())
            assertEquals(w["body"], r.body, c.toString())
        }
        for (c in f["deeplRequests"].arr) {
            val o = c.obj
            val r = TranslationProviders.deeplRequest(
                o["key"].s,
                o["texts"].strings,
                o["source"].s,
                o["target"].s,
            )!!
            val w = o["request"].obj
            assertEquals(w["url"].s, r.url, c.toString())
            assertEquals(w["headers"].obj.mapValues { it.value.s }, r.headers, c.toString())
            assertEquals(w["body"], r.body, c.toString())
        }
        for (c in f["extract"].arr) {
            val o = c.obj
            val result = o["result"]
            val want = when {
                result == null || result is JsonNull -> null
                result is JsonPrimitive -> TranslationExtracted.Text(result.content)
                else -> TranslationExtracted.Texts(result.strings)
            }
            assertEquals(want, TranslationProviders.extractReply(o["family"].s, o["response"]!!), c.toString())
        }
    }

    private fun settingValue(v: JsonElement?): TranslationSettingValue {
        val p = v as? JsonPrimitive
        if (p == null || p is JsonNull) return TranslationSettingValue.Text("")
        return when {
            p.isString -> TranslationSettingValue.Text(p.content)
            p.content == "true" || p.content == "false" -> TranslationSettingValue.Bool(p.boolean)
            p.content.toLongOrNull() != null -> TranslationSettingValue.Int64(p.long)
            else -> TranslationSettingValue.Double(p.double)
        }
    }

    @Test
    fun `backup settings`() {
        val f = json("backup-keys.json")
        val rows = f["keys"].arr
        assertEquals(TranslationSettings.keys.size, rows.size)
        rows.zip(TranslationSettings.keys).forEach { (j0, k) ->
            val j = j0.obj
            assertEquals(j["key"].s, k.first)
            val want: TranslationSettings.Kind = when (j["type"].s) {
                "bool" -> TranslationSettings.Kind.Bool(j["default"].b)
                "sint64" -> TranslationSettings.Kind.Int64(
                    j["min"]!!.jsonPrimitive.long,
                    j["max"]!!.jsonPrimitive.long,
                    j["default"]!!.jsonPrimitive.long,
                )
                "double" -> TranslationSettings.Kind.Double(j["min"].d, j["max"].d, j["step"].d, j["default"].d)
                else -> if (j["values"] is JsonArray) {
                    TranslationSettings.Kind.Choice(j["values"].strings, j["default"].s)
                } else {
                    TranslationSettings.Kind.Text(j["default"].s)
                }
            }
            assertEquals(want, k.second, k.first)
        }
        for (c in f["normalize"].arr) {
            val o = c.obj
            val got = TranslationSettings.normalize(o["key"].s, settingValue(o["value"]), settingValue(o["current"]))
            if ((o["skip"] as? JsonPrimitive)?.boolean == true) {
                assertNull(got, c.toString())
                continue
            }
            val want = settingValue(o["result"])
            if (want is TranslationSettingValue.Double && got is TranslationSettingValue.Double) {
                assertTrue(close(want.value, got.value), c.toString())
            } else {
                assertEquals(want, got, c.toString())
            }
        }
    }
}
