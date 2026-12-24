package mihon.feature.translation

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore
import yorin.core.translation.TranslationConfig
import yorin.core.translation.TranslationLanguages
import java.util.Locale

/**
 * Settings › Translation. App-state keys, so the generic preference backup skips them: they travel as `translation.*`
 * keys of the backup extras instead ([mihon.feature.translation.TranslationSettingsBackup]). API keys are in
 * [TranslationKeys], never here.
 */
@Inject
@SingleIn(AppScope::class)
class TranslationPreferences(private val store: PreferenceStore) {
    private fun s(key: String, default: String) = store.getString(Preference.appStateKey("translation_$key"), default)
    private fun b(key: String, default: Boolean) =
        store.getBoolean(Preference.appStateKey("translation_$key"), default)
    private fun i(key: String, default: Int) = store.getInt(Preference.appStateKey("translation_$key"), default)

    val mode = s("mode", "online")
    val source = s("source", TranslationLanguages.AUTO)

    /** `""` = the app language. */
    val target = s("target", "")
    val provider = s("provider", "openai")
    val model = s("model", "")
    val baseUrl = s("base_url", "")
    val deviceModel = s("device_model", "")
    val subtitlesSelectWhenReady = b("subtitles_select_when_ready", true)
    val subtitlesSaveWithDownloads = b("subtitles_save_with_downloads", true)
    val booksShow = s("books_show", "translated")
    val booksAhead = i("books_ahead", 3)
    val mangaOcr = s("manga_ocr", "accurate")
    val mangaMinConfidence = store.getFloat(Preference.appStateKey("translation_manga_min_confidence"), 0.5f)
    val mangaFont = s("manga_font", "")
    val mangaTextCase = s("manga_text_case", "auto")
    val mangaAhead = i("manga_ahead", 2)

    /** Device-only, not in backups: a fixed lettering size in points on a phone-wide page (0 = like the original). */
    val mangaSize = i("manga_size", 0)

    /** Device-only: `page` letters in the page's own colours and outline, `plain` in black or white. */
    val mangaColors = s("manga_colors", "page")
    val mangaBlur = b("manga_blur", false)
    val mangaShowOriginal = b("manga_show_original", false)

    /** The target language code in use: the setting, or the app language. */
    fun effectiveTarget(): String = target.get().ifEmpty {
        TranslationLanguages.appTarget(Locale.getDefault().toLanguageTag())
    }

    /** The config for a run with the defaults; the key is filled in for My AI key. */
    fun config(
        keys: TranslationKeys,
        mode: String = this.mode.get(),
        source: String = this.source.get(),
        target: String = effectiveTarget(),
        deviceModel: String = "",
    ) =
        TranslationConfig(
            mode = mode,
            source = source,
            target = target,
            provider = provider.get(),
            model = model.get(),
            baseUrl = baseUrl.get(),
            key = if (mode == "key") keys.get(provider.get()).orEmpty() else "",
            deviceModel = deviceModel,
        )
}
