package mihon.feature.jssources

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull

/** What a shim source's `getSettingsForm` says (`contracts/source-shims/README.md`, "Manga context"). */
enum class ShimRowType(val raw: String) {
    SELECT("select"),
    MULTI_SELECT("multiSelect"),
    TOGGLE("toggle"),
    TEXT("text"),
    STEPPER("stepper"),
    LABEL("label"),
    UNSUPPORTED("unsupported"),
    ;

    companion object {
        fun of(raw: String?) = entries.firstOrNull { it.raw == raw } ?: UNSUPPORTED
    }
}

class ShimRow(
    val key: String,
    val type: ShimRowType,
    val title: String,
    val subtitle: String?,
    val value: JsonElement?,
    val options: List<Pair<String, String>>,
    val secret: Boolean,
    val placeholder: String?,
    val min: Double,
    val max: Double,
    val step: Double,
    val minCount: Int,
    val maxCount: Int,
    /** The words of an `unsupported` row. */
    val message: String?,
) {
    /** What the row shows as its value, in words. */
    fun display(): String? = when (type) {
        ShimRowType.SELECT -> options.firstOrNull { it.first == text() }?.second ?: text().ifEmpty { null }
        ShimRowType.MULTI_SELECT -> selected().mapNotNull { v -> options.firstOrNull { it.first == v }?.second }
            .joinToString(", ").ifEmpty { null }
        ShimRowType.TEXT ->
            if (secret) text().takeIf { it.isNotEmpty() }?.let { "••••••" } else text().ifEmpty { null }
        ShimRowType.STEPPER, ShimRowType.LABEL -> text().ifEmpty { null }
        ShimRowType.UNSUPPORTED -> message
        ShimRowType.TOGGLE -> null
    }

    fun text(): String = (value as? JsonPrimitive)?.contentOrNull.orEmpty().let {
        if (type == ShimRowType.STEPPER) it.removeSuffix(".0") else it
    }

    fun checked(): Boolean = (value as? JsonPrimitive)?.booleanOrNull == true

    fun selected(): List<String> = (value as? JsonArray).orEmpty().mapNotNull { (it as? JsonPrimitive)?.contentOrNull }
}

class ShimSection(val title: String?, val footer: String?, val rows: List<ShimRow>)

class ShimForm(val sections: List<ShimSection>) {
    companion object {
        val EMPTY = ShimForm(emptyList())

        fun parse(json: String): ShimForm {
            val root = jsJson.parseToJsonElement(json) as? JsonObject ?: return EMPTY
            return ShimForm(
                (root["sections"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.map { section ->
                    ShimSection(
                        title = section.string("title"),
                        footer = section.string("footer"),
                        rows = (section["rows"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.map(::row),
                    )
                },
            )
        }

        private fun row(o: JsonObject) = ShimRow(
            key = o.string("key").orEmpty(),
            type = ShimRowType.of(o.string("type")),
            title = o.string("title").orEmpty(),
            subtitle = o.string("subtitle"),
            value = o["value"],
            options = (o["options"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }.map {
                it.string("value").orEmpty() to (it.string("label") ?: it.string("value").orEmpty())
            },
            secret = (o["secret"] as? JsonPrimitive)?.booleanOrNull == true,
            placeholder = o.string("placeholder"),
            min = o.number("min", 0.0),
            max = o.number("max", 100.0),
            step = o.number("step", 1.0),
            minCount = o.number("minCount", 0.0).toInt(),
            maxCount = o.number("maxCount", Int.MAX_VALUE.toDouble()).toInt(),
            message = o.string("message"),
        )

        private fun JsonObject.string(key: String) = (this[key] as? JsonPrimitive)?.contentOrNull
        private fun JsonObject.number(key: String, default: Double) =
            (this[key] as? JsonPrimitive)?.doubleOrNull ?: default
    }
}

/** The page a source wants opened to pass a Cloudflare check (`getCloudflareRequest`). */
class ShimCloudflareRequest(val url: String, val headers: Map<String, String>)

/** A cookie the WebView ended with (`saveCloudflareCookies`). */
class ShimCookie(val name: String, val value: String, val domain: String, val path: String)
