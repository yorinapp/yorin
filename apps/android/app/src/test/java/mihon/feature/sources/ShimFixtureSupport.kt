package mihon.feature.sources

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
import okio.Buffer
import java.io.File
import java.nio.file.Files
import java.util.Locale

/**
 * What `contracts/source-shims/test/run.mjs` does for a case, for the step-3 formats' tests: the routes (with
 * `requestBody`), the request log with `logHeaders`, and the comparison (numbers as numbers, `error.contains`).
 */
internal object ShimFixtureSupport {

    val fixtures = File(System.getProperty("yorin.sourcesFixtures")!!)
    val shims = File(System.getProperty("yorin.sourceShims")!!)
    val novelDist = File(System.getProperty("novel.runtime.dist")!!)

    fun read(file: File) = file.readText()
    fun json(file: File) = Json.parseToJsonElement(read(file)).jsonObject
    fun literal(text: String) = Json.encodeToString(String.serializer(), text)

    private fun sameUrl(a: String, b: String) =
        a == b || runCatching { a.toHttpUrl() == b.toHttpUrl() }.getOrDefault(false)

    private fun findRoute(spec: JsonObject, method: String, url: String, body: String?): JsonObject? =
        (spec["routes"] as? JsonArray).orEmpty().map { it.jsonObject }.firstOrNull { r ->
            val wanted = r["url"]!!.jsonPrimitive.content
            val verb = r["method"]?.jsonPrimitive?.content
            val bodyRule = r["requestBody"]?.jsonPrimitive?.content
            (if (r["match"]?.jsonPrimitive?.content == "prefix") url.startsWith(wanted) else sameUrl(url, wanted)) &&
                (verb == null || verb == method) && (bodyRule == null || bodyRule == body)
        }

    fun interceptor(spec: JsonObject, dir: File, requested: MutableList<String>) = Interceptor { chain ->
        val request = chain.request()
        val url = request.url.toString().substringBefore('#')
        val body = request.body?.let { b -> Buffer().also { b.writeTo(it) }.readUtf8() }
        var line = "${request.method} $url"
        (spec["logHeaders"] as? JsonArray).orEmpty().forEach { name ->
            val header = name.jsonPrimitive.content
            request.header(header)?.let { line += " $header=$it" }
        }
        if (!body.isNullOrEmpty()) line += " body=$body"
        synchronized(requested) { requested += line }
        val route = findRoute(spec, request.method, url, body)
        val status = route?.get("status")?.jsonPrimitive?.content?.toInt() ?: if (route == null) 404 else 200
        // File bodies go out byte for byte: a fixture can be binary (an encrypted answer).
        val bytes = when {
            route == null -> "not found".toByteArray()
            route["file"] != null -> File(dir, route["file"]!!.jsonPrimitive.content).readBytes()
            else -> route["body"].let { b ->
                if (b is JsonPrimitive && b.isString) b.content else (b ?: JsonPrimitive("")).toString()
            }.toByteArray()
        }
        val builder = Response.Builder().request(request).protocol(Protocol.HTTP_1_1).code(status)
            .message(if (status == 200) "OK" else "Status $status")
        (route?.get("headers") as? JsonObject)?.forEach { (k, v) -> builder.addHeader(k, v.jsonPrimitive.content) }
        builder.body(bytes.toResponseBody("text/html; charset=utf-8".toMediaType())).build()
    }

    /** Deep equality where numbers compare as numbers (`1` equals `1.0`). */
    fun same(a: JsonElement?, b: JsonElement?): Boolean = when {
        a is JsonObject && b is JsonObject -> a.keys == b.keys && a.keys.all { same(a[it], b[it]) }
        a is JsonArray && b is JsonArray -> a.size == b.size && a.indices.all { same(a[it], b[it]) }
        a is JsonPrimitive && b is JsonPrimitive && !a.isString && !b.isString -> {
            val x = a.doubleOrNull
            val y = b.doubleOrNull
            if (x != null &&
                y != null
            ) {
                x == y
            } else {
                a.booleanOrNull == b.booleanOrNull && a.contentOrNull == b.contentOrNull
            }
        }
        a is JsonNull && b is JsonNull -> true
        else -> a == b
    }

    /** What `run.mjs`'s `check` does with one case's outcome. */
    fun check(name: String, expect: JsonObject, error: String?, value: JsonElement?, failures: MutableList<String>) {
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

    fun checkRequests(name: String, expect: JsonObject, requested: List<String>, failures: MutableList<String>) {
        val wanted = (expect["requests"] as? JsonArray)?.map { it.jsonPrimitive.content } ?: return
        if (wanted != requested) failures += "$name: requests differ, expected $wanted, actual $requested"
    }

    /** The entry JSON the host hands `load` for [format], from the repository file the Add sheet read. */
    fun entry(format: String, src: JsonObject, dir: File): JsonObject {
        fun s(key: String) = src[key]?.jsonPrimitive?.content
        return when (format) {
            "paperback" -> {
                val repo = json(File(dir, s("versioning")!!))
                JsonObject(
                    mapOf(
                        "source" to
                            repo["sources"]!!.jsonArray.first {
                                it.jsonObject["id"]!!.jsonPrimitive.content == s("id")
                            },
                        "builtWith" to repo["builtWith"]!!,
                        "repoUrl" to JsonPrimitive(s("repoUrl")),
                    ),
                )
            }
            "mana" -> {
                val repo = json(File(dir, s("list")!!))
                JsonObject(
                    mapOf(
                        "source" to
                            repo["sources"]!!.jsonArray.first {
                                it.jsonObject["id"]!!.jsonPrimitive.content == s("id")
                            },
                        "repoUrl" to JsonPrimitive(s("repoUrl")),
                    ),
                )
            }
            "suwatte" -> {
                val list = json(File(dir, s("list")!!))
                JsonObject(
                    mapOf(
                        // A catalog bundle describes itself, so it has no row in the list.
                        "runner" to (
                            list["runners"]!!.jsonArray.firstOrNull {
                                it.jsonObject["id"]!!.jsonPrimitive.content == s("id")
                            } ?: JsonNull
                            ),
                        "listUrl" to JsonPrimitive(s("repoUrl")),
                    ),
                )
            }
            else -> JsonObject(
                buildMap {
                    put("manifest", json(File(dir, s("manifest")!!)))
                    put("manifestUrl", JsonPrimitive(s("manifestUrl")))
                    if (src["transpiled"]?.jsonPrimitive?.booleanOrNull == true) put("transpiled", JsonPrimitive(true))
                },
            )
        }
    }

    /** Points quickjs-kt at its desktop library from quickjs-kt-jvm, since the app only ships the Android one. */
    object QuickJsJvm {
        val ready by lazy {
            val os = System.getProperty("os.name").lowercase(Locale.ROOT)
            val arch = if (System.getProperty("os.arch") in setOf("aarch64", "arm64")) "aarch64" else "x64"
            val (platform, file) = when {
                "mac" in os -> "macos" to "libquickjs.dylib"
                "windows" in os -> "windows" to "libquickjs.dll"
                else -> "linux" to "libquickjs.so"
            }
            val directory = Files.createTempDirectory("quickjs").toFile().apply { deleteOnExit() }
            val library = File(directory, file).apply { deleteOnExit() }
            ShimFixtureSupport::class.java.classLoader!!.getResourceAsStream("jni/${platform}_$arch/$file")!!
                .use { input -> library.outputStream().use { input.copyTo(it) } }
            System.setProperty("com.dokar.quickjs.library.path", directory.absolutePath)
            System.setProperty("com.dokar.quickjs.library.name", file)
        }
    }
}
