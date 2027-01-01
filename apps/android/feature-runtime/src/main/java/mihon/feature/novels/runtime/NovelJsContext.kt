package mihon.feature.novels.runtime

import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.QuickJsException
import com.dokar.quickjs.binding.define
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Job
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.asCoroutineDispatcher
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import kotlinx.serialization.builtins.serializer
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import mihon.feature.jssources.JsNative
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.OkHttpClient
import java.io.Closeable
import java.util.concurrent.ConcurrentHashMap
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicInteger

/** What a plugin context needs from the app. Tests pass a client that answers from fixtures. */
class NovelHostEnvironment(
    /** The app's client without its Cloudflare solver; its cookie jar is the one the WebView shares. */
    val client: OkHttpClient,
    val scope: CoroutineScope,
    /** The longest a single plugin call may take, all of its requests included (as on iOS). */
    val callTimeoutMs: Long = 60_000,
    val log: (level: String, message: String) -> Unit = { _, _ -> },
    /** Browser mode (sites whose check is tied to the browser); null where there is no web view. */
    val browser: NovelBrowser? = null,
)

/**
 * One plugin's QuickJS context on its own thread: `__novelHost`, then `prelude.js`, `vendor.js` and `runtime.js`, then
 * `__novelRuntime.load` (shared/novel-runtime/README.md, Host contract).
 *
 * QuickJS can't hold Kotlin functions, so a small shim builds `__novelHost` on `__nnative` bindings and keeps the
 * callbacks until Kotlin delivers their results. Nothing waits on the network while holding the context.
 */
internal class NovelJsContext private constructor(
    val pluginId: String,
    private val environment: NovelHostEnvironment,
    private val storage: NovelPluginStorage,
) : Closeable {

    private val executor = Executors.newSingleThreadExecutor { task ->
        Thread(task, "novel-plugin-$pluginId").apply { isDaemon = true }
    }
    private val quickJs: QuickJs = JsNative.create(executor.asCoroutineDispatcher())
    private val http = NovelBridgeHttp(environment.client)
    private val lock = Any()
    private val calls = HashMap<Int, CompletableDeferred<String>>()
    private val results = ConcurrentHashMap<Int, String>()
    private val timers = ConcurrentHashMap<Int, Job>()
    private val nextId = AtomicInteger(1)

    /** Hosts whose challenge the user passed in the WebView → that WebView's User-Agent. */
    private val passedChallenges = ConcurrentHashMap<String, String>()

    /** Hosts this plugin asked for, for the "Load through browser" switches. */
    private val requestedHosts = ConcurrentHashMap.newKeySet<String>()

    @Volatile
    private var closed = false

    /** Where the running `resolveBookFile` call's progress goes (the runtime has one such call at a time). */
    @Volatile
    private var progressSink: ((NovelResolveProgress) -> Unit)? = null

    private suspend fun start(scripts: NovelScripts, source: String, shim: NovelShimLoad?) {
        quickJs.define("__nnative") {
            function("http") { args -> startHttp(args.int(0), args.string(1)) }
            function("take") { args -> results.remove(args.int(0)) ?: errorJson("No result") }
            function("setTimer") { args -> startTimer(args.int(0), (args[1] as Number).toLong()) }
            function("clearTimer") { args -> timers.remove(args.int(0))?.cancel() }
            function("storageGet") { args -> storage.get(args.string(0)) }
            function("storageSet") { args -> storage.set(args.string(0), args.string(1)) }
            function("storageKeys") { storage.keys() }
            function("storageClear") { storage.clear() }
            function("progress") { args -> reportProgress(args.string(0)) }
            function("log") { args -> environment.log(args.string(0), "[novel.$pluginId] ${args.string(1)}") }
            function("complete") { args -> complete(args.int(0), args.string(1)) }
        }
        evaluate(scripts.prelude, "prelude.js")
        evaluate(SHIM, "novel-host.js")
        evaluate(scripts.vendor, "vendor.js")
        evaluate(scripts.runtime, "runtime.js")
        val loaded = when (shim) {
            null -> evaluate("__novelRuntime.load(${literal(source)}, ${literal(pluginId)})", "load.js")
            is IReaderLoad -> {
                // IReader JS: the shim runs the shared runtime and the source, then loads the plugin it made
                evaluate(shim.shim, "ireader-shim.js")
                evaluate(
                    "__ireaderShim.load(${literal(
                        shim.entry,
                    )}, ${literal(shim.runtime.orEmpty())}, ${literal(source)})",
                    "load.js",
                )
            }
            is ManaLoad -> {
                // A Mana book source: the shim loads it into the runtime as a plugin
                evaluate(shim.shimBase, "shim-base.js")
                evaluate(shim.shim, "mana-shim.js")
                evaluate("__manaShim.loadNovel(${literal(shim.entry)}, ${literal(source)})", "load.js")
            }
        } as? String ?: throw NovelRuntimeException.Load("load() returned nothing")
        NovelReply.error(loaded)?.let { throw NovelRuntimeException.Load(it.message ?: "$pluginId did not load") }
    }

    /** `__novelRuntime.describe()` as JSON. */
    suspend fun describe(): String = evaluate("__novelRuntime.describe()") as? String
        ?: throw NovelRuntimeException.Load("describe() returned nothing")

    /** The WebView's [userAgent] goes with later requests to [host]; its cookies are already in the shared jar. */
    fun challengePassed(host: String, userAgent: String?) {
        environment.browser?.policy?.challengePassed(host)
        if (userAgent.isNullOrBlank()) {
            passedChallenges.remove(host.lowercase())
        } else {
            passedChallenges[host.lowercase()] =
                userAgent
        }
    }

    /** The hosts this plugin has requested so far. */
    fun requestedHosts(): Set<String> = requestedHosts.toSet()

    /**
     * `__novelRuntime.invoke(method, args)`: the reply JSON, which may be an `{error}` object. [onProgress] gets the
     * `@libs/progress` updates of a `resolveBookFile` call, and only while that call runs. When the caller is cancelled
     * (or times out) during `resolveBookFile`, `__novelRuntime.cancel()` stops the call's timers and ignores what it
     * would still report.
     */
    suspend fun invoke(
        method: String,
        argumentsJson: String,
        onProgress: ((NovelResolveProgress) -> Unit)? = null,
    ): String {
        val id = nextId.getAndIncrement()
        val deferred = CompletableDeferred<String>()
        synchronized(lock) { calls[id] = deferred }
        val resolving = method == RESOLVE_METHOD
        if (resolving) progressSink = onProgress
        try {
            try {
                evaluate("__novelShim.invoke($id, ${literal(method)}, ${literal(argumentsJson)})")
            } catch (e: QuickJsException) {
                complete(id, errorJson(e.message ?: e.toString()))
            }
            return deferred.await()
        } catch (e: CancellationException) {
            if (resolving) cancelResolve()
            throw e
        } finally {
            if (resolving) progressSink = null
            synchronized(lock) { calls.remove(id) }
        }
    }

    /** Tells the runtime the running `resolveBookFile` is abandoned; never throws. */
    private suspend fun cancelResolve() {
        progressSink = null
        if (closed) return
        withContext(NonCancellable) {
            try {
                evaluate("__novelRuntime.cancel()")
            } catch (e: QuickJsException) {
                environment.log("warn", "[novel.$pluginId] cancel failed: ${e.message}")
            } catch (e: IllegalStateException) {
                // Closed meanwhile
            }
        }
    }

    private fun reportProgress(json: String) {
        val sink = progressSink ?: return
        val update = runCatching { novelJson.decodeFromString(NovelResolveProgress.serializer(), json) }.getOrNull()
            ?: return
        runCatching { sink(update) }
    }

    override fun close() {
        closed = true
        val pending = synchronized(lock) { calls.values.toList().also { calls.clear() } }
        pending.forEach { it.completeExceptionally(CancellationException("$pluginId was unloaded")) }
        timers.values.forEach { it.cancel() }
        timers.clear()
        try {
            JsNative.close(quickJs)
        } finally {
            executor.shutdown()
        }
    }

    private fun complete(id: Int, replyJson: String) {
        synchronized(lock) { calls.remove(id) }?.complete(replyJson)
    }

    private fun startHttp(id: Int, requestJson: String) {
        environment.scope.launch {
            results[id] = try {
                val request = novelJson.decodeFromString(NovelHttpRequest.serializer(), requestJson)
                val response = send(request)
                novelJson.encodeToString(NovelHttpResponse.serializer(), response)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Throwable) {
                errorJson(e.message ?: e::class.simpleName.orEmpty())
            }
            deliver("__novelShim.deliver($id)")
        }
    }

    /** Hosts whose check did not pass by itself lately → when; they go to the visible check at once. */
    private val unpassable = ConcurrentHashMap<String, Long>()

    /**
     * Natively, or through the host's web view when the host is in browser mode (or enters it now). A check answer is
     * first given to the hidden web view to pass by itself; only when it does not does the answer reach the runtime,
     * which reports the challenge for the visible check window.
     */
    private suspend fun send(request: NovelHttpRequest): NovelHttpResponse {
        val browser = environment.browser
        val url = request.url.toHttpUrlOrNull()
        if (browser == null || url == null) return http.send(request) { extraHeaders(it) }
        val host = NovelBrowserPolicy.normalise(url.host)
        requestedHosts += host
        val first = attempt(browser, host, request)
        if (!isCheck(first) || !mayAutoPass(host)) return first
        if (!browser.transport.passesByItself(request.url)) {
            unpassable[host] = System.currentTimeMillis()
            return first
        }
        // The site's own script passed: its cookies are in the shared store, and its User-Agent goes with the retry.
        passedChallenges[host] = browser.transport.userAgent
        browser.policy.challengePassed(host)
        return attempt(browser, host, request)
    }

    private suspend fun attempt(browser: NovelBrowser, host: String, request: NovelHttpRequest): NovelHttpResponse {
        if (browser.policy.useBrowser(host)) return browser.transport.fetch(request, browser.policy.parkUrl(host))
        val response = http.send(request) { extraHeaders(it) }
        // A redirect to another host may be where the solved check shows again.
        val answered = response.url.toHttpUrlOrNull()?.host?.let(NovelBrowserPolicy::normalise)
        val enter = listOfNotNull(host, answered.takeIf { it != host }).any {
            browser.policy.afterReplay(it, response.url, response.status, response.headers, response.bodyBase64)
        }
        return if (enter) browser.transport.fetch(request, browser.policy.parkUrl(host)) else response
    }

    private fun isCheck(response: NovelHttpResponse) = NovelBookFileDownloader.isCheckPage(
        response.status,
        response.headers["cf-mitigated"],
        response.headers["server"],
        response.headers["content-type"],
        NovelBrowserPolicy.sample(response.bodyBase64),
    )

    private fun mayAutoPass(host: String): Boolean {
        val failed = unpassable[host] ?: return true
        return System.currentTimeMillis() - failed > AUTO_PASS_COOLDOWN_MS
    }

    private fun extraHeaders(url: HttpUrl): Map<String, String> {
        val userAgent = passedChallenges[url.host.lowercase()] ?: return emptyMap()
        return mapOf("User-Agent" to userAgent)
    }

    private fun startTimer(id: Int, ms: Long) {
        timers[id] = environment.scope.launch {
            delay(ms.coerceAtLeast(0))
            timers.remove(id)
            deliver("__fireTimer($id)")
        }
    }

    private suspend fun deliver(code: String) {
        if (closed) return
        try {
            evaluate(code)
        } catch (e: QuickJsException) {
            environment.log("error", "[novel.$pluginId] ${e.message}")
        } catch (e: IllegalStateException) {
            // Closed while the result was on its way
        }
    }

    private suspend fun evaluate(code: String, file: String = "call.js"): Any? = quickJs.evaluate<Any?>(
        code,
        file,
        false,
    )

    companion object {
        private const val AUTO_PASS_COOLDOWN_MS = 2 * 60_000L
        private const val RESOLVE_METHOD = "resolveBookFile"

        /** Evaluates the scripts and [source] in a new context; throws [NovelRuntimeException.Load]. */
        suspend fun load(
            scripts: NovelScripts,
            source: String,
            pluginId: String,
            storage: NovelPluginStorage,
            environment: NovelHostEnvironment,
            ireader: NovelShimLoad? = null,
        ): NovelJsContext {
            val context = NovelJsContext(pluginId, environment, storage)
            try {
                context.start(scripts, source, ireader)
            } catch (e: QuickJsException) {
                context.close()
                throw NovelRuntimeException.Load(e.message ?: e.toString(), e)
            } catch (e: Throwable) {
                context.close()
                throw e
            }
            return context
        }

        internal fun errorJson(message: String): String = "{\"error\":${literal(message)}}"

        private fun literal(text: String) = Json.encodeToString(String.serializer(), text)

        private fun Array<Any?>.int(index: Int) = (this[index] as Number).toInt()
        private fun Array<Any?>.string(index: Int) = this[index] as? String ?: this[index].toString()

        /**
         * `__novelHost` on top of `__nnative`, and `__novelShim`, the entry points Kotlin calls. Timers are fired by
         * the global `__fireTimer`, which `runtime.js` defines.
         */
        private val SHIM = """
            (() => {
              "use strict";
              const n = globalThis.__nnative;
              const waiting = new Map();
              let nextRequest = 1;
              globalThis.__novelHost = {
                http(requestJSON, callback) {
                  const id = nextRequest++;
                  waiting.set(id, callback);
                  try {
                    n.http(id, String(requestJSON));
                  } catch (e) {
                    waiting.delete(id);
                    const message = String(e && e.message ? e.message : e);
                    Promise.resolve().then(() => callback({ error: message }));
                  }
                },
                setTimer(id, ms) { n.setTimer(id, Math.max(0, Number(ms) || 0)); },
                clearTimer(id) { n.clearTimer(id); },
                storageGet(key) { return n.storageGet(String(key)); },
                storageSet(key, json) { n.storageSet(String(key), String(json)); },
                storageKeys() { return n.storageKeys(); },
                storageClear() { n.storageClear(); },
                progress(json) { n.progress(String(json)); },
                log(level, message) { n.log(String(level), String(message)); },
              };
              globalThis.__novelShim = Object.freeze({
                deliver(id) {
                  const callback = waiting.get(id);
                  waiting.delete(id);
                  const reply = n.take(id);
                  if (callback) callback(reply);
                },
                invoke(call, method, args) {
                  __novelRuntime.invoke(method, args, (json) => n.complete(call, String(json)));
                },
              });
            })();
        """.trimIndent()
    }
}

/** Reads the `{error}` shapes of the host contract out of a reply. */
internal object NovelReply {
    class Failure(val kind: String?, val message: String?, val url: String? = null)

    /** The reply's top-level error: `{error:{message,kind}}` from the runtime or `{error:"text"}` from the shim. */
    fun error(json: String): Failure? {
        if (!json.startsWith("{")) return null
        val element = runCatching { novelJson.parseToJsonElement(json) }.getOrNull() as? JsonObject
            ?: return null
        return when (val error = element["error"]) {
            null -> null
            is JsonObject -> Failure(
                (error["kind"] as? JsonPrimitive)?.content,
                (error["message"] as? JsonPrimitive)?.content,
                (error["url"] as? JsonPrimitive)?.content,
            )
            is JsonPrimitive -> Failure("plugin", error.content)
            else -> null
        }
    }
}

/**
 * What an IReader JS source loads after the novel runtime (`contracts/source-shims/README.md`, IReader JS): the pinned
 * [shim], the [entry] JSON (`__ireaderShim.parseIndex`'s entry) and the list's `runtime.js` when it has one.
 */
class IReaderLoad(val shim: String, val entry: String, val runtime: String?) : NovelShimLoad

/** A source the novel context loads through a pinned shim after the runtime (IReader JS, Mana book sources). */
sealed interface NovelShimLoad

/**
 * What a Mana book source loads after the novel runtime (`contracts/source-shims/README.md`, Mana): the pinned
 * [shimBase] and [shim], and the [entry] JSON (`{source, repoUrl}`) `__manaShim.loadNovel` takes with the code.
 */
class ManaLoad(val shimBase: String, val shim: String, val entry: String) : NovelShimLoad
