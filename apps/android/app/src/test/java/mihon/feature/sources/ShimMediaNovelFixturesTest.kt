package mihon.feature.sources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.runtime.MediaJsContext
import mihon.feature.media.runtime.MediaJsSetup
import mihon.feature.media.runtime.MediaLoadException
import mihon.feature.media.runtime.MediaPrelude
import mihon.feature.media.runtime.MediaShims
import mihon.feature.media.runtime.MediaTestSupport
import mihon.feature.novels.ireader.IReaderEntry
import mihon.feature.novels.mana.ManaBooks
import mihon.feature.novels.runtime.IReaderLoad
import mihon.feature.novels.runtime.InMemoryNovelPluginStorage
import mihon.feature.novels.runtime.ManaLoad
import mihon.feature.novels.runtime.NovelHostEnvironment
import mihon.feature.novels.runtime.NovelJsContext
import mihon.feature.novels.runtime.NovelScripts
import mihon.feature.sources.ShimFixtureSupport.check
import mihon.feature.sources.ShimFixtureSupport.checkRequests
import mihon.feature.sources.ShimFixtureSupport.literal
import mihon.feature.sources.ShimFixtureSupport.read
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Test
import java.io.File

/**
 * The media-context cases of `seanime/cases.json` (streams, torrents, manifests), `ireader/cases.json` and the novel and
 * install cases of `mana/cases.json` in the app's
 * real contexts, with the semantics of `contracts/source-shims/test/run.mjs`.
 */
class ShimMediaNovelFixturesTest {

    private fun seanimeScripts(): List<Pair<String, String>> = listOf(
        "prelude.js" to read(File(ShimFixtureSupport.novelDist, "prelude.js")),
        "vendor.js" to read(File(ShimFixtureSupport.novelDist, "vendor.js")),
        "shim-base.js" to read(File(ShimFixtureSupport.shims, "common/shim-base.js")),
        "seanime-shim.js" to read(File(ShimFixtureSupport.shims, "seanime/seanime-shim.js")),
    )

    @Test
    fun `every bundled shim is the shared one and matches its pin`() {
        val pins = read(File(ShimFixtureSupport.shims, "shims.sha256")).lines().filter { it.isNotBlank() }
            .associate { line -> line.substringAfter("  ").trim() to line.substringBefore("  ") }
        MediaShims.PINS shouldBe pins
        for ((path, pin) in pins) {
            val shared = File(ShimFixtureSupport.shims, path)
            MediaPrelude.sha256(shared.readBytes()) shouldBe pin
            val bundled = File("src/main/assets/media/" + path.substringAfterLast('/'))
            MediaShims.verified(path, read(bundled)) shouldBe read(shared)
        }
        val changed = try {
            MediaShims.verified(
                "mana/mana-shim.js",
                "// changed\n" + read(File(ShimFixtureSupport.shims, "mana/mana-shim.js")),
            )
            false
        } catch (_: MediaLoadException) {
            true
        }
        changed shouldBe true
    }

    @Test
    fun `seanime stream, torrent and manifest cases run in the media context`(): Unit = runBlocking {
        val dir = File(ShimFixtureSupport.fixtures, "seanime")
        val spec = ShimFixtureSupport.json(File(dir, "cases.json"))
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
            .filter { it["context"]?.jsonPrimitive?.content in setOf("media", "manifest") }
        cases.size shouldBe 21
        val failures = mutableListOf<String>()
        for (case in cases) {
            val name = "seanime: ${case["name"]!!.jsonPrimitive.content}"
            val requested = mutableListOf<String>()
            val src = (case["source"]?.jsonPrimitive?.content?.let { spec["sources"]!!.jsonObject[it] } as? JsonObject)
                ?: JsonObject(emptyMap())
            val key = src["sourceId"]?.jsonPrimitive?.content ?: "seanime.example"
            val environment = MediaTestSupport.environment(
                MediaTestSupport.client(ShimFixtureSupport.interceptor(spec, dir, requested)),
            )
            val manifestCase = case["context"]!!.jsonPrimitive.content == "manifest"
            val torrent = case["runtime"]?.jsonPrimitive?.content == "torrent"
            val after = seanimeScripts().toMutableList()
            if (!manifestCase) {
                val code = src["code"]?.jsonPrimitive?.content?.let { read(File(dir, it)) } ?: ""
                val entry = ShimFixtureSupport.entry("seanime", src, dir)
                if (MediaShims.seanimeIsTypeScript(entry.toString())) {
                    after += "ts-strip.js" to read(File(ShimFixtureSupport.shims, "seanime/ts-strip.js"))
                }
                after += "seanime-load.js" to "__seanimeShim.load(${literal(entry.toString())}, ${literal(code)}); 0"
            }
            var error: String? = null
            var value: JsonElement? = null
            try {
                val settings = (case["settings"] as? JsonObject) ?: JsonObject(emptyMap())
                val (context, _) = MediaJsContext.loadRaw(
                    MediaTestSupport.prelude,
                    MediaJsSetup(
                        after = after,
                        runtime = if (torrent) "__seanimeRuntime" else "__mediaRuntime",
                        describe = false,
                    ),
                    key,
                    settings,
                    environment,
                )
                try {
                    val call = case["call"]?.jsonPrimitive?.content
                    when {
                        manifestCase -> {
                            val text = read(File(dir, case["manifest"]!!.jsonPrimitive.content))
                            val url = case["manifestUrl"]!!.jsonPrimitive.content
                            value = Json.parseToJsonElement(
                                context.evaluateText(
                                    "JSON.stringify(__seanimeShim.parseManifest(${literal(text)}, ${literal(url)}))",
                                )!!,
                            )
                        }
                        call == "load" -> value = JsonPrimitive(true)
                        call == "describe" -> value = Json.parseToJsonElement(
                            context.evaluateText(
                                "${if (torrent) "__seanimeRuntime" else "__mediaRuntime"}.describe()",
                            )!!,
                        )
                        else -> {
                            (case["before"] as? JsonArray)?.forEach {
                                val pre = it.jsonObject
                                // A `settings` step replaces the stored values, as the app does when the user changes one.
                                val changed = pre["settings"] as? JsonObject
                                if (changed != null) {
                                    context.setSettings(changed)
                                } else {
                                    runCatching {
                                        context.invoke(pre["call"]!!.jsonPrimitive.content, pre["args"]!!.jsonArray)
                                    }
                                }
                            }
                            value = Json.parseToJsonElement(context.invoke(call!!, case["args"]!!.jsonArray))
                        }
                    }
                } finally {
                    context.close()
                }
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
    }

    @Test
    fun `ireader cases run in the novel context`(): Unit = runBlocking {
        val dir = File(ShimFixtureSupport.fixtures, "ireader")
        val spec = ShimFixtureSupport.json(File(dir, "cases.json"))
        val shim = read(File(ShimFixtureSupport.shims, "ireader/ireader-shim.js"))
        val scripts = NovelScripts.fromDirectory(ShimFixtureSupport.novelDist)
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
        cases.size shouldBe 8
        val failures = mutableListOf<String>()
        for (case in cases) {
            val name = "ireader: ${case["name"]!!.jsonPrimitive.content}"
            val requested = mutableListOf<String>()
            val call = case["call"]!!.jsonPrimitive.content
            var error: String? = null
            var value: JsonElement? = null
            try {
                if (call == "parseIndex") {
                    val entries = IReaderEntry.parse(
                        case["indexUrl"]!!.jsonPrimitive.content,
                        read(File(dir, case["index"]!!.jsonPrimitive.content)),
                    )
                    value = JsonArray(entries.map { it.raw })
                } else {
                    val src = spec["sources"]!!.jsonObject[case["source"]!!.jsonPrimitive.content]!!.jsonObject
                    val index = IReaderEntry.parse(
                        src["indexUrl"]!!.jsonPrimitive.content,
                        read(File(dir, src["index"]!!.jsonPrimitive.content)),
                    )
                    val entry = index.first { it.id == src["id"]!!.jsonPrimitive.content }
                    val runtime = src["runtime"]?.jsonPrimitive?.content?.let { read(File(dir, it)) }
                    val environment = NovelHostEnvironment(
                        client = OkHttpClient.Builder()
                            .addInterceptor(ShimFixtureSupport.interceptor(spec, dir, requested)).build(),
                        scope = kotlinx.coroutines.CoroutineScope(
                            kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.Default,
                        ),
                        callTimeoutMs = 20_000,
                    )
                    MediaTestSupport.quickJsReady
                    val context = NovelJsContext.load(
                        scripts,
                        read(File(dir, src["code"]!!.jsonPrimitive.content)),
                        entry.id,
                        InMemoryNovelPluginStorage(),
                        environment,
                        IReaderLoad(shim, entry.raw.toString(), runtime),
                    )
                    try {
                        when (call) {
                            "load" -> value = Json.parseToJsonElement("""{"ok":true}""")
                            "describe" -> value = Json.parseToJsonElement(context.describe())
                            else -> {
                                val reply = Json.parseToJsonElement(
                                    context.invoke(call, (case["args"] ?: JsonArray(emptyList())).toString()),
                                )
                                val failure = (reply as? JsonObject)?.get("error")
                                if (failure != null) error = failure.toString() else value = reply
                            }
                        }
                    } finally {
                        context.close()
                    }
                }
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
    }

    @Test
    fun `mana book cases run in the novel context`(): Unit = runBlocking {
        val dir = File(ShimFixtureSupport.fixtures, "mana")
        val spec = ShimFixtureSupport.json(File(dir, "cases.json"))
        val shimBase = read(File(ShimFixtureSupport.shims, "common/shim-base.js"))
        val shim = read(File(ShimFixtureSupport.shims, "mana/mana-shim.js"))
        val scripts = NovelScripts.fromDirectory(ShimFixtureSupport.novelDist)
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
            .filter { it["context"]?.jsonPrimitive?.content in setOf("novel", "install") }
        cases.size shouldBe 13
        val failures = mutableListOf<String>()
        for (case in cases) {
            val name = "mana: ${case["name"]!!.jsonPrimitive.content}"
            val requested = mutableListOf<String>()
            val call = case["call"]!!.jsonPrimitive.content
            var error: String? = null
            var value: JsonElement? = null
            try {
                val src = spec["sources"]!!.jsonObject[case["source"]!!.jsonPrimitive.content]!!.jsonObject
                val code = read(File(dir, src["code"]!!.jsonPrimitive.content))
                if (case["context"]!!.jsonPrimitive.content == "install") {
                    value = JsonPrimitive(ManaBooks.isDocumentSource(code))
                } else {
                    val list = ShimFixtureSupport.json(File(dir, src["list"]!!.jsonPrimitive.content))
                    val source = list["sources"]!!.jsonArray.map { it.jsonObject }
                        .first { it["id"] == src["id"] }
                    val entry = JsonObject(mapOf("source" to source, "repoUrl" to src["repoUrl"]!!))
                    val novel = ManaBooks.novelEntry(entry, "https://example.test/code.mana", null)
                    val environment = NovelHostEnvironment(
                        client = OkHttpClient.Builder()
                            .addInterceptor(ShimFixtureSupport.interceptor(spec, dir, requested)).build(),
                        scope = kotlinx.coroutines.CoroutineScope(
                            kotlinx.coroutines.SupervisorJob() + kotlinx.coroutines.Dispatchers.Default,
                        ),
                        callTimeoutMs = 20_000,
                    )
                    MediaTestSupport.quickJsReady
                    val context = NovelJsContext.load(
                        scripts,
                        code,
                        novel.pluginId,
                        InMemoryNovelPluginStorage(),
                        environment,
                        ManaLoad(shimBase, shim, entry.toString()),
                    )
                    try {
                        when (call) {
                            "load" -> value = Json.parseToJsonElement("""{"ok":true}""")
                            "describe" -> value = Json.parseToJsonElement(context.describe())
                            else -> {
                                val reply = Json.parseToJsonElement(
                                    context.invoke(call, (case["args"] ?: JsonArray(emptyList())).toString()),
                                )
                                val failure = (reply as? JsonObject)?.get("error")
                                if (failure != null) error = failure.toString() else value = reply
                            }
                        }
                    } finally {
                        context.close()
                    }
                }
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
    }
}
