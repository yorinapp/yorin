package yorin.core.translation

import eu.kanade.tachiyomi.network.await
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.Semaphore
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.sync.withPermit
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

/** Why a batch failed; the UI offers the other modes for all of them but [CANCELLED]. */
class TranslationFailure(val kind: Kind, message: String) : Exception(message) {
    enum class Kind { NETWORK, RATE_LIMITED, AUTH, BAD_REPLY, UNSUPPORTED, DEVICE }
}

/** The on-device engine, implemented per platform (ML Kit on Android); one text in, one text out. */
interface DeviceTranslator {
    val engineId: String
    suspend fun translate(texts: List<String>, source: String, target: String): List<String>
}

/** What to translate with. [source] is `auto` for Detect; [key] is never logged or put in a [toString]. */
data class TranslationConfig(
    val mode: String,
    val source: String,
    val target: String,
    val provider: String = "openai",
    val model: String = "",
    val baseUrl: String = "",
    val key: String = "",
    /** On-device AI model id for mode `device`; empty uses the system engine (ML Kit). */
    val deviceModel: String = "",
) {
    override fun toString() = "TranslationConfig($mode, $source -> $target, $provider, $model)"

    /** The `engine` and `model` parts of the cache key. */
    internal fun cacheEngine(device: DeviceTranslator?): Pair<String, String> = when (mode) {
        "online" -> "google" to ""
        "device" -> if (deviceModel.isNotEmpty()) "llama" to deviceModel else (device?.engineId ?: "device") to ""
        else -> {
            val p = TranslationProviders.provider(provider)
            provider to model.ifEmpty { p?.defaultModel.orEmpty() }
        }
    }
}

/**
 * The texts in order; null where nothing came back (a failed batch, or never reached). [failure] is why it stopped.
 * A result with nulls is partial: show it as such.
 */
class TranslationResult(val texts: List<String?>, val failure: TranslationFailure?) {
    val complete: Boolean get() = failure == null && texts.none { it == null }

    /** How many segments from the start are translated without a gap. */
    val prefix: Int get() = texts.indexOfFirst { it == null }.let { if (it < 0) texts.size else it }
}

/**
 * The one translator service: texts in, the same number out, in order. Batches go a few at a time, a failed one is
 * retried once, and anything after a failure stays untranslated (README, "Batches"). Cached results cost nothing.
 */
class TranslationEngine(
    private val client: OkHttpClient,
    private val cache: TranslationDiskCache? = null,
    private val device: DeviceTranslator? = null,
    private val googleUrlTemplate: String = TranslationGoogle.URL_TEMPLATE,
    private val parallel: Int = 3,
    private val local: LocalLlm? = null,
) {
    private val json = Json { ignoreUnknownKeys = true }

    /**
     * Translates [texts] (protected segment texts). [onTranslated] gets each finished batch as soon as it is done,
     * with indices into [texts]; [context] is the text before the first segment, for LLMs.
     */
    suspend fun translate(
        texts: List<String>,
        config: TranslationConfig,
        kind: TranslationContentKind,
        context: List<String> = emptyList(),
        onTranslated: suspend (Map<Int, String>) -> Unit = {},
    ): TranslationResult {
        // A device model that left the catalogue falls back to the system engine.
        val config = if (config.deviceModel.isNotEmpty() && DeviceModels.get(config.deviceModel) == null) {
            config.copy(deviceModel = "")
        } else {
            config
        }
        val out = arrayOfNulls<String>(texts.size)
        val (engine, model) = config.cacheEngine(device)
        val keys = texts.map { TranslationCache.key(it, config.source, config.target, engine, model) }
        val pending = ArrayList<TranslationSegmentText>()
        val hits = HashMap<Int, String>()
        texts.forEachIndexed { i, t ->
            if (TranslationText.trim(t).isEmpty()) {
                out[i] = t
                return@forEachIndexed
            }
            val cached = cache?.get(keys[i])
            if (cached != null) hits[i] = cached else pending += TranslationSegmentText(i + 1, t)
        }
        hits.forEach { (i, v) -> out[i] = v }
        if (hits.isNotEmpty()) onTranslated(hits)
        if (pending.isEmpty()) return TranslationResult(out.toList(), null)

        val options = if (config.mode == "device" && config.deviceModel.isNotEmpty()) {
            TranslationBatchOptions.LOCAL
        } else {
            TranslationBatchOptions.preset(batchPreset(config)) ?: TranslationBatchOptions.LLM
        }
        val batches = TranslationBatching.batch(pending, options)
        val byId = texts.mapIndexed { i, t -> i + 1 to t }.toMap()
        val gate = Semaphore(parallel.coerceAtLeast(1))
        val lock = Mutex()
        var failure: TranslationFailure? = null
        coroutineScope {
            batches.map { batch ->
                async {
                    gate.withPermit {
                        if (lock.withLock { failure } != null) return@withPermit
                        val inputs = batch.ids.map { byId.getValue(it) }
                        val before = batch.contextIds.map { byId.getValue(it) }.ifEmpty {
                            if (batch.ids.first() == 1) context else emptyList()
                        }
                        try {
                            val done = runBatch(inputs, before, config, kind)
                            val fresh = HashMap<Int, String>()
                            val localModel = config.mode == "device" && config.deviceModel.isNotEmpty()
                            batch.ids.forEachIndexed { n, id ->
                                out[id - 1] = done[n]
                                fresh[id - 1] = done[n]
                                // A line the local model could not translate came back as it was: asked again next time.
                                if (!(localModel && done[n] == inputs[n])) cache?.put(keys[id - 1], done[n])
                            }
                            onTranslated(fresh)
                        } catch (e: TranslationFailure) {
                            lock.withLock { if (failure == null) failure = e }
                        }
                    }
                }
            }.awaitAll()
        }
        return TranslationResult(out.toList(), failure)
    }

    private fun batchPreset(c: TranslationConfig): String = when (c.mode) {
        "online" -> "online"
        "device" -> "online"
        else -> TranslationProviders.provider(c.provider)?.batch ?: "llm"
    }

    /** One batch, retried once (README, "Behaviour" 6). */
    private suspend fun runBatch(
        texts: List<String>,
        context: List<String>,
        c: TranslationConfig,
        kind: TranslationContentKind,
    ): List<String> {
        var last: TranslationFailure? = null
        repeat(2) {
            try {
                return attempt(texts, context, c, kind).also { check(it.size == texts.size) }
                    .map { TranslationLanguages.scriptOutput(it, c.target) }
            } catch (e: TranslationFailure) {
                last = e
                if (e.kind == TranslationFailure.Kind.AUTH || e.kind == TranslationFailure.Kind.UNSUPPORTED) throw e
            }
        }
        throw last!!
    }

    private suspend fun attempt(
        texts: List<String>,
        context: List<String>,
        c: TranslationConfig,
        kind: TranslationContentKind,
    ): List<String> = when (c.mode) {
        "online" -> google(texts, c)
        "device" -> if (c.deviceModel.isNotEmpty()) {
            localModel(texts, c)
        } else {
            val d = device ?: throw TranslationFailure(TranslationFailure.Kind.DEVICE, "No on-device engine")
            try {
                d.translate(texts, c.source, c.target)
            } catch (e: CancellationException) {
                throw e
            } catch (e: TranslationFailure) {
                throw e
            } catch (e: Exception) {
                throw TranslationFailure(TranslationFailure.Kind.DEVICE, e.message ?: "On-device translation failed")
            }
        }
        else -> key(texts, context, c, kind)
    }

    /** A local model: one plain request per line (see [TranslationSmall]); a line that still fails stays as it was. */
    private suspend fun localModel(texts: List<String>, c: TranslationConfig): List<String> {
        val model = DeviceModels.get(c.deviceModel)
        val runner = local
        if (model == null || runner == null) {
            throw TranslationFailure(TranslationFailure.Kind.DEVICE, "The on-device model is not available")
        }
        return texts.map { localLine(runner, model, it, c) }
    }

    private suspend fun localLine(runner: LocalLlm, model: DeviceModel, text: String, c: TranslationConfig): String {
        if (!TranslationSmall.needsModel(text)) return text
        var transliterated: String? = null
        for (attempt in 1..2) {
            val turns = TranslationSmall.turns(attempt, c.source, c.target, text, model.noThink)
            val reply = try {
                runner.complete(model, turns, TranslationSmall.maxTokens(text))
            } catch (e: CancellationException) {
                throw e
            } catch (e: TranslationFailure) {
                throw e
            } catch (e: Exception) {
                throw TranslationFailure(TranslationFailure.Kind.DEVICE, e.message ?: "On-device translation failed")
            }.let(LocalLlmPrompt::clean)
            when (val v = TranslationSmall.validate(text, reply, c.source, c.target)) {
                is TranslationSmall.Validation.Ok -> return v.text
                is TranslationSmall.Validation.Rejected ->
                    // A Cyrillic Serbian answer is still a translation: kept as the last resort.
                    if (v.reason == TranslationSmall.Reject.WRONG_SCRIPT && transliterated == null) {
                        val t = TranslationLanguages.scriptOutput(TranslationSmall.cleanLine(reply), c.target)
                        if (TranslationSmall.validate(text, t, c.source, c.target) is TranslationSmall.Validation.Ok) {
                            transliterated = t
                        }
                    }
            }
        }
        return transliterated ?: text
    }

    private suspend fun google(texts: List<String>, c: TranslationConfig): List<String> {
        val sl = TranslationLanguages.googleCode(c.source)
        val tl = TranslationLanguages.googleCode(c.target)
        suspend fun one(batch: List<String>): TranslationGoogleResult {
            val r = TranslationGoogle.request(batch, sl, tl)
            val url = googleUrlTemplate.replace("{sl}", TranslationGoogle.percentEncode(sl))
                .replace("{tl}", TranslationGoogle.percentEncode(tl))
            val body = post(url, mapOf(), r.body.toRequestBody(r.contentType.toMediaType()))
            return TranslationGoogle.parse(body, batch.size)
        }
        return when (val r = one(texts)) {
            is TranslationGoogleResult.Texts -> r.texts
            is TranslationGoogleResult.Failed ->
                if (r.error == "separatorMismatch" && texts.size > 1) {
                    texts.map { t ->
                        (one(listOf(t)) as? TranslationGoogleResult.Texts)?.texts?.singleOrNull()
                            ?: throw TranslationFailure(TranslationFailure.Kind.BAD_REPLY, "Unreadable reply")
                    }
                } else {
                    throw TranslationFailure(TranslationFailure.Kind.BAD_REPLY, r.error)
                }
        }
    }

    private suspend fun key(
        texts: List<String>,
        context: List<String>,
        c: TranslationConfig,
        kind: TranslationContentKind,
    ): List<String> {
        val p = TranslationProviders.provider(c.provider)
            ?: throw TranslationFailure(TranslationFailure.Kind.UNSUPPORTED, "Unknown provider")
        if (p.key == "required" && c.key.isEmpty()) {
            throw TranslationFailure(TranslationFailure.Kind.AUTH, "${p.name} needs an API key")
        }
        if (p.family == "deepl") {
            val req = TranslationProviders.deeplRequest(c.key, texts, c.source, c.target)
                ?: throw TranslationFailure(TranslationFailure.Kind.UNSUPPORTED, "DeepL does not offer this language")
            val extracted = TranslationProviders.extractReply("deepl", send(req))
            val out = (extracted as? TranslationExtracted.Texts)?.texts
            if (out == null || out.size != texts.size) {
                throw TranslationFailure(TranslationFailure.Kind.BAD_REPLY, "DeepL sent an unreadable reply")
            }
            return out
        }
        val system = TranslationLlm.systemPrompt(kind, c.source, c.target)
        val user = TranslationLlm.userMessage(texts, context)
        val req = TranslationProviders.llmRequest(p, c.baseUrl, c.model, c.key, system, user)
            ?: throw TranslationFailure(TranslationFailure.Kind.UNSUPPORTED, "Unsupported provider")
        val text = (TranslationProviders.extractReply(p.family, send(req)) as? TranslationExtracted.Text)?.text
            ?: throw TranslationFailure(TranslationFailure.Kind.BAD_REPLY, "${p.name} sent no text")
        return when (val r = TranslationLlm.parseReply(text, texts.size)) {
            is TranslationReply.Texts -> r.texts
            is TranslationReply.Failed ->
                throw TranslationFailure(TranslationFailure.Kind.BAD_REPLY, "Reply rejected: ${r.error.code}")
        }
    }

    private suspend fun send(r: TranslationHttpRequest) =
        json.parseToJsonElement(
            post(r.url, r.headers, json.encodeToString(JsonObject.serializer(), r.body).toRequestBody(JSON_TYPE)),
        )

    private suspend fun post(
        url: String,
        headers: Map<String, String>,
        body: okhttp3.RequestBody,
    ): String = withContext(Dispatchers.IO) {
        val request = Request.Builder().url(url).post(body).apply {
            headers.forEach { (k, v) -> if (!k.equals("Content-Type", true)) header(k, v) }
        }.build()
        val response = try {
            client.newCall(request).await()
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw TranslationFailure(TranslationFailure.Kind.NETWORK, e.message ?: "No connection")
        }
        response.use {
            val text = it.body.string()
            when {
                it.isSuccessful -> text
                it.code == 429 -> throw TranslationFailure(TranslationFailure.Kind.RATE_LIMITED, "Too many requests")
                it.code == 401 || it.code == 403 ->
                    throw TranslationFailure(TranslationFailure.Kind.AUTH, "The key was refused (${it.code})")
                else -> throw TranslationFailure(TranslationFailure.Kind.NETWORK, errorMessage(text, it.code))
            }
        }
    }

    /** The provider's own message when its error body has one. */
    private fun errorMessage(body: String, code: Int): String = runCatching {
        val root = json.parseToJsonElement(body).jsonObject
        val err = root["error"]
        val msg = when (err) {
            is JsonObject -> err["message"]?.jsonPrimitive?.content
            is JsonArray -> null
            else -> err?.jsonPrimitive?.content
        } ?: root["message"]?.jsonPrimitive?.content
        msg?.take(300)?.let { "$it ($code)" }
    }.getOrNull() ?: "HTTP $code"

    /** The models a provider lists (GET `modelsPath`), for the picker; empty when it has none or fails. */
    suspend fun models(config: TranslationConfig): List<String> {
        val p = TranslationProviders.provider(config.provider) ?: return emptyList()
        val path = p.modelsPath ?: return emptyList()
        return withContext(Dispatchers.IO) {
            val b = TranslationProviders.baseUrl(p, config.baseUrl)
            val rb = Request.Builder().url("$b$path")
            when (p.family) {
                "anthropic-messages" -> rb.header("x-api-key", config.key).header("anthropic-version", "2023-06-01")
                "gemini" -> rb.header("x-goog-api-key", config.key)
                else -> if (config.key.isNotEmpty()) rb.header("Authorization", "Bearer ${config.key}")
            }
            runCatching {
                client.newCall(rb.build()).await().use { r ->
                    if (!r.isSuccessful) return@use emptyList()
                    val root = json.parseToJsonElement(r.body.string()).jsonObject
                    val list = (root["data"] ?: root["models"]) as? JsonArray ?: return@use emptyList()
                    list.mapNotNull { e ->
                        val o = e as? JsonObject ?: return@mapNotNull null
                        (o["id"] ?: o["name"])?.jsonPrimitive?.content?.removePrefix("models/")
                    }.sorted()
                }
            }.getOrDefault(emptyList())
        }
    }

    private companion object {
        val JSON_TYPE = "application/json".toMediaType()
    }
}
