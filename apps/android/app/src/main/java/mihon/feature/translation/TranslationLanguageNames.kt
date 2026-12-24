package mihon.feature.translation

import yorin.core.translation.TranslationLanguages
import java.util.Locale

/** A language's name in the app's language, falling back to the table's English name. */
object TranslationLanguageNames {
    fun name(code: String): String {
        val tag = when (code) {
            "zh-Hans" -> "zh-CN"
            "zh-Hant" -> "zh-TW"
            "fil" -> "fil"
            else -> code
        }
        val shown = Locale.forLanguageTag(tag).getDisplayName(Locale.getDefault())
        return if (shown.isBlank() || shown.equals(tag, true)) {
            TranslationLanguages.language(code)?.name ?: code
        } else {
            shown.replaceFirstChar { it.titlecase(Locale.getDefault()) }
        }
    }
}
