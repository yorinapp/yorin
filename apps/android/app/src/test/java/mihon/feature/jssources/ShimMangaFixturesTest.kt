package mihon.feature.jssources

import io.kotest.assertions.withClue
import io.kotest.matchers.shouldBe
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.runtime.MediaSecretCipher
import mihon.feature.media.runtime.MediaShims
import mihon.feature.sources.ShimFixtureSupport
import mihon.feature.sources.ShimFixtureSupport.check
import mihon.feature.sources.ShimFixtureSupport.checkRequests
import mihon.feature.sources.ShimFixtureSupport.read
import okhttp3.OkHttpClient
import org.junit.jupiter.api.Test
import java.io.File
import java.util.Base64

/**
 * `contracts/fixtures/sources/{paperback,mana,suwatte,seanime}/cases.json` (the manga context) in the app's real
 * QuickJS host, with the semantics of `contracts/source-shims/test/run.mjs`: a fresh runtime per case, HTTP answered
 * only from the case file's routes, a fake WebView that runs the poll script until it answers, state in a store that
 * encrypts the secure prefixes.
 */
class ShimMangaFixturesTest {

    private class MemoryStore : JsPreferenceStore {
        private val values = mutableMapOf<String, Any?>()
        override fun get(key: String) = values[key]
        override fun set(key: String, value: Any?) {
            if (value == null) values.remove(key) else values[key] = value
        }
        fun raw(key: String) = values[key]
    }

    private object ReversingCipher : MediaSecretCipher {
        override fun encrypt(plain: String) = Base64.getEncoder().encodeToString(plain.reversed().toByteArray())
        override fun decrypt(encrypted: String) = String(Base64.getDecoder().decode(encrypted)).reversed()
    }

    /** A page that "loads": the poll script runs in its own runtime until it answers, as `run.mjs`'s fake does. */
    private class FakeWebView(private val requested: MutableList<String>) : JsWebViewRunner {
        override suspend fun run(request: JsWebViewRequest): JsWebViewResult {
            synchronized(requested) {
                requested +=
                    "WEBVIEW ${request.url}${if (request.html != null) " (html)" else ""}"
            }
            val page = JsNative.create()
            try {
                page.evaluate<Any?>("var window = this; var self = this;", "page.js", false)
                repeat(21) {
                    val result = request.pollScript?.let { page.evaluate<Any?>(it, "poll.js", false) } as? String
                    if (!result.isNullOrEmpty()) {
                        return JsWebViewResult(emptyList(), result, request.html.orEmpty(), request.url, false)
                    }
                    delay(2)
                }
                return JsWebViewResult(emptyList(), null, "", request.url, true)
            } finally {
                JsNative.close(page)
            }
        }
    }

    private fun scripts(spec: JsonObject): List<Pair<String, String>> {
        val shims = ShimFixtureSupport.shims
        return listOf(
            "prelude.js" to read(File(ShimFixtureSupport.novelDist, "prelude.js")),
            "vendor.js" to read(File(ShimFixtureSupport.novelDist, "vendor.js")),
            "shim-base.js" to read(File(shims, "common/shim-base.js")),
            "manga-base.js" to read(File(shims, "common/manga-base.js")),
            spec["shim"]!!.jsonPrimitive.content.substringAfterLast('/') to
                read(File(shims, spec["shim"]!!.jsonPrimitive.content)),
        )
    }

    private fun runFormat(format: String): Int = runBlocking {
        ShimFixtureSupport.QuickJsJvm.ready
        val dir = File(ShimFixtureSupport.fixtures, format)
        val spec = ShimFixtureSupport.json(File(dir, "cases.json"))
        val cases = spec["cases"]!!.jsonArray.map { it.jsonObject }
            .filter { (it["context"]?.jsonPrimitive?.content ?: "manga") == "manga" }
        cases.isNotEmpty() shouldBe true
        val failures = mutableListOf<String>()
        for (case in cases) {
            val name = "$format: ${case["name"]!!.jsonPrimitive.content}"
            val requested = mutableListOf<String>()
            val store = MemoryStore()
            val secure = ShimSecureStore(store, ReversingCipher)
            (case["prefs"] as? JsonObject)?.forEach { (key, value) -> secure.set(key, value.toString()) }
            val environment = JsEnvironment(
                client = OkHttpClient.Builder().addInterceptor(
                    ShimFixtureSupport.interceptor(spec, dir, requested),
                ).build(),
                preferences = { secure },
                scope = CoroutineScope(SupervisorJob() + Dispatchers.IO),
                acceptLanguage = "en-US,en;q=0.9",
                webView = FakeWebView(requested),
                rateLimitsEnabled = false,
            )
            val src = spec["sources"]!!.jsonObject[case["source"]!!.jsonPrimitive.content]!!.jsonObject
            val code = src["code"]?.jsonPrimitive?.content?.let { read(File(dir, it)) } ?: ""
            val entry = ShimFixtureSupport.entry(format, src, dir)
            // A Seanime TypeScript extension also gets ts-strip.js, as JsExtensionManager.shimScripts loads it
            val tsStrip = if (format == "seanime" && MediaShims.seanimeIsTypeScript(entry.toString())) {
                listOf("ts-strip.js" to read(File(ShimFixtureSupport.shims, "seanime/ts-strip.js")))
            } else {
                emptyList()
            }
            val load =
                JsShimLoad(scripts(spec) + tsStrip, spec["loader"]!!.jsonPrimitive.content, entry.toString(), code)
            var error: String? = null
            var value: JsonElement? = null
            var runtime: JsExtensionRuntime? = null
            try {
                runtime = JsExtensionRuntime.loadShim(load, "$format.test", environment)
                val call = case["call"]!!.jsonPrimitive.content
                when (call) {
                    "load" -> value = kotlinx.serialization.json.JsonPrimitive(true)
                    "describe" -> value = Json.parseToJsonElement(runtime.describeText(0))
                    else -> {
                        for (pre in (case["before"] as? JsonArray).orEmpty()) {
                            val p = pre.jsonObject
                            val failed = try {
                                runtime.invoke(
                                    0,
                                    p["call"]!!.jsonPrimitive.content,
                                    p["args"]?.jsonArray ?: JsonArray(emptyList()),
                                )
                                false
                            } catch (e: Exception) {
                                true
                            }
                            if (p["expectError"]?.jsonPrimitive?.booleanOrNull == true && !failed) {
                                error = "before ${p["call"]} should have failed"
                            }
                        }
                        if (error == null) {
                            value = Json.parseToJsonElement(
                                runtime.invoke(0, call, case["args"]?.jsonArray ?: JsonArray(emptyList())),
                            )
                        }
                    }
                }
            } catch (e: Exception) {
                error = e.message ?: e.toString()
            } finally {
                runtime?.close()
            }
            check(name, case["expect"]!!.jsonObject, error, value, failures)
            checkRequests(name, case["expect"]!!.jsonObject, requested, failures)
        }
        withClue(failures.joinToString("\n")) { failures.size shouldBe 0 }
        cases.size
    }

    @Test
    fun `paperback cases run in the manga context`() {
        runFormat("paperback") shouldBe 36
    }

    @Test
    fun `mana cases run in the manga context`() {
        runFormat("mana") shouldBe 20
    }

    @Test
    fun `suwatte cases run in the manga context`() {
        runFormat("suwatte") shouldBe 22
    }

    @Test
    fun `seanime manga cases run in the manga context`() {
        runFormat("seanime") shouldBe 14
    }

    @Test
    fun `secure state is encrypted at rest and only the secure prefixes`() {
        val inner = MemoryStore()
        val secure = ShimSecureStore(inner, ReversingCipher)
        secure.set("shim.manasecure.token", "\"k\"")
        secure.set("shim.mana.quality", "\"sd\"")
        (inner.raw("shim.manasecure.token") == "\"k\"") shouldBe false
        secure.get("shim.manasecure.token") shouldBe "\"k\""
        inner.raw("shim.mana.quality") shouldBe "\"sd\""
        secure.get("shim.mana.quality") shouldBe "\"sd\""
        inner.set("shim.pbsecure.bad", "not encrypted")
        secure.get("shim.pbsecure.bad") shouldBe null
    }
}
