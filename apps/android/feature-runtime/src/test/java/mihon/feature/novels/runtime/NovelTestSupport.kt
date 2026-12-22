package mihon.feature.novels.runtime

import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import mihon.feature.media.runtime.MediaTestSupport
import okhttp3.Interceptor
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import okio.Buffer
import java.io.File
import java.io.IOException

/** The shared fixtures (`contracts/fixtures/novels/plugins/example`) replayed as a fixture transport. */
internal object NovelTestSupport {

    private val repoRoot: File = generateSequence(File(System.getProperty("user.dir")).absoluteFile) { it.parentFile }
        .first { File(it, "contracts/fixtures/novels").isDirectory }

    val exampleDir = File(repoRoot, "contracts/fixtures/novels/plugins/example")

    val scripts: NovelScripts by lazy { NovelScripts.fromDirectory(File(System.getProperty("novel.runtime.assets"))) }

    fun readJson(name: String): JsonObject =
        novelJson.parseToJsonElement(File(exampleDir, name).readText()).jsonObject

    /**
     * Answers from [file]; anything else fails like a network error, and is listed in [misses]. A repeated request
     * gets its matching recordings in turn, the last one repeating.
     */
    fun replay(misses: MutableList<String>, file: String = "http.json"): Interceptor {
        val used = mutableMapOf<String, Int>()
        val recordings = readJson(file).getValue("recordings").jsonArray.map { it.jsonObject }
        return Interceptor { chain ->
            val request = chain.request()
            val body = request.body?.let { Buffer().also { buffer -> it.writeTo(buffer) }.readUtf8() }
            val matches = recordings.filter {
                it.getValue("method").jsonPrimitive.content == request.method &&
                    it.getValue("url").jsonPrimitive.content == request.url.toString() &&
                    (it["body"] == null || it.getValue("body").jsonPrimitive.content == body)
            }
            val hit = synchronized(used) {
                val key = "${request.method} ${request.url} $body"
                val turn = used.merge(key, 1, Int::plus)!! - 1
                matches.getOrNull(minOf(turn, matches.size - 1))
            }
            if (hit == null) {
                synchronized(misses) { misses += "${request.method} ${request.url}" + (body?.let { " $it" } ?: "") }
                throw IOException("no recording for ${request.method} ${request.url}")
            }
            val bytes = hit["bodyFile"]?.let { File(exampleDir, it.jsonPrimitive.content).readBytes() } ?: ByteArray(0)
            val type = (hit["headers"] as? JsonObject)?.get("content-type")?.jsonPrimitive?.content ?: "text/html"
            Response.Builder()
                .request(request)
                .protocol(Protocol.HTTP_1_1)
                .code(hit.getValue("status").jsonPrimitive.content.toInt())
                .message("recorded")
                .header("Content-Type", type)
                .body(bytes.toResponseBody(type.toMediaType()))
                .build()
        }
    }

    fun environment(client: OkHttpClient, log: MutableList<String>? = null): NovelHostEnvironment {
        MediaTestSupport.quickJsReady
        return NovelHostEnvironment(
            client = client,
            scope = CoroutineScope(SupervisorJob() + Dispatchers.Default),
            callTimeoutMs = 20_000,
            log = { level, message -> log?.let { synchronized(it) { it += "$level: $message" } } },
        )
    }

    fun calls(expected: JsonObject): JsonArray = expected.getValue("calls").jsonArray
}
