package yorin.core.translation

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.add
import kotlinx.serialization.json.addJsonObject
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import kotlinx.serialization.json.putJsonArray
import kotlinx.serialization.json.putJsonObject

/** A provider preset (README, "Providers"). No keys here: the caller passes the user's key in. */
data class TranslationProvider(
    val id: String,
    val name: String,
    /** `online` or `key`. */
    val mode: String,
    /** `google-free`, `openai-chat`, `anthropic-messages`, `gemini` or `deepl`. */
    val family: String,
    val baseUrl: String,
    val baseUrlEditable: Boolean,
    /** `required`, `optional` or `none`. */
    val key: String,
    val defaultModel: String,
    val modelsPath: String?,
    val jsonMode: Boolean,
    val freeTier: Boolean,
    val keyUrl: String?,
    /** The batch preset (`online`, `llm`, `deepl`). */
    val batch: String,
)

data class TranslationHttpRequest(
    val method: String,
    val url: String,
    val headers: Map<String, String>,
    val body: JsonObject,
)

/** What the model or DeepL answered. */
sealed interface TranslationExtracted {
    data class Text(val text: String) : TranslationExtracted
    data class Texts(val texts: List<String>) : TranslationExtracted
}

object TranslationProviders {
    const val DEEPL_FREE_BASE_URL = "https://api-free.deepl.com"

    @Suppress("ktlint:standard:max-line-length")
    val all: List<TranslationProvider> = listOf(
        TranslationProvider("google", "Google (free)", "online", "google-free", "https://translate.googleapis.com", false, "none", "", null, false, true, null, "online"),
        TranslationProvider("openai", "OpenAI (ChatGPT)", "key", "openai-chat", "https://api.openai.com/v1", false, "required", "gpt-4.1-mini", "/models", true, false, "https://platform.openai.com/api-keys", "llm"),
        TranslationProvider("anthropic", "Anthropic (Claude)", "key", "anthropic-messages", "https://api.anthropic.com/v1", false, "required", "claude-haiku-4-5", "/models", false, false, "https://console.anthropic.com/settings/keys", "llm"),
        TranslationProvider("gemini", "Google Gemini", "key", "gemini", "https://generativelanguage.googleapis.com/v1beta", false, "required", "gemini-2.5-flash", "/models", true, true, "https://aistudio.google.com/apikey", "llm"),
        TranslationProvider("deepl", "DeepL", "key", "deepl", "https://api.deepl.com", false, "required", "", null, false, true, "https://www.deepl.com/your-account/keys", "deepl"),
        TranslationProvider("groq", "Groq", "key", "openai-chat", "https://api.groq.com/openai/v1", false, "required", "llama-3.3-70b-versatile", "/models", true, true, "https://console.groq.com/keys", "llm"),
        TranslationProvider("openrouter", "OpenRouter", "key", "openai-chat", "https://openrouter.ai/api/v1", false, "required", "google/gemini-2.5-flash", "/models", false, true, "https://openrouter.ai/keys", "llm"),
        TranslationProvider("deepseek", "DeepSeek", "key", "openai-chat", "https://api.deepseek.com/v1", false, "required", "deepseek-chat", "/models", true, false, "https://platform.deepseek.com/api_keys", "llm"),
        TranslationProvider("ollama", "Ollama", "key", "openai-chat", "http://localhost:11434/v1", true, "none", "", "/models", false, true, null, "llm"),
        TranslationProvider("lmstudio", "LM Studio", "key", "openai-chat", "http://localhost:1234/v1", true, "none", "", "/models", false, true, null, "llm"),
        TranslationProvider("custom", "Other (OpenAI-compatible)", "key", "openai-chat", "", true, "optional", "", "/models", false, false, null, "llm"),
    )

    fun provider(id: String): TranslationProvider? = all.firstOrNull { it.id == id }

    /** The base URL in use: the user's when the preset allows it and it isn't empty, without trailing `/`. */
    fun baseUrl(p: TranslationProvider, userBaseUrl: String): String =
        (if (p.baseUrlEditable && userBaseUrl.isNotEmpty()) userBaseUrl else p.baseUrl).trimEnd('/')

    /** A chat request for an LLM provider; null for Google free and DeepL. */
    fun llmRequest(
        p: TranslationProvider,
        userBaseUrl: String,
        model: String,
        key: String,
        system: String,
        user: String,
    ): TranslationHttpRequest? {
        val b = baseUrl(p, userBaseUrl)
        val m = model.ifEmpty { p.defaultModel }
        return when (p.family) {
            "openai-chat" -> TranslationHttpRequest(
                "POST",
                "$b/chat/completions",
                buildMap {
                    put("Content-Type", "application/json")
                    if (key.isNotEmpty()) put("Authorization", "Bearer $key")
                },
                buildJsonObject {
                    put("model", m)
                    putJsonArray("messages") {
                        addJsonObject {
                            put("role", "system")
                            put("content", system)
                        }
                        addJsonObject {
                            put("role", "user")
                            put("content", user)
                        }
                    }
                    if (p.jsonMode) putJsonObject("response_format") { put("type", "json_object") }
                },
            )
            "anthropic-messages" -> TranslationHttpRequest(
                "POST",
                "$b/messages",
                mapOf("Content-Type" to "application/json", "anthropic-version" to "2023-06-01", "x-api-key" to key),
                buildJsonObject {
                    put("model", m)
                    put("max_tokens", 8192)
                    put("temperature", 0)
                    put("system", system)
                    putJsonArray("messages") {
                        addJsonObject {
                            put("role", "user")
                            put("content", user)
                        }
                    }
                },
            )
            "gemini" -> TranslationHttpRequest(
                "POST",
                "$b/models/$m:generateContent",
                mapOf("Content-Type" to "application/json", "x-goog-api-key" to key),
                buildJsonObject {
                    putJsonObject("systemInstruction") {
                        putJsonArray("parts") { addJsonObject { put("text", system) } }
                    }
                    putJsonArray("contents") {
                        addJsonObject {
                            put("role", "user")
                            putJsonArray("parts") { addJsonObject { put("text", user) } }
                        }
                    }
                    putJsonObject("generationConfig") {
                        put("temperature", 0)
                        put("responseMimeType", "application/json")
                    }
                },
            )
            else -> null
        }
    }

    /** A DeepL request; null when DeepL doesn't offer one of the languages. */
    fun deeplRequest(key: String, texts: List<String>, source: String, target: String): TranslationHttpRequest? {
        val base = if (key.endsWith(":fx")) DEEPL_FREE_BASE_URL else provider("deepl")!!.baseUrl
        val t = TranslationLanguages.language(target)?.deeplTarget ?: return null
        val s = if (source ==
            TranslationLanguages.AUTO
        ) {
            null
        } else {
            TranslationLanguages.language(source)?.deeplSource ?: return null
        }
        return TranslationHttpRequest(
            "POST",
            "$base/v2/translate",
            mapOf("Content-Type" to "application/json", "Authorization" to "DeepL-Auth-Key $key"),
            buildJsonObject {
                put("text", buildJsonArray { texts.forEach { add(it) } })
                put("target_lang", t)
                if (s != null) put("source_lang", s)
            },
        )
    }

    private fun str(e: JsonElement?): String? = (e as? JsonPrimitive)?.takeIf { it.isString }?.content

    private fun concat(items: JsonArray?, typed: Boolean): String? {
        items ?: return null
        val out = StringBuilder()
        var any = false
        for (it in items) {
            val o = it as? JsonObject ?: continue
            if (typed && str(o["type"]) != "text") continue
            val t = str(o["text"]) ?: continue
            out.append(t)
            any = true
        }
        return if (any) out.toString() else null
    }

    /** The model's text (or DeepL's texts) from a decoded JSON response; null when it has none. */
    fun extractReply(family: String, response: JsonElement): TranslationExtracted? {
        val r = response as? JsonObject ?: return null
        return when (family) {
            "openai-chat" -> {
                val choice = (r["choices"] as? JsonArray)?.firstOrNull() as? JsonObject
                str((choice?.get("message") as? JsonObject)?.get("content"))?.let { TranslationExtracted.Text(it) }
            }
            "anthropic-messages" -> concat(r["content"] as? JsonArray, typed = true)?.let {
                TranslationExtracted.Text(it)
            }
            "gemini" -> {
                val cand = (r["candidates"] as? JsonArray)?.firstOrNull() as? JsonObject
                val parts = (cand?.get("content") as? JsonObject)?.get("parts") as? JsonArray
                concat(parts, typed = false)?.let { TranslationExtracted.Text(it) }
            }
            "deepl" -> {
                val list = r["translations"] as? JsonArray ?: return null
                val texts = list.map { str((it as? JsonObject)?.get("text")) ?: return null }
                TranslationExtracted.Texts(texts)
            }
            else -> null
        }
    }
}
