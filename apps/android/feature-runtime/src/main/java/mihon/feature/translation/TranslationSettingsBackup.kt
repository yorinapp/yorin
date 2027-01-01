package mihon.feature.translation

import eu.kanade.tachiyomi.data.backup.models.BackupMediaSetting
import tachiyomi.core.common.preference.Preference
import yorin.core.translation.TranslationSettingValue
import yorin.core.translation.TranslationSettings

/**
 * The `translation.*` keys of the backup's settings (`ShioriExtras` field 5), with the names, ranges and clamping of
 * `contracts/fixtures/translation/backup-keys.json`. API keys, the cache and models are never in a backup.
 */
class TranslationSettingsBackup(private val p: TranslationPreferences) {
    private class Entry(val get: () -> TranslationSettingValue, val set: (TranslationSettingValue) -> Unit)

    private fun text(pref: Preference<String>) = Entry(
        { TranslationSettingValue.Text(pref.get()) },
        { (it as? TranslationSettingValue.Text)?.let { v -> pref.set(v.value) } },
    )

    private fun bool(pref: Preference<Boolean>) = Entry(
        { TranslationSettingValue.Bool(pref.get()) },
        { (it as? TranslationSettingValue.Bool)?.let { v -> pref.set(v.value) } },
    )

    private fun int(pref: Preference<Int>) = Entry(
        { TranslationSettingValue.Int64(pref.get().toLong()) },
        { (it as? TranslationSettingValue.Int64)?.let { v -> pref.set(v.value.toInt()) } },
    )

    private fun float(pref: Preference<Float>) = Entry(
        { TranslationSettingValue.Double(pref.get().toDouble()) },
        { (it as? TranslationSettingValue.Double)?.let { v -> pref.set(v.value.toFloat()) } },
    )

    private val entries: Map<String, Entry> = mapOf(
        "translation.mode" to text(p.mode),
        "translation.source" to text(p.source),
        "translation.target" to text(p.target),
        "translation.provider" to text(p.provider),
        "translation.model" to text(p.model),
        "translation.baseUrl" to text(p.baseUrl),
        "translation.deviceModel" to text(p.deviceModel),
        "translation.subtitles.selectWhenReady" to bool(p.subtitlesSelectWhenReady),
        "translation.subtitles.saveWithDownloads" to bool(p.subtitlesSaveWithDownloads),
        "translation.books.show" to text(p.booksShow),
        "translation.books.ahead" to int(p.booksAhead),
        "translation.manga.ocr" to text(p.mangaOcr),
        "translation.manga.minConfidence" to float(p.mangaMinConfidence),
        "translation.manga.font" to text(p.mangaFont),
        "translation.manga.textCase" to text(p.mangaTextCase),
        "translation.manga.ahead" to int(p.mangaAhead),
        "translation.manga.showOriginal" to bool(p.mangaShowOriginal),
    )

    fun toSettings(): List<BackupMediaSetting> = TranslationSettings.keys.mapNotNull { (key, _) ->
        when (val v = entries[key]?.get?.invoke()) {
            is TranslationSettingValue.Bool -> BackupMediaSetting(key = key, bool = v.value)
            is TranslationSettingValue.Int64 -> BackupMediaSetting(key = key, sint64 = v.value)
            is TranslationSettingValue.Double -> BackupMediaSetting(key = key, double = v.value)
            is TranslationSettingValue.Text -> BackupMediaSetting(key = key, string = v.value)
            null -> null
        }
    }

    /** Applies the `translation.*` keys of [settings]; unknown or invalid values leave the setting as it is. */
    fun restore(settings: List<BackupMediaSetting>) {
        for (s in settings) {
            val entry = entries[s.key] ?: continue
            val value = when {
                s.bool != null -> TranslationSettingValue.Bool(s.bool)
                s.sint64 != null -> TranslationSettingValue.Int64(s.sint64)
                s.double != null -> TranslationSettingValue.Double(s.double)
                s.string != null -> TranslationSettingValue.Text(s.string)
                else -> continue
            }
            val applied = TranslationSettings.normalize(s.key, value, entry.get()) ?: continue
            entry.set(applied)
        }
    }
}
