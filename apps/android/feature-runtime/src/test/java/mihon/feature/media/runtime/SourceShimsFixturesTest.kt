package mihon.feature.media.runtime

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.jupiter.api.Test
import java.io.File

/**
 * `contracts/fixtures/sources/{sora,hayase}/cases.json` in the app's real QuickJS context, with the semantics of
 * `contracts/source-shims/test/run.mjs`: a fresh context per case, HTTP answered only from the case file's routes,
 * results compared exactly (numbers as numbers), `error.contains`, `requests` in order.
 */
class SourceShimsFixturesTest {

    private val fixtures = File(System.getProperty("yorin.sourcesFixtures")!!)
    private val shims = File(System.getProperty("yorin.sourceShims")!!)

    private fun read(file: File) = file.readText()
    private fun json(file: File) = Json.parseToJsonElement(read(file)).jsonObject
    private fun literal(text: String) = Json.encodeToString(String.serializer(), text)

    @Test
    fun `the bundled shims are the shared ones and match their pins`() {
        val pins = read(File(shims, "shims.sha256")).lines().filter { it.isNotBlank() }
            .associate { line -> line.substringAfter("  ").trim() to line.substringBefore("  ") }
        val sora = File(shims, "sora/sora-shim.js")
        val hayase = File(shims, "hayase/hayase-shim.js")
        MediaPrelude.sha256(sora.readBytes()) shouldBe pins["sora/sora-shim.js"]
        MediaPrelude.sha256(hayase.readBytes()) shouldBe pins["hayase/hayase-shim.js"]
        MediaShims.SORA_SHA256 shouldBe pins["sora/sora-shim.js"]
        MediaShims.HAYASE_SHA256 shouldBe pins["hayase/hayase-shim.js"]
        MediaShims.verifiedSora(read(File("src/main/assets/media/sora-shim.js")))
        MediaShims.verifiedHayase(read(File("src/main/assets/media/hayase-shim.js")))
        shouldFailLoad { MediaShims.verifiedSora(read(sora) + "\n") }
        shouldFailLoad { MediaShims.verifiedHayase("// changed\n" + read(hayase)) }
    }

    private fun shouldFailLoad(block: () -> Unit) {
        val failed = try {
            block()
            false
        } catch (_: MediaLoadException) {
            true
        }
        failed shouldBe true
    }

    private fun interceptor(spec: JsonObject, dir: File, requested: MutableList<String>) = Interceptor { chain ->
        val request = chain.request()
        val url = request.url.toString().substringBefore('#')
        synchronized(requested) { requested += "${request.method} $url" }
        val route = (spec["routes"] as? JsonArray).orEmpty().map { it.jsonObject }.firstOrNull { r ->
            val wanted = r["url"]!!.jsonPrimitive.content
            val method = r["method"]?.jsonPrimitive?.content
            (if (r["match"]?.jsonPrimitive?.content == "prefix") url.startsWith(wanted) else sameUrl(url, wanted)) &&
                (method == null || method == request.method)
        }
        val status = route?.get("status")?.jsonPrimitive?.content?.toInt() ?: if (route == null) 404 else 200
        val body = when {
            route == null -> "not found"
            route["file"] != null -> read(File(dir, route["file"]!!.jsonPrimitive.content))
            else -> route["body"].let { b ->
                if (b is JsonPrimitive && b.isString) b.content else (b ?: JsonPrimitive("")).toString()
            }
        }
        val builder = Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(status)
            .message(if (status == 200) "OK" else "Status $status").header("Content-Type", "text/html; charset=utf-8")
        (route?.get("headers") as? JsonObject)?.forEach { (k, v) -> builder.addHeader(k, v.jsonPrimitive.content) }
        builder.body(body.toResponseBody("text/html; charset=utf-8".toMediaType())).build()
    }

    private fun sameUrl(a: String, b: String) =
        a == b || runCatching { a.toHttpUrl() == b.toHttpUrl() }.getOrDefault(false)

    private fun settingsOf(case: JsonObject) = (case["settings"] as? JsonObject) ?: JsonObject(emptyMap())

    /** What `run.mjs`'s `check` does with one case's outcome. */
    private fun check(
        name: String,
        expect: JsonObject,
        error: String?,
        value: JsonElement?,
        failures: MutableList<String>,
    ) {
        val wanted = expect["error"] as? JsonObject
        if (wanted != null) {
            val part = wanted["contains"]!!.jsonPrimitive.content
            if (error == null || part !in error) {
                failures += "$name: expected an error with \"$part\", got ${error ?: value}"
            }
            return
        }
        if (error != null) {
            failures += "$name: $error"
            return
        }
        val equals = expect["equals"]
        if (equals != null && !same(value, equals)) {
            failures += "$name: result differs\n  expected $equals\n  actual   $value"
        }
    }

    /** Deep equality where numbers compare as numbers (`1` equals `1.0`). */
    private fun same(a: JsonElement?, b: JsonElement?): Boolean = when {
        a is JsonObject && b is JsonObject -> a.keys == b.keys && a.keys.all { same(a[it], b[it]) }
        a is JsonArray && b is JsonArray -> a.size == b.size && a.indices.all { same(a[it], b[it]) }
        a is JsonPrimitive && b is JsonPrimitive && !a.isString && !b.isString -> {
            val x = a.doubleOrNull
            val y = b.doubleOrNull
            if (x != null && y != null) {
                x == y
            } else {
                a.booleanOrNull == b.booleanOrNull && a.contentOrNull == b.contentOrNull
            }
        }
        a is JsonNull && b is JsonNull -> true
        else -> a == b
    }

    private suspend fun outcome(block: suspend () -> String): Pair<String?, JsonElement?> = try {
        null to Json.parseToJsonElement(block())
    } catch (e: MediaSourceException) {
        e.message to null
    } catch (e: Exception) {
        (e.message ?: e.toString()) to null
    }

    private fun checkRequests(
        name: String,
        expect: JsonObject,
        requested: List<String>,
        failures: MutableList<String>,
    ) {
        val wanted = (expect["requests"] as? JsonArray)?.map { it.jsonPrimitive.content } ?: return
        if (wanted != requested) {
            failures += "$name: requests differ, expected $wanted, actual $requested"
        }
    }

    @Test
    fun `sora cases run in the media context`(): Unit = runBlocking {
        val dir = File(fixtures, "sora")
        val spec = json(File(dir, "cases.json"))
        val shim = read(File(shims, "sora/sora-shim.js"))
        val failures = mutableListOf<String>()
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
        cases.isNotEmpty() shouldBe true
        for (case in cases) {
            val module = spec["modules"]!!.jsonObject[case["module"]!!.jsonPrimitive.content]!!.jsonObject
            val key = module["sourceId"]!!.jsonPrimitive.content
            val requested = mutableListOf<String>()
            val env = MediaTestSupport.environment(MediaTestSupport.client(interceptor(spec, dir, requested)))
            val name = "sora: ${case["name"]!!.jsonPrimitive.content}"
            val manifestFile = module["manifest"]!!.jsonPrimitive.content
            val setup = MediaJsSetup(
                script = read(File(dir, module["script"]!!.jsonPrimitive.content)),
                before = "globalThis.__soraModule = ${literal(read(File(dir, manifestFile)))};",
                after = listOf("sora-shim.js" to shim),
            )
            val (error, value) = try {
                val (context, describe) = MediaJsContext.loadRaw(
                    MediaTestSupport.prelude,
                    setup,
                    key,
                    settingsOf(case),
                    env,
                )
                try {
                    val call = case["call"]!!.jsonPrimitive.content
                    if (call == "describe") {
                        null to Json.parseToJsonElement(describe)
                    } else {
                        (case["before"] as? JsonArray)?.forEach {
                            val pre = it.jsonObject
                            runCatching {
                                context.invoke(pre["call"]!!.jsonPrimitive.content, pre["args"]!!.jsonArray)
                            }
                        }
                        outcome { context.invoke(call, case["args"]!!.jsonArray) }
                    }
                } finally {
                    context.close()
                }
            } catch (e: Exception) {
                (e.message ?: e.toString()) to null
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
    }

    @Test
    fun `hayase cases run in the media context`(): Unit = runBlocking {
        val dir = File(fixtures, "hayase")
        val spec = json(File(dir, "cases.json"))
        val shim = read(File(shims, "hayase/hayase-shim.js"))
        val failures = mutableListOf<String>()
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
        cases.isNotEmpty() shouldBe true
        for (case in cases) {
            val key = case["sourceId"]?.jsonPrimitive?.content ?: "hayase.example"
            val requested = mutableListOf<String>()
            val env = MediaTestSupport.environment(MediaTestSupport.client(interceptor(spec, dir, requested)))
            val name = "hayase: ${case["name"]!!.jsonPrimitive.content}"
            val setup = MediaJsSetup(
                after = listOf("hayase-shim.js" to shim),
                runtime = "__hayaseRuntime",
                describe = false,
            )
            val (error, value) = try {
                val (context, _) = MediaJsContext.loadRaw(MediaTestSupport.prelude, setup, key, settingsOf(case), env)
                try {
                    val call = case["call"]!!.jsonPrimitive.content
                    if (call == "parseManifest") {
                        val text = read(File(dir, case["manifest"]!!.jsonPrimitive.content))
                        val url = case["manifestUrl"]!!.jsonPrimitive.content
                        outcome {
                            context.evaluateText(
                                "JSON.stringify(__hayaseShim.parseManifest(${literal(text)}, ${literal(url)}))",
                            )!!
                        }
                    } else {
                        val manifest = spec["manifest"]!!.jsonObject
                        val parsed = Json.parseToJsonElement(
                            context.evaluateText(
                                "JSON.stringify(__hayaseShim.parseManifest(" +
                                    "${literal(read(File(dir, manifest["file"]!!.jsonPrimitive.content)))}, " +
                                    "${literal(manifest["url"]!!.jsonPrimitive.content)}))",
                            )!!,
                        ).jsonObject
                        val id = case["extension"]!!.jsonPrimitive.content
                        val entry = parsed["extensions"]!!.jsonArray.map { it.jsonObject }
                            .first { it["id"]!!.jsonPrimitive.content == id }
                        val file = (spec["code"] as JsonObject)[id]?.jsonPrimitive?.content
                        val code = file?.let { read(File(dir, it)) } ?: ""
                        context.evaluateText("__hayaseShim.load(${literal(entry.toString())}, ${literal(code)}); ''")
                        if (call == "describe") {
                            outcome { context.evaluateText("__hayaseRuntime.describe()")!! }
                        } else {
                            outcome { context.invoke(call, case["args"]!!.jsonArray) }
                        }
                    }
                } finally {
                    context.close()
                }
            } catch (e: Exception) {
                (e.message ?: e.toString()) to null
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
    }
}
