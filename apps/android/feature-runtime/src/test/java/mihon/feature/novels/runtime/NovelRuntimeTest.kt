package mihon.feature.novels.runtime

import io.kotest.assertions.throwables.shouldThrow
import io.kotest.matchers.collections.shouldBeEmpty
import io.kotest.matchers.collections.shouldContainExactly
import io.kotest.matchers.shouldBe
import io.kotest.matchers.string.shouldContain
import kotlinx.coroutines.async
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.OkHttpClient
import org.junit.jupiter.api.AfterEach
import org.junit.jupiter.api.Test
import org.junit.jupiter.params.ParameterizedTest
import org.junit.jupiter.params.provider.CsvSource
import shiori.domain.novel.model.NovelIds
import java.io.File

/**
 * The example plugins of `contracts/fixtures/novels/plugins/example` on QuickJS (quickjs-kt-jvm in unit tests, as the
 * other JS runtime tests do), with a fixture transport answering from `http.json`, against `expected*.json` as the
 * Node harness and the iOS app check them.
 */
class NovelRuntimeTest {

    private val misses = mutableListOf<String>()
    private val logs = mutableListOf<String>()
    private val opened = mutableListOf<NovelPlugin>()

    @AfterEach
    fun close() = opened.forEach { it.close() }

    private fun client(http: String = "http.json") =
        OkHttpClient.Builder().addInterceptor(NovelTestSupport.replay(misses, http)).build()

    private fun load(
        source: String,
        pluginId: String,
        storage: NovelPluginStorage = InMemoryNovelPluginStorage(),
        http: String = "http.json",
    ): NovelPlugin = runBlocking {
        NovelPlugin.load(
            NovelTestSupport.scripts,
            source,
            pluginId,
            storage,
            NovelTestSupport.environment(client(http), logs),
        )
    }.also { opened += it }

    private fun loadExample(file: String, id: String, http: String = "http.json") =
        load(File(NovelTestSupport.exampleDir, file).readText(), id, http = http)

    private fun invoke(plugin: NovelPlugin, method: String, args: JsonArray): JsonElement = runBlocking {
        novelJson.parseToJsonElement(plugin.invokeRaw(method, args))
    }

    @ParameterizedTest
    @CsvSource(
        "plugin.js,expected.json",
        "plugin-paged.js,expected-paged.json",
        "plugin-bookfiles.js,expected-bookfiles.json",
    )
    fun `example plugin describes itself and answers every recorded call`(file: String, expectedFile: String) {
        val expected = NovelTestSupport.readJson(expectedFile)
        val plugin = loadExample(file, expected.getValue("describe").jsonObject.getValue("id").jsonPrimitive.content)

        plugin.description shouldBe
            novelJson.decodeFromJsonElement(NovelPluginDescription.serializer(), expected.getValue("describe"))

        NovelTestSupport.calls(expected).map { it.jsonObject }.forEach { call ->
            val name = call.getValue("name").jsonPrimitive.content
            val result = invoke(plugin, call.getValue("method").jsonPrimitive.content, call.getValue("args").jsonArray)
            if (result != call.getValue("expected")) {
                error("$file: $name\n  expected ${call.getValue("expected")}\n  got      $result")
            }
        }
        misses.shouldBeEmpty()
    }

    @Test
    fun `resolveBookFile replays to the expected results`() {
        val expected = NovelTestSupport.readJson("expected-resolve.json")
        val file = expected.getValue("plugin").jsonPrimitive.content
        val http = expected.getValue("http").jsonPrimitive.content
        val id = expected.getValue("describe").jsonObject.getValue("id").jsonPrimitive.content

        fun check(plugin: NovelPlugin, step: JsonObject, label: String) {
            val result = invoke(plugin, step.getValue("method").jsonPrimitive.content, step.getValue("args").jsonArray)
            if (result != step.getValue("expected")) {
                error("$label\n  expected ${step.getValue("expected")}\n  got      $result")
            }
        }

        val first = loadExample(file, id, http)
        first.description shouldBe
            novelJson.decodeFromJsonElement(NovelPluginDescription.serializer(), expected.getValue("describe"))
        first.description.resolveBookFile shouldBe true
        expected.getValue("calls").jsonArray.map { it.jsonObject }.forEach { call ->
            check(loadExample(file, id, http), call, call.getValue("name").jsonPrimitive.content)
        }
        expected.getValue("sequences").jsonArray.map { it.jsonObject }.forEach { sequence ->
            val plugin = loadExample(file, id, http)
            sequence.getValue("steps").jsonArray.forEach {
                check(plugin, it.jsonObject, sequence.getValue("name").toString())
            }
        }
        val without = expected.getValue("withoutResolve").jsonObject
        val bare =
            loadExample(without.getValue("plugin").jsonPrimitive.content, without.getValue("id").jsonPrimitive.content)
        bare.description.resolveBookFile shouldBe false
        check(bare, without, "withoutResolve")
        misses.shouldBeEmpty()
    }

    private val requested = java.util.Collections.synchronizedList(mutableListOf<String>())

    private fun loadWaiting(file: String, http: String): NovelPlugin = runBlocking {
        val client = OkHttpClient.Builder()
            .addInterceptor { chain -> chain.proceed(chain.request().also { requested += it.url.toString() }) }
            .addInterceptor(NovelTestSupport.replay(misses, http))
            .build()
        NovelPlugin.load(
            NovelTestSupport.scripts,
            File(NovelTestSupport.exampleDir, file).readText(),
            "example-waiting",
            InMemoryNovelPluginStorage(),
            NovelTestSupport.environment(client, logs),
        )
    }.also { opened += it }

    private fun progressOf(event: JsonObject) = NovelResolveProgress(
        event.getValue("phase").jsonPrimitive.content,
        event["message"]?.jsonPrimitive?.content,
        event["remainingSeconds"]?.jsonPrimitive?.content?.toInt(),
    )

    @Test
    fun `waiting pages replay with progress events and the expected requests`() {
        val expected = NovelTestSupport.readJson("expected-waiting.json")
        val file = expected.getValue("plugin").jsonPrimitive.content
        val http = expected.getValue("http").jsonPrimitive.content

        fun run(plugin: NovelPlugin, step: JsonObject, events: MutableList<NovelResolveProgress>): JsonElement =
            runBlocking {
                novelJson.parseToJsonElement(
                    plugin.invokeRaw("resolveBookFile", step.getValue("args").jsonArray) { events += it },
                )
            }

        loadWaiting(file, http).description shouldBe
            novelJson.decodeFromJsonElement(NovelPluginDescription.serializer(), expected.getValue("describe"))
        expected.getValue("calls").jsonArray.map { it.jsonObject }.forEach { call ->
            val name = call.getValue("name").jsonPrimitive.content
            requested.clear()
            val events = mutableListOf<NovelResolveProgress>()
            val result = run(loadWaiting(file, http), call, events)
            if (result != call.getValue("expected")) {
                error("$name\n  expected ${call.getValue("expected")}\n  got      $result")
            }
            events shouldBe call.getValue("events").jsonArray.map { progressOf(it.jsonObject) }
            requested.toList() shouldBe call.getValue("requests").jsonArray.map { it.jsonPrimitive.content }
        }
        expected.getValue("sequences").jsonArray.map { it.jsonObject }.forEach { sequence ->
            val plugin = loadWaiting(file, http)
            sequence.getValue("steps").jsonArray.map { it.jsonObject }.forEach { step ->
                val result = run(plugin, step, mutableListOf())
                if (result != step.getValue("expected")) {
                    error("${sequence.getValue("name")}\n  expected ${step.getValue("expected")}\n  got      $result")
                }
            }
        }
        misses.shouldBeEmpty()
    }

    @Test
    fun `cancelling a resolve stops its timers, its progress and its requests`() = runBlocking<Unit> {
        val expected = NovelTestSupport.readJson("expected-waiting.json").getValue("cancel").jsonObject
        val plugin = loadWaiting("plugin-waiting.js", "http-waiting.json")
        requested.clear()
        val events = java.util.Collections.synchronizedList(mutableListOf<NovelResolveProgress>())
        val after = expected.getValue("afterEvents").jsonPrimitive.content.toInt()
        val call = async(kotlinx.coroutines.Dispatchers.Default) {
            plugin.invokeRaw("resolveBookFile", expected.getValue("args").jsonArray) { events += it }
        }
        while (events.size < after) kotlinx.coroutines.delay(10)
        call.cancel()
        runCatching { call.await() }
        // The countdown's next tick (1 s) would have reported and refetched the page.
        kotlinx.coroutines.delay(1_600)
        events.toList() shouldBe expected.getValue("events").jsonArray.map { progressOf(it.jsonObject) }
        requested.toList() shouldBe expected.getValue("requests").jsonArray.map { it.jsonPrimitive.content }
    }

    @Test
    fun `typed resolveBookFile returns the entry`() = runBlocking<Unit> {
        val plugin = loadExample("plugin-resolve.js", "example-resolve", "http-resolve.json")
        val candidate = plugin.bookFiles("novel/short-tale")[1]
        val resolved = plugin.resolveBookFile(candidate, "novel/short-tale")
        resolved.url shouldBe "https://example.test/get?id=123&token=q7Lm2x"
        resolved.headers shouldBe mapOf("referer" to "https://example.test/book/123")
    }

    @Test
    fun `a plugin without getBookFiles says so and does not advertise it`() {
        val expected = NovelTestSupport.readJson("expected-bookfiles.json").getValue("withoutBookFiles").jsonObject
        val plugin = loadExample(expected.getValue("plugin").jsonPrimitive.content, "example-novels")

        plugin.description.bookFiles shouldBe false
        invoke(plugin, "getBookFiles", expected.getValue("args").jsonArray) shouldBe expected.getValue("expected")
    }

    @Test
    fun `book files decode into typed entries`() = runBlocking<Unit> {
        val plugin = loadExample("plugin-bookfiles.js", "example-bookfiles")

        plugin.description.bookFiles shouldBe true
        val files = plugin.bookFiles("novel/short-tale")
        files.first().format shouldBe "epub"
        files.first().size shouldBe 48213L
        files.first().headers shouldBe mapOf("x-token" to "t-123", "accept" to "application/epub+zip")
        files.size shouldBe 10
        plugin.bookFiles("novel/many-volumes").size shouldBe 20
    }

    @Test
    fun `typed calls decode the recorded results`() = runBlocking<Unit> {
        val plugin = loadExample("plugin.js", "example-novels")

        plugin.popularNovels(1).map { it.name } shouldContainExactly
            listOf("The Silver Moon", "A Short Tale", "Iron Garden")
        plugin.popularNovels(1, showLatest = true).map { it.path } shouldContainExactly
            listOf("novel/short-tale", "novel/iron-garden")
        val filters = JsonObject(
            mapOf(
                "genre" to JsonObject(mapOf("type" to JsonPrimitive("Picker"), "value" to JsonPrimitive("fantasy"))),
                "completedOnly" to JsonPrimitive(true),
                "tags" to JsonObject(
                    mapOf(
                        "type" to JsonPrimitive("XCheckbox"),
                        "value" to JsonObject(mapOf("include" to JsonArray(listOf(JsonPrimitive("magic"))))),
                    ),
                ),
            ),
        )
        plugin.popularNovels(1, filters = filters).map { it.name } shouldContainExactly listOf("A Short Tale")
        plugin.searchNovels("moon", 1).map { it.name } shouldContainExactly listOf("The Silver Moon")

        val novel = plugin.parseNovel("novel/short-tale")
        novel.name shouldBe "A Short Tale"
        novel.genres shouldBe "Fantasy,Magic"
        novel.status shouldBe "Completed"
        novel.chapters!!.first().name shouldBe "Chapter 1: The Lamp"
        plugin.parseChapter("chapter/short-tale/1") shouldBe
            "<p>The lamp was lit at dusk.</p><p>Nobody asked who lit it.</p>"
        plugin.resolveUrl("chapter/short-tale/1") shouldBe "https://novels.example/chapter/short-tale/1"
        plugin.filterSuggestions("author", "ad").map { it.label } shouldContainExactly
            listOf("Ada Example", "Adrian Sample")
        plugin.sourceId shouldBe NovelIds.lnReaderSourceId("example-novels")
        misses.shouldBeEmpty()
    }

    @Test
    fun `paged plugins list the other pages with parsePage`() = runBlocking<Unit> {
        val plugin = loadExample("plugin-paged.js", "example-paged")

        val first = plugin.parseNovel("novel/silver-moon")
        first.totalPages shouldBe 3
        plugin.parsePage("novel/silver-moon", "3").chapters.map { it.name } shouldContainExactly listOf("Chapter 5")
    }

    @Test
    fun `failures map to the host contract's kinds`() {
        val plugin = loadExample("plugin.js", "example-novels")

        shouldThrow<NovelRuntimeException.Http> { runBlocking { plugin.parseNovel("novel/gone") } }
            .message shouldContain "404"
        shouldThrow<NovelRuntimeException.Challenge> { runBlocking { plugin.parseNovel("novel/blocked") } }
            .url shouldBe "https://novels.example/novel/blocked"
        // Cloudflare's refusal page is no check: blocked, and a plain 403 stays http.
        shouldThrow<NovelRuntimeException.Blocked> { runBlocking { plugin.parseNovel("novel/refused") } }
            .url shouldBe "https://novels.example/novel/refused"
        shouldThrow<NovelRuntimeException.Http> { runBlocking { plugin.parseNovel("novel/forbidden") } }
        shouldThrow<NovelRuntimeException.Http> { runBlocking { plugin.parseNovel("novel/unrecorded") } }
        misses shouldContainExactly listOf("GET https://novels.example/novel/unrecorded")
    }

    @Test
    fun `a plugin needing an unknown module does not load`() {
        val source = File(NovelTestSupport.exampleDir, "plugin-missing-module.js").readText()

        shouldThrow<NovelRuntimeException.Load> { load(source, "needs-module") }.message shouldContain
            "@libs/protoFetch"
    }

    @Test
    fun `a lazy missing module fails the call, not the load`() {
        val plugin = loadExample("plugin-lazy-missing-module.js", "lazy")

        shouldThrow<NovelRuntimeException.MissingModule> { runBlocking { plugin.parseChapter("chapter/x/1") } }
            .message shouldContain "@libs/webviewFetch"
    }

    @Test
    fun `a call that outlives the limit times out`() {
        val source = """exports.default = { id: "slow", name: "Slow", site: "https://novels.example", version: "1",
            popularNovels: () => new Promise(() => {}), searchNovels: async () => [], parseNovel: async () => ({}),
            parseChapter: async () => "" };"""
        val plugin = runBlocking {
            NovelPlugin.load(
                NovelTestSupport.scripts,
                source,
                "slow",
                InMemoryNovelPluginStorage(),
                NovelTestSupport.environment(client(), logs).let {
                    NovelHostEnvironment(it.client, it.scope, callTimeoutMs = 300, log = it.log)
                },
            )
        }.also { opened += it }

        val error = shouldThrow<NovelRuntimeException.Timeout> { runBlocking { plugin.popularNovels(1) } }
        error.method shouldBe "popularNovels"
    }

    @Test
    fun `timers, storage and log reach the host`() {
        val storage = InMemoryNovelPluginStorage()
        val source = """exports.default = { id: "host", name: "Host", site: "https://novels.example", version: "1",
            popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}),
            parseChapter: async () => {
              const { storage } = require("@libs/storage");
              storage.set("visits", 2);
              console.log("hello", 1);
              await new Promise((resolve) => setTimeout(resolve, 20));
              return String(storage.get("visits")) + "/" + JSON.stringify(storage.getAllKeys());
            } };"""
        val plugin = load(source, "host", storage)

        runBlocking { plugin.parseChapter("x") } shouldBe "2/[\"visits\"]"
        storage.keys() shouldBe listOf("visits")
        storage.get("visits")!! shouldContain "\"value\":2"
        logs.any { it.contains("hello 1") } shouldBe true
    }

    @Test
    fun `plugin settings read as declared defaults unless saved, each case seeding its own storage`() {
        val expected = NovelTestSupport.readJson("expected-settings.json")
        val describe = expected.getValue("describe")

        expected.getValue("cases").jsonArray.map { it.jsonObject }.forEach { case ->
            val storage = InMemoryNovelPluginStorage()
            case.getValue("storage").jsonObject.forEach { (key, value) ->
                storage.set(key, value.jsonPrimitive.content)
            }
            val plugin = load(
                File(NovelTestSupport.exampleDir, expected.getValue("plugin").jsonPrimitive.content).readText(),
                describe.jsonObject.getValue("id").jsonPrimitive.content,
                storage,
            )
            plugin.description shouldBe
                novelJson.decodeFromJsonElement(NovelPluginDescription.serializer(), describe)
            val result = invoke(plugin, case.getValue("method").jsonPrimitive.content, case.getValue("args").jsonArray)
            if (result != case.getValue("expected")) {
                error("${case.getValue("name")}\n  expected ${case.getValue("expected")}\n  got      $result")
            }
        }
    }

    @Test
    fun `two plugins may use the same storage key without seeing each other`() = runBlocking<Unit> {
        val sourceOf = { id: String ->
            """exports.default = { id: "$id", name: "$id", site: "https://novels.example", version: "1",
            popularNovels: async () => [], searchNovels: async () => [], parseNovel: async () => ({}),
            parseChapter: async (path) => {
              const { storage } = require("@libs/storage");
              if (path === "set") storage.set("theme", "$id");
              return String(storage.get("theme"));
            } };"""
        }
        val storageA = InMemoryNovelPluginStorage()
        val storageB = InMemoryNovelPluginStorage()
        val a = load(sourceOf("a"), "a", storageA)
        val b = load(sourceOf("b"), "b", storageB)

        a.parseChapter("set") shouldBe "a"
        b.parseChapter("get") shouldBe "undefined"
        b.parseChapter("set") shouldBe "b"
        a.parseChapter("get") shouldBe "a"
        storageA.get("theme")!! shouldContain "\"value\":\"a\""
        storageB.get("theme")!! shouldContain "\"value\":\"b\""
    }

    @Test
    fun `plugins have separate contexts`() {
        val a = loadExample("plugin.js", "example-novels")
        val b = loadExample("plugin-paged.js", "example-paged")

        runBlocking {
            a.popularNovels(1).size shouldBe 3
            b.parseNovel("novel/silver-moon").totalPages shouldBe 3
            a.parseNovel("novel/short-tale").name shouldBe "A Short Tale"
        }
    }
}
