package mihon.feature.novels

import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.doubleOrNull
import kotlinx.serialization.json.put
import kotlin.math.floor
import kotlin.math.pow

/** The reader's base themes (the mockup's pairs, all above 4.5:1); the web reader paints the page, these the chrome. */
enum class NovelReaderTheme(val id: String, val background: Long, val text: Long) {
    PAPER("paper", 0xFFFBF8F1, 0xFF1E1F55),
    SEPIA("sepia", 0xFFF2E6CF, 0xFF3B2E1E),
    NIGHT("night", 0xFF17131F, 0xFFE9DFCB),
    BLACK("black", 0xFF000000, 0xFFC9C6B4),

    /** The user's own colours (`customBg`, `customFg`, `customLink`); the pair here is only a placeholder. */
    CUSTOM("custom", 0xFFFBF8F1, 0xFF1E1F55),
    ;

    companion object {
        fun of(id: String): NovelReaderTheme = entries.firstOrNull { it.id == id } ?: PAPER
    }
}

/** The colours of a theme as the chrome and the preview draw them. */
data class NovelReaderColours(val background: Long, val text: Long, val link: Long, val dark: Boolean)

/**
 * One stored reader setting: its contract name, range and default. The rules are those of the shared reader's
 * `normalizeSettings` (`shared/novel-reader/src/settings.ts`), checked against
 * `contracts/fixtures/novels/reader/settings-cases.json`.
 */
sealed class NovelSetting(val key: String, val default: Any) {
    /** The cleaned value of [element], or null when it is missing or invalid (the setting keeps its value). */
    abstract fun read(element: JsonElement?): Any?

    class Choice(key: String, val options: List<String>, default: String) : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? = element.string()?.takeIf { it in options }
    }

    /** `columns`: a string or the number 1 or 2. */
    class Columns(key: String, default: String) : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? {
            element.string()?.let { return it.takeIf { id -> id in OPTIONS } }
            return when (element.number()) {
                1.0 -> "1"
                2.0 -> "2"
                else -> null
            }
        }

        companion object {
            val OPTIONS = listOf("1", "2", "auto")
        }
    }

    /** `tapGrid`: nine known actions, row by row; anything else keeps the value. */
    class TapGrid(key: String, default: String) : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? {
            val parts = element.string()?.split(',')?.map { it.trim() } ?: return null
            return parts.takeIf { it.size == 9 && it.all { id -> id in ACTIONS } }?.joinToString(",")
        }

        companion object {
            val ACTIONS = listOf("prev", "next", "menu", "bookmark", "none")
        }
    }

    class Flag(key: String, default: Boolean) : NovelSetting(key, default) {
        override fun read(
            element: JsonElement?,
        ): Any? = (element as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull
    }

    /** A number clamped to [min]..[max] and snapped to [step] (half up); whole numbers when [integral]. */
    class Range(
        key: String,
        val min: Double,
        val max: Double,
        val step: Double?,
        default: Double,
        val integral: Boolean = step == null || step >= 1.0,
        /** `maxWidth`: zero or less means none, anything else is at least [min]. */
        val zeroMeansNone: Boolean = false,
    ) : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? {
            val value = element.number() ?: return null
            if (zeroMeansNone) return if (value <= 0) 0.0 else roundHalfUp(value.coerceIn(min, max))
            val clamped = value.coerceIn(min, max)
            return if (step == null) roundHalfUp(clamped) else snap(clamped, step)
        }
    }

    class Hex(key: String, default: String) : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? = normalizeHex(element.string())
    }

    /** Free text: control characters (and with [strict] quotes, backslashes, semicolons and brackets) dropped. */
    class Text(key: String, val max: Int, val strict: Boolean, default: String = "") : NovelSetting(key, default) {
        override fun read(element: JsonElement?): Any? {
            val text = element.string() ?: return null
            return if (strict) text.replace(STRICT, "").trim().take(max) else text.replace(CONTROL, "").take(max)
        }
    }

    companion object {
        private val CONTROL = Regex("[\\u0000-\\u001f\\u007f]")
        private val STRICT = Regex("[\\u0000-\\u001f\\u007f\"'\\\\;{}<>]")

        internal fun JsonElement?.string(): String? = (this as? JsonPrimitive)?.takeIf { it.isString }?.content

        internal fun JsonElement?.number(): Double? =
            (this as? JsonPrimitive)?.takeIf { !it.isString }?.doubleOrNull?.takeIf { it.isFinite() }

        internal fun roundHalfUp(value: Double): Double = floor(value + 0.5)

        internal fun snap(value: Double, step: Double): Double =
            floor(roundHalfUp(value / step) * step * 1000 + 0.5) / 1000

        /** `#RGB` or `#RRGGBB` (any case) as `#RRGGBB` in upper case; null for anything else. */
        fun normalizeHex(text: String?): String? {
            val s = text?.trim() ?: return null
            if (Regex("#[0-9a-fA-F]{3}").matches(s)) {
                return "#" + s.drop(1).map { "$it$it" }.joinToString("").uppercase()
            }
            return s.takeIf { Regex("#[0-9a-fA-F]{6}").matches(it) }?.uppercase()
        }
    }
}

/**
 * The reader's settings: every stored key of `docs/media-backup-format.md` (`novels.*`) with the contract's ranges.
 * Immutable; [apply] merges a partial object over it the way `normalizeSettings` does, and every edit of the sheet,
 * a restored backup, a profile and the old stored form go through it.
 */
class NovelReaderSettings private constructor(private val values: Map<String, Any>) {

    fun string(key: String): String = values.getValue(key) as String
    fun bool(key: String): Boolean = values.getValue(key) as Boolean
    fun double(key: String): Double = values.getValue(key) as Double
    fun int(key: String): Int = double(key).toInt()

    val theme: NovelReaderTheme get() = NovelReaderTheme.of(string("theme"))
    val fontSize: Int get() = int("fontSize")
    val followSystem: Boolean get() = bool("followSystem")
    val volumeKeys: Boolean get() = bool("volumeKeys")
    val keepAwake: Boolean get() = bool("keepAwake")
    val autoScroll: Int get() = int("autoScroll")
    val ttsRate: Double get() = double("ttsRate")
    val ttsVoice: String get() = string("ttsVoice")

    /** [value] for [key], through the same clamping as any other input. */
    fun with(key: String, value: Any): NovelReaderSettings = apply(
        buildJsonObject {
            when (value) {
                is Boolean -> put(key, value)
                is Number -> put(key, value)
                else -> put(key, value.toString())
            }
        },
    )

    /** The settings with [input] (a partial `settings` object) merged over them. */
    fun apply(input: JsonElement?): NovelReaderSettings {
        val p = input as? JsonObject ?: return this
        val out = values.toMutableMap()
        // Old keys first, so that the new ones in the same object win.
        p["margin"].let { it as? JsonPrimitive }?.takeIf { it.isString }?.content?.let { MARGINS[it] }?.let {
            out["marginH"] = it
            out["marginV"] = PRESET_MARGIN_V
        }
        (p["justify"] as? JsonPrimitive)?.takeIf { !it.isString }?.booleanOrNull?.let {
            out["align"] = if (it) "justify" else "start"
        }
        SETTINGS.forEach { setting -> setting.read(p[setting.key])?.let { out[setting.key] = it } }
        // Switching to justified text turns hyphenation on unless the object says otherwise.
        out["hyphenate"] = NovelSetting.Flag("hyphenate", true).read(p["hyphenate"])
            ?: if (out["align"] == "justify" && values["align"] != "justify") true else values["hyphenate"]!!
        return NovelReaderSettings(out)
    }

    /** The stored keys as a `settings` object, for storage, the bridge, profiles and backups. */
    fun toJson(): JsonObject = buildJsonObject {
        SETTINGS.forEach { setting ->
            val value = values.getValue(setting.key)
            when {
                value is Boolean -> put(setting.key, value)
                value is String -> put(setting.key, value)
                setting is NovelSetting.Range && setting.integral -> put(setting.key, (value as Double).toLong())
                else -> put(setting.key, value as Double)
            }
        }
    }

    /** The `settings` object of the bridge: the stored keys plus what only this device knows. */
    fun toBridge(runtime: Runtime): JsonObject {
        val stored = toJson()
        return buildJsonObject {
            stored.forEach { (key, value) -> put(key, value) }
            // A custom font that is gone falls back to the default one instead of the browser's.
            if (string("font") == "custom" && !runtime.customFontReady) put("font", "newsreader")
            put("reduceMotion", runtime.reduceMotion)
            put("systemDark", runtime.systemDark)
            put("fontFaces", runtime.fontFaces)
            put("wpm", runtime.wpm)
            runtime.batteryLevel?.let { put("batteryLevel", it) }
            put("kind", if (runtime.book) "book" else "web")
            // Whether it runs is the host's state: a stored speed never starts by itself.
            if (!runtime.autoRunning) put("autoScroll", 0)
        }
    }

    /** What the host adds to the stored settings; none of it goes into a backup. */
    data class Runtime(
        val systemDark: Boolean,
        val reduceMotion: Boolean,
        val wpm: Int = 0,
        val customFontReady: Boolean = false,
        val autoRunning: Boolean = false,
        val fontFaces: JsonArray = BUNDLED_FACES,
        /** An EPUB or local file: `auto` justifies, draws a drop cap and smartens quotes. */
        val book: Boolean = false,
        /** 0..1, for the `battery` status item; not stored. */
        val batteryLevel: Double? = null,
    )

    /** The theme in use for the system's appearance, with custom colours at 4.5:1. */
    fun colours(systemDark: Boolean): NovelReaderColours {
        val chosen = if (followSystem) string(if (systemDark) "nightTheme" else "dayTheme") else string("theme")
        val base = NovelReaderTheme.of(chosen)
        if (base != NovelReaderTheme.CUSTOM) {
            return NovelReaderColours(base.background, base.text, base.text, isDark(base.background))
        }
        val bg = hexOf(string("customBg"))
        return NovelReaderColours(
            background = bg,
            text = hexOf(ensureContrast(string("customFg"), string("customBg"))),
            link = hexOf(ensureContrast(string("customLink"), string("customBg"))),
            dark = isDark(bg),
        )
    }

    override fun equals(other: Any?) = other is NovelReaderSettings && other.values == values
    override fun hashCode() = values.hashCode()

    companion object {
        const val PRESET_MARGIN_V = 24.0
        val MARGINS = mapOf("s" to 16.0, "m" to 32.0, "l" to 56.0)
        const val MAX_PROFILES = 5
        const val MAX_PROFILE_NAME = 40
        const val MIN_CONTRAST = 4.5

        val PAGE_TURNS = listOf("none", "slide", "cover", "fade", "curl", "scroll")
        val STATUS_ITEMS = listOf(
            "none", "chapterTitle", "bookTitle", "pageChapter", "pageBook", "percentBook", "percentChapter",
            "timeLeftChapter", "timeLeftBook", "clock", "battery",
        )

        private val THEME_IDS = NovelReaderTheme.entries.map { it.id }
        private val ANY_THEME = THEME_IDS

        /** Every stored setting, in the order of the backup table. */
        val SETTINGS: List<NovelSetting> = listOf(
            NovelSetting.Choice(
                "font",
                listOf("newsreader", "atkinson", "system-serif", "system-sans", "custom"),
                "newsreader",
            ),
            NovelSetting.Text("customFontName", 100, strict = true),
            NovelSetting.Range("fontSize", 12.0, 40.0, null, 18.0),
            NovelSetting.Range("fontWeight", 300.0, 700.0, 100.0, 400.0),
            NovelSetting.Range("lineSpacing", 1.0, 2.5, 0.05, 1.6),
            NovelSetting.Range("paragraphSpacing", 0.0, 2.0, 0.1, 1.0),
            NovelSetting.Range("paragraphIndent", 0.0, 3.0, 0.1, 0.0),
            NovelSetting.Range("letterSpacing", -0.05, 0.2, 0.01, 0.0),
            NovelSetting.Range("wordSpacing", 0.0, 0.5, 0.01, 0.0),
            NovelSetting.Choice("align", listOf("auto", "start", "justify"), "auto"),
            NovelSetting.Flag("hyphenate", true),
            NovelSetting.Range("marginH", 0.0, 160.0, null, 32.0),
            NovelSetting.Range("marginV", 0.0, 120.0, null, 24.0),
            NovelSetting.Range("maxWidth", 40.0, 120.0, null, 70.0, zeroMeansNone = true),
            NovelSetting.Columns("columns", "auto"),
            NovelSetting.Choice("mode", listOf("paged", "scroll"), "paged"),
            NovelSetting.Choice("pageTurn", PAGE_TURNS, "slide"),
            NovelSetting.Choice("pageTurnSpeed", listOf("fast", "normal", "slow"), "normal"),
            NovelSetting.Flag("showHeader", true),
            NovelSetting.Flag("showFooter", true),
            NovelSetting.Choice("theme", THEME_IDS, "paper"),
            NovelSetting.Hex("customBg", "#FBF8F1"),
            NovelSetting.Hex("customFg", "#1E1F55"),
            NovelSetting.Hex("customLink", "#1E1F55"),
            NovelSetting.Range("dim", 0.0, 60.0, null, 0.0),
            NovelSetting.Flag("followSystem", false),
            NovelSetting.Choice("dayTheme", ANY_THEME, "paper"),
            NovelSetting.Choice("nightTheme", ANY_THEME, "night"),
            NovelSetting.Choice("images", listOf("show", "hide"), "show"),
            NovelSetting.Choice("publisherStyles", listOf("on", "off"), "on"),
            NovelSetting.Flag("chapterTitle", true),
            NovelSetting.Choice("dropCap", listOf("auto", "on", "off"), "auto"),
            NovelSetting.Choice("smartQuotes", listOf("auto", "on", "off"), "auto"),
            NovelSetting.Choice("headerLeft", STATUS_ITEMS, "chapterTitle"),
            NovelSetting.Choice("headerCentre", STATUS_ITEMS, "none"),
            NovelSetting.Choice("headerRight", STATUS_ITEMS, "none"),
            NovelSetting.Choice("footerLeft", STATUS_ITEMS, "pageChapter"),
            NovelSetting.Choice("footerCentre", STATUS_ITEMS, "pageBook"),
            NovelSetting.Choice("footerRight", STATUS_ITEMS, "timeLeftChapter"),
            NovelSetting.TapGrid("tapGrid", "prev,menu,next,prev,menu,next,prev,menu,next"),
            NovelSetting.Choice("status", listOf("none", "percent", "page", "timeLeft"), "percent"),
            NovelSetting.Flag("clock", false),
            NovelSetting.Flag("battery", false),
            NovelSetting.Flag("header", true),
            NovelSetting.Choice("tapZones", listOf("edges", "sides", "bottom", "grid", "off"), "edges"),
            NovelSetting.Flag("invertTaps", false),
            NovelSetting.Flag("volumeKeys", false),
            NovelSetting.Flag("keepAwake", true),
            NovelSetting.Range("autoScroll", 0.0, 10.0, null, 0.0),
            NovelSetting.Range("autoPageSeconds", 5.0, 120.0, null, 30.0),
            NovelSetting.Range("ttsRate", 0.5, 2.0, 0.05, 1.0),
            NovelSetting.Text("ttsVoice", 200, strict = false),
        )

        fun spec(key: String): NovelSetting = SETTINGS.first { it.key == key }

        /** The contract's defaults (also what profiles are normalised over). */
        val CONTRACT_DEFAULTS = NovelReaderSettings(SETTINGS.associate { it.key to it.default })

        /** What a fresh install starts with: the contract's defaults, following the system's light and dark. */
        val INITIAL = CONTRACT_DEFAULTS.with("followSystem", true)

        /** Stored settings, or [fallback] when [text] is empty or not an object. */
        fun parse(text: String, fallback: NovelReaderSettings = INITIAL): NovelReaderSettings {
            val element = runCatching { kotlinx.serialization.json.Json.parseToJsonElement(text) }.getOrNull()
            return if (element is JsonObject) fallback.apply(element) else fallback
        }

        private fun bundledFace(family: String, file: String, weight: String, italic: Boolean = false) =
            buildJsonObject {
                put("family", family)
                put("url", "${NovelWebHost.ORIGIN}/fonts/$file")
                put("weight", weight)
                if (italic) put("style", "italic")
            }

        /** The bundled fonts (SIL OFL), served from assets by the reader's resource server. */
        val BUNDLED_FACES = JsonArray(
            listOf(
                bundledFace("Newsreader", "Newsreader.ttf", "200 800"),
                bundledFace("Newsreader", "Newsreader-Italic.ttf", "200 800", italic = true),
                bundledFace("Atkinson Hyperlegible", "AtkinsonHyperlegible-Regular.ttf", "400"),
                bundledFace("Atkinson Hyperlegible", "AtkinsonHyperlegible-Bold.ttf", "700"),
                bundledFace("Atkinson Hyperlegible", "AtkinsonHyperlegible-Italic.ttf", "400", italic = true),
            ),
        )

        fun customFace(family: String, file: String) = buildJsonObject {
            put("family", family)
            put("url", "${NovelWebHost.ORIGIN}/custom-font/$file")
        }

        // ---- colours -----------------------------------------------------------------------------------------

        private fun rgb(hex: String): IntArray {
            val n = hex.drop(1).toInt(16)
            return intArrayOf((n shr 16) and 255, (n shr 8) and 255, n and 255)
        }

        private fun hexOf(hex: String): Long = 0xFF000000L or hex.drop(1).toLong(16)

        private fun luminance(hex: String): Double {
            val (r, g, b) = rgb(hex).map {
                val s = it / 255.0
                if (s <= 0.03928) s / 12.92 else ((s + 0.055) / 1.055).pow(2.4)
            }
            return 0.2126 * r + 0.7152 * g + 0.0722 * b
        }

        private fun isDark(argb: Long): Boolean {
            val hex = "#%06X".format(argb and 0xFFFFFF)
            return contrastRatio("#FFFFFF", hex) > contrastRatio("#000000", hex)
        }

        /** WCAG 2 contrast ratio of two `#RRGGBB` colours, 1..21. */
        fun contrastRatio(a: String, b: String): Double {
            val la = luminance(a)
            val lb = luminance(b)
            return (maxOf(la, lb) + 0.05) / (minOf(la, lb) + 0.05)
        }

        /**
         * [fg] as it is when it reaches [min] against [bg]; otherwise mixed towards black or white (whichever reaches
         * more contrast) in 5 % steps until it does (shared reader's `ensureContrast`).
         */
        fun ensureContrast(fg: String, bg: String, min: Double = MIN_CONTRAST): String {
            if (contrastRatio(fg, bg) >= min) return fg
            val towards = if (contrastRatio("#000000", bg) >= contrastRatio("#FFFFFF", bg)) 0 else 255
            val source = rgb(fg)
            for (k in 1 until 20) {
                val mixed = source.map { floor(it + (towards - it) * k / 20.0 + 0.5).toInt() }
                val hex = "#%02X%02X%02X".format(mixed[0], mixed[1], mixed[2])
                if (contrastRatio(hex, bg) >= min) return hex
            }
            return if (towards == 0) "#000000" else "#FFFFFF"
        }

        /** True when the custom text colour is lighter or darker than chosen: it is below 4.5:1 as picked. */
        fun lowContrast(fg: String, bg: String): Boolean = contrastRatio(fg, bg) < MIN_CONTRAST
    }
}

/** A named set of every stored setting, applied in one tap (`novels.profiles`). */
data class NovelReaderProfile(val name: String, val settings: NovelReaderSettings)

object NovelReaderProfiles {
    private val CONTROL = Regex("[\\u0000-\\u001f\\u007f]")

    /** `novels.profiles`: at most 5, names trimmed and unique (case-insensitive), settings over the defaults. */
    fun parse(text: String?): List<NovelReaderProfile> {
        val array = runCatching { kotlinx.serialization.json.Json.parseToJsonElement(text.orEmpty()) }.getOrNull()
        if (array !is JsonArray) return emptyList()
        val seen = mutableSetOf<String>()
        val out = mutableListOf<NovelReaderProfile>()
        for (item in array) {
            if (out.size >= NovelReaderSettings.MAX_PROFILES) break
            val obj = item as? JsonObject ?: continue
            val name = (obj["name"] as? JsonPrimitive)?.takeIf { it.isString }?.contentOrNull ?: continue
            val clean = name.replace(CONTROL, "").trim().take(NovelReaderSettings.MAX_PROFILE_NAME)
            if (clean.isEmpty() || !seen.add(clean.lowercase())) continue
            out += NovelReaderProfile(clean, NovelReaderSettings.CONTRACT_DEFAULTS.apply(obj["settings"]))
        }
        return out
    }

    fun encode(profiles: List<NovelReaderProfile>): String = JsonArray(
        profiles.map {
            buildJsonObject {
                put("name", it.name)
                put("settings", it.settings.toJson())
            }
        },
    ).toString()

    fun canAdd(profiles: List<NovelReaderProfile>) = profiles.size < NovelReaderSettings.MAX_PROFILES
}

/** Where the reader page and the files it asks for live. */
object NovelWebHost {
    const val HOST = "appassets.androidplatform.net"
    const val ORIGIN = "https://$HOST"
    const val READER_URL = "$ORIGIN/app/reader.html"
    const val ASSET_DIR = "novel-reader"
    const val FONT_DIR = "novel-fonts"

    fun bookUrl(novelId: Long, href: String): String =
        "$ORIGIN/book/$novelId/" + href.substringBefore('#').split('/').joinToString("/") {
            android.net.Uri.encode(it)
        } + href.substringAfter('#', "").let { if (it.isEmpty()) "" else "#$it" }

    /** The novel id and zip path of a [bookUrl]. */
    fun parseBook(url: String): Pair<Long, String>? {
        if (!url.startsWith("$ORIGIN/book/")) return null
        val path = android.net.Uri.parse(url).path.orEmpty().removePrefix("/book/")
        val id = path.substringBefore('/').toLongOrNull() ?: return null
        return id to path.substringAfter('/', "")
    }
}
