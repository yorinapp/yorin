package yorin.core.translation

/** The language table (`languages.json`) and the app-language default (README, "Languages"). */
data class TranslationLanguage(
    val code: String,
    val name: String,
    val google: String,
    val deeplSource: String?,
    val deeplTarget: String?,
    val rtl: Boolean = false,
    /** The name in the LLM prompt when it differs from [name] (`Serbian (Latin script)`). */
    val promptName: String? = null,
    /** The script Yorin writes the output in (`Latn` for `sr-Latn`, via [TranslationLanguages.serbianLatin]). */
    val script: String? = null,
)

object TranslationLanguages {
    /** "Detect". */
    const val AUTO = "auto"
    const val AUTO_SOURCE_NAME = "the source language"

    val all: List<TranslationLanguage> = listOf(
        TranslationLanguage("ar", "Arabic", "ar", "AR", "AR", true),
        TranslationLanguage("bg", "Bulgarian", "bg", "BG", "BG"),
        TranslationLanguage("bn", "Bengali", "bn", null, null),
        TranslationLanguage("ca", "Catalan", "ca", null, null),
        TranslationLanguage("cs", "Czech", "cs", "CS", "CS"),
        TranslationLanguage("da", "Danish", "da", "DA", "DA"),
        TranslationLanguage("de", "German", "de", "DE", "DE"),
        TranslationLanguage("el", "Greek", "el", "EL", "EL"),
        TranslationLanguage("en", "English", "en", "EN", "EN-US"),
        TranslationLanguage("es", "Spanish", "es", "ES", "ES"),
        TranslationLanguage("et", "Estonian", "et", "ET", "ET"),
        TranslationLanguage("fa", "Persian", "fa", null, null, true),
        TranslationLanguage("fi", "Finnish", "fi", "FI", "FI"),
        TranslationLanguage("fil", "Filipino", "tl", null, null),
        TranslationLanguage("fr", "French", "fr", "FR", "FR"),
        TranslationLanguage("he", "Hebrew", "iw", null, null, true),
        TranslationLanguage("hi", "Hindi", "hi", null, null),
        TranslationLanguage("hr", "Croatian", "hr", null, null),
        TranslationLanguage("hu", "Hungarian", "hu", "HU", "HU"),
        TranslationLanguage("id", "Indonesian", "id", "ID", "ID"),
        TranslationLanguage("it", "Italian", "it", "IT", "IT"),
        TranslationLanguage("ja", "Japanese", "ja", "JA", "JA"),
        TranslationLanguage("ko", "Korean", "ko", "KO", "KO"),
        TranslationLanguage("lt", "Lithuanian", "lt", "LT", "LT"),
        TranslationLanguage("lv", "Latvian", "lv", "LV", "LV"),
        TranslationLanguage("ms", "Malay", "ms", null, null),
        TranslationLanguage("nb", "Norwegian Bokmål", "no", "NB", "NB"),
        TranslationLanguage("nl", "Dutch", "nl", "NL", "NL"),
        TranslationLanguage("pl", "Polish", "pl", "PL", "PL"),
        TranslationLanguage("pt", "Portuguese", "pt", "PT", "PT-BR"),
        TranslationLanguage("pt-PT", "Portuguese (Portugal)", "pt-PT", "PT", "PT-PT"),
        TranslationLanguage("ro", "Romanian", "ro", "RO", "RO"),
        TranslationLanguage("ru", "Russian", "ru", "RU", "RU"),
        TranslationLanguage("sk", "Slovak", "sk", "SK", "SK"),
        TranslationLanguage("sl", "Slovenian", "sl", "SL", "SL"),
        TranslationLanguage("sr", "Serbian", "sr", null, null),
        TranslationLanguage(
            "sr-Latn",
            "Serbian (Latin)",
            "sr",
            null,
            null,
            promptName = "Serbian (Latin script)",
            script = "Latn",
        ),
        TranslationLanguage("sv", "Swedish", "sv", "SV", "SV"),
        TranslationLanguage("th", "Thai", "th", null, null),
        TranslationLanguage("tr", "Turkish", "tr", "TR", "TR"),
        TranslationLanguage("uk", "Ukrainian", "uk", "UK", "UK"),
        TranslationLanguage("ur", "Urdu", "ur", null, null, true),
        TranslationLanguage("vi", "Vietnamese", "vi", null, null),
        TranslationLanguage("zh-Hans", "Chinese (Simplified)", "zh-CN", "ZH", "ZH-HANS"),
        TranslationLanguage("zh-Hant", "Chinese (Traditional)", "zh-TW", "ZH", "ZH-HANT"),
    )

    fun language(code: String): TranslationLanguage? = all.firstOrNull { it.code == code }

    /** The prompt's name: the English name, or "the source language" for `auto`. */
    fun promptName(code: String): String =
        if (code == AUTO) AUTO_SOURCE_NAME else language(code)?.let { it.promptName ?: it.name } ?: code

    /** The code without its script (`sr-Latn` → `sr`), for engines that only know the language (on-device ones). */
    fun baseCode(code: String): String =
        if (language(code)?.script != null && '-' in code) code.substringBefore('-') else code

    /** Every engine's output for [target]: [serbianLatin] when the target is written in Latin (`sr-Latn`). */
    fun scriptOutput(text: String, target: String): String =
        if (language(target)?.script == "Latn") serbianLatin(text) else text

    private val serbianMap: Map<Int, String> = run {
        val upper = "АБВГДЂЕЖЗИЈКЛЉМНЊОПРСТЋУФХЦЧЏШ"
        val latin = listOf(
            "A", "B", "V", "G", "D", "Đ", "E", "Ž", "Z", "I", "J", "K", "L", "Lj", "M", "N", "Nj", "O", "P", "R", "S",
            "T", "Ć", "U", "F", "H", "C", "Č", "Dž", "Š",
        )
        buildMap {
            upper.forEachIndexed { i, c ->
                put(c.code, latin[i])
                put(c.lowercaseChar().code, latin[i].lowercase())
            }
        }
    }

    /** Serbian Cyrillic to Gaj's Latin (README, "Serbian (Latin)"); everything else is left as it is. */
    fun serbianLatin(text: String): String {
        val cps = text.codePoints().toArray()
        if (cps.none { it in serbianMap }) return text
        fun cp(i: Int): String? = if (i in cps.indices) String(Character.toChars(cps[i])) else null
        fun upper(i: Int): Boolean = cp(i)?.let { it.lowercase() != it } ?: false
        fun cased(i: Int): Boolean = cp(i)?.let { it.lowercase() != it || it.uppercase() != it } ?: false
        val out = StringBuilder(text.length + 8)
        for (i in cps.indices) {
            val c = cps[i]
            var r = serbianMap[c]
            if (r == null) {
                out.appendCodePoint(c)
                continue
            }
            if (r.length == 2 && (c == 'Љ'.code || c == 'Њ'.code || c == 'Џ'.code) &&
                (upper(i + 1) || (!cased(i + 1) && upper(i - 1)))
            ) {
                r = r.uppercase()
            }
            out.append(r)
        }
        return out.toString()
    }

    /** Google's code; `auto` stays `auto`. */
    fun googleCode(code: String): String = if (code == AUTO) AUTO else language(code)?.google ?: code

    private val aliases = mapOf("iw" to "he", "tl" to "fil", "no" to "nb", "nn" to "nb", "in" to "id")

    /** The default target for an app locale such as `pt-BR` or `zh_Hant_TW`. */
    fun appTarget(locale: String): String {
        val loc = TranslationText.trim(locale).replace('_', '-')
        if (loc.isEmpty()) return "en"
        val low = loc.lowercase()
        all.firstOrNull { it.code.lowercase() == low }?.let { return it.code }
        val parts = low.split("-")
        if (parts[0] == "zh") return if (parts.any { it in setOf("hant", "tw", "hk", "mo") }) "zh-Hant" else "zh-Hans"
        if (parts[0] == "sr") return if ("latn" in parts) "sr-Latn" else "sr"
        val base = aliases[parts[0]] ?: parts[0]
        return all.firstOrNull { it.code.lowercase() == base }?.code ?: "en"
    }
}
