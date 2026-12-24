package mihon.feature.translation

import eu.kanade.tachiyomi.data.backup.models.BackupMediaSetting
import org.junit.jupiter.api.Assertions.assertEquals
import org.junit.jupiter.api.Assertions.assertTrue
import org.junit.jupiter.api.Test
import tachiyomi.core.common.preference.InMemoryPreferenceStore

class TranslationSettingsBackupTest {
    private fun prefs() = TranslationPreferences(InMemoryPreferenceStore())

    @Test
    fun writesEveryContractKeyWithItsDefault() {
        val settings = TranslationSettingsBackup(prefs()).toSettings()
        assertEquals(17, settings.size)
        assertEquals("online", settings.first { it.key == "translation.mode" }.string)
        assertEquals(3L, settings.first { it.key == "translation.books.ahead" }.sint64)
        assertEquals(0.5, settings.first { it.key == "translation.manga.minConfidence" }.double)
        assertEquals(true, settings.first { it.key == "translation.subtitles.selectWhenReady" }.bool)
    }

    @Test
    fun restoreClampsAndSkipsWhatTheContractRejects() {
        val p = prefs()
        TranslationSettingsBackup(p).restore(
            listOf(
                BackupMediaSetting(key = "translation.mode", string = "key"),
                BackupMediaSetting(key = "translation.provider", string = "google"),
                BackupMediaSetting(key = "translation.books.ahead", sint64 = 99),
                BackupMediaSetting(key = "translation.manga.minConfidence", double = 0.52),
                BackupMediaSetting(key = "translation.baseUrl", string = "ftp://x"),
                BackupMediaSetting(key = "novels.theme", string = "x"),
            ),
        )
        assertEquals("key", p.mode.get())
        assertEquals("openai", p.provider.get())
        assertEquals(10, p.booksAhead.get())
        assertTrue(kotlin.math.abs(p.mangaMinConfidence.get() - 0.5f) < 1e-6)
        assertEquals("", p.baseUrl.get())
    }
}
