package yorin.core.translation

import kotlin.math.floor

/** A backed-up setting value, as `ShioriExtras.Setting` carries it. */
sealed interface TranslationSettingValue {
    data class Bool(val value: Boolean) : TranslationSettingValue
    data class Int64(val value: Long) : TranslationSettingValue
    data class Double(val value: kotlin.Double) : TranslationSettingValue
    data class Text(val value: String) : TranslationSettingValue
}

/** Translation settings in backups: `translation.*` keys in `ShioriExtras` field 5 (README, "Backup"). */
object TranslationSettings {
    sealed interface Kind {
        data class Bool(val default: Boolean) : Kind
        data class Int64(val min: Long, val max: Long, val default: Long) : Kind
        data class Double(
            val min: kotlin.Double,
            val max: kotlin.Double,
            val step: kotlin.Double,
            val default: kotlin.Double,
        ) : Kind
        data class Choice(val values: List<String>, val default: String) : Kind
        data class Text(val default: String) : Kind
    }

    val keys: List<Pair<String, Kind>> = listOf(
        "translation.mode" to Kind.Choice(listOf("online", "device", "key"), "online"),
        "translation.source" to Kind.Text("auto"),
        "translation.target" to Kind.Text(""),
        "translation.provider" to Kind.Text("openai"),
        "translation.model" to Kind.Text(""),
        "translation.baseUrl" to Kind.Text(""),
        "translation.deviceModel" to Kind.Text(""),
        "translation.subtitles.selectWhenReady" to Kind.Bool(true),
        "translation.subtitles.saveWithDownloads" to Kind.Bool(true),
        "translation.books.show" to Kind.Choice(listOf("translated", "original", "both"), "translated"),
        "translation.books.ahead" to Kind.Int64(1, 10, 3),
        "translation.manga.ocr" to Kind.Choice(listOf("fast", "accurate"), "accurate"),
        "translation.manga.minConfidence" to Kind.Double(0.0, 1.0, 0.05, 0.5),
        "translation.manga.font" to Kind.Text(""),
        "translation.manga.textCase" to Kind.Choice(listOf("auto", "upper", "normal"), "auto"),
        "translation.manga.ahead" to Kind.Int64(0, 5, 2),
        "translation.manga.showOriginal" to Kind.Bool(false),
    )

    private fun textOk(key: String, v: String): Boolean {
        val n = TranslationText.length(v)
        return when (key) {
            "translation.source" -> v == TranslationLanguages.AUTO || TranslationLanguages.language(v) != null
            "translation.target" -> v.isEmpty() || TranslationLanguages.language(v) != null
            "translation.provider" -> TranslationProviders.all.any { it.mode == "key" && it.id == v }
            "translation.baseUrl" -> {
                val l = v.lowercase()
                v.isEmpty() || ((l.startsWith("http://") || l.startsWith("https://")) && n <= 500)
            }
            "translation.manga.font" -> n <= 100
            else -> n <= 200
        }
    }

    private fun snap(kind: Kind.Double, d: Double): TranslationSettingValue {
        val v = d.coerceIn(kind.min, kind.max)
        return TranslationSettingValue.Double(kind.min + floor((v - kind.min) / kind.step + 0.5) * kind.step)
    }

    /** The value to apply after a restore; null when the key isn't a translation setting (skip it). */
    fun normalize(
        key: String,
        value: TranslationSettingValue,
        current: TranslationSettingValue,
    ): TranslationSettingValue? {
        val kind = keys.firstOrNull { it.first == key }?.second ?: return null
        return when {
            kind is Kind.Bool && value is TranslationSettingValue.Bool -> value
            kind is Kind.Int64 && value is TranslationSettingValue.Int64 ->
                TranslationSettingValue.Int64(value.value.coerceIn(kind.min, kind.max))
            kind is Kind.Double && value is TranslationSettingValue.Double -> snap(kind, value.value)
            kind is Kind.Double && value is TranslationSettingValue.Int64 -> snap(kind, value.value.toDouble())
            kind is Kind.Choice && value is TranslationSettingValue.Text -> {
                val v = TranslationText.trim(value.value)
                if (v in kind.values) TranslationSettingValue.Text(v) else current
            }
            kind is Kind.Text && value is TranslationSettingValue.Text -> {
                val v = TranslationText.trim(value.value)
                if (textOk(key, v)) TranslationSettingValue.Text(v) else current
            }
            else -> current
        }
    }
}
