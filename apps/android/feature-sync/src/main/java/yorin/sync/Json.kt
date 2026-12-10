package yorin.sync

import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonNull
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import java.math.BigDecimal
import java.math.MathContext
import java.math.RoundingMode
import java.util.Locale

/*
 * JSON the way Foundation's JSONEncoder writes it (iOS: sortedKeys + withoutEscapingSlashes for files, sortedKeys
 * with escaped slashes for the merge tie-break), and the reading helpers the models decode with.
 * Port of apps/desktop/crates/yorin-sync/src/json.rs.
 */

/** A JSON value with Swift's distinction between integers and doubles kept. */
sealed interface J {
    data object Null : J
    data class Bool(val value: Boolean) : J
    data class Int(val value: Long) : J
    data class Double(val value: kotlin.Double) : J
    data class Str(val value: String) : J
    data class Arr(val items: List<J>) : J
    data class Obj(val fields: List<Pair<String, J>>) : J
}

/** An object under construction, keys in any order (they are sorted when written). */
class ObjBuilder {
    private val fields = ArrayList<Pair<String, J>>()

    fun put(key: String, value: J) {
        fields.add(key to value)
    }

    fun putOpt(key: String, value: J?) {
        if (value != null) put(key, value)
    }

    fun done(): J = J.Obj(fields)
}

internal inline fun obj(block: ObjBuilder.() -> Unit): J = ObjBuilder().apply(block).done()

internal fun jStr(value: String): J = J.Str(value)

internal fun jStrOpt(value: String?): J? = value?.let(::jStr)

internal fun jInt(value: Long): J = J.Int(value)

internal fun jIntOpt(value: Long?): J? = value?.let(::jInt)

/** UTF-8 byte order, as Rust's `String` ordering (UTF-16 order differs for supplementary characters). */
val utf8Order: Comparator<String> = Comparator { a, b ->
    val x = a.toByteArray(Charsets.UTF_8)
    val y = b.toByteArray(Charsets.UTF_8)
    val n = minOf(x.size, y.size)
    for (i in 0 until n) {
        val d = (x[i].toInt() and 0xFF) - (y[i].toInt() and 0xFF)
        if (d != 0) return@Comparator d
    }
    x.size - y.size
}

internal fun encodeJson(value: J, escapeSlashes: Boolean): String {
    val out = StringBuilder()
    write(value, escapeSlashes, out)
    return out.toString()
}

private fun write(value: J, escapeSlashes: Boolean, out: StringBuilder) {
    when (value) {
        J.Null -> out.append("null")
        is J.Bool -> out.append(if (value.value) "true" else "false")
        is J.Int -> out.append(value.value)
        is J.Double -> out.append(swiftDouble(value.value))
        is J.Str -> writeString(value.value, escapeSlashes, out)
        is J.Arr -> {
            out.append('[')
            value.items.forEachIndexed { i, item ->
                if (i > 0) out.append(',')
                write(item, escapeSlashes, out)
            }
            out.append(']')
        }
        is J.Obj -> {
            out.append('{')
            value.fields.sortedWith { a, b -> utf8Order.compare(a.first, b.first) }.forEachIndexed { i, (key, item) ->
                if (i > 0) out.append(',')
                writeString(key, escapeSlashes, out)
                out.append(':')
                write(item, escapeSlashes, out)
            }
            out.append('}')
        }
    }
}

private fun writeString(s: String, escapeSlashes: Boolean, out: StringBuilder) {
    out.append('"')
    for (c in s) {
        when {
            c == '"' -> out.append("\\\"")
            c == '\\' -> out.append("\\\\")
            c == '/' && escapeSlashes -> out.append("\\/")
            c == '\n' -> out.append("\\n")
            c == '\r' -> out.append("\\r")
            c == '\t' -> out.append("\\t")
            c == '\b' -> out.append("\\b")
            c == '\u000C' -> out.append("\\f")
            c.code < 0x20 -> out.append("\\u").append(String.format(Locale.ROOT, "%04x", c.code))
            else -> out.append(c)
        }
    }
    out.append('"')
}

/**
 * A Double as Foundation writes it: Swift's shortest round-trip description with a trailing ".0" dropped;
 * exponent form (`1e+16`, `1e-05`) above 2^53 or below 1e-4. Non-finite values are written as 0.
 */
internal fun swiftDouble(x: Double): String {
    if (!x.isFinite()) return "0"
    if (x == 0.0) return if (1.0 / x < 0) "-0" else "0"
    val exact = BigDecimal(x)
    var digits: BigDecimal = exact
    for (precision in 1..17) {
        val rounded = exact.round(MathContext(precision, RoundingMode.HALF_EVEN))
        if (rounded.toDouble() == x) {
            digits = rounded
            break
        }
    }
    val magnitude = Math.abs(x)
    val shortest = digits.stripTrailingZeros()
    if (magnitude < 1e-4 || magnitude > 9_007_199_254_740_992.0) {
        val unscaled = shortest.unscaledValue().abs().toString()
        val exponent = unscaled.length - 1 - shortest.scale()
        val mantissa = if (unscaled.length > 1) unscaled[0] + "." + unscaled.substring(1) else unscaled
        val sign = if (x < 0) "-" else ""
        val expSign = if (exponent < 0) '-' else '+'
        return "$sign${mantissa}e$expSign${String.format(Locale.ROOT, "%02d", Math.abs(exponent))}"
    }
    return shortest.toPlainString()
}

// Reading

/** A decoding failure, with where it happened. */
internal class DecodeException(message: String) : Exception(message)

internal typealias JObj = JsonObject

internal fun parseJson(text: ByteArray): JsonElement = Json.parseToJsonElement(String(text, Charsets.UTF_8))

internal fun fail(message: String): Nothing = throw DecodeException(message)

internal fun asObj(value: JsonElement, what: String): JsonObject =
    value as? JsonObject ?: fail("$what: expected an object")

internal fun asArr(value: JsonElement, what: String): JsonArray =
    value as? JsonArray ?: fail("$what: expected an array")

private fun primitive(value: JsonElement): JsonPrimitive? = (value as? JsonPrimitive)?.takeIf { it !is JsonNull }

internal fun int(value: JsonElement, what: String): Long {
    val p = primitive(value)
    if (p == null || p.isString) fail("$what: expected an integer")
    p.content.toLongOrNull()?.let { return it }
    // Foundation reads a number written with a fraction into an Int when it is whole.
    val d = p.content.toDoubleOrNull()
    if (d != null && d.isFinite() && d == Math.floor(d) && Math.abs(d) < 9.2e18) return d.toLong()
    fail("$what: expected an integer")
}

internal fun double(value: JsonElement, what: String): Double {
    val p = primitive(value)
    if (p == null || p.isString) fail("$what: expected a number")
    return p.content.toDoubleOrNull() ?: fail("$what: expected a number")
}

internal fun boolean(value: JsonElement, what: String): Boolean {
    val p = primitive(value)
    if (p == null || p.isString) fail("$what: expected a bool")
    return when (p.content) {
        "true" -> true
        "false" -> false
        else -> fail("$what: expected a bool")
    }
}

internal fun string(value: JsonElement, what: String): String {
    val p = primitive(value)
    if (p == null || !p.isString) fail("$what: expected a string")
    return p.content
}

/** A present, non-null key (Swift's `decode`). */
internal fun req(obj: JsonObject, key: String): JsonElement = opt(obj, key) ?: fail("missing key \"$key\"")

/** An absent or null key reads as null (Swift's `decodeIfPresent`); a present one of the wrong type is an error. */
internal fun opt(obj: JsonObject, key: String): JsonElement? = obj[key]?.takeIf { it !is JsonNull }

internal fun optInt(obj: JsonObject, key: String): Long? = opt(obj, key)?.let { int(it, key) }

internal fun optString(obj: JsonObject, key: String): String? = opt(obj, key)?.let { string(it, key) }
