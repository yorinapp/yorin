package eu.kanade.tachiyomi.data.backup.novels

import eu.kanade.tachiyomi.data.backup.models.BackupMediaSetting
import io.kotest.matchers.shouldBe
import mihon.feature.novels.NovelReaderSettings
import org.junit.jupiter.api.Test

class NovelSettingsBackupTest {

    private val defaults = NovelReaderSettings.CONTRACT_DEFAULTS

    @Test
    fun `settings round trip as novels keys with the old ones alongside`() {
        val settings = defaults.with("theme", "custom").with("customBg", "#112233").with("fontSize", 22)
            .with("lineSpacing", 1.75).with("align", "justify").with("marginH", 54).with("columns", "auto")
            .with("ttsVoice", "voice.one")
        val keys = NovelSettingsBackup.toSettings(settings, profiles = "[]")
        val names = keys.map { it.key }
        names.containsAll(NovelReaderSettings.SETTINGS.map { "novels.${it.key}" }) shouldBe true
        keys.first { it.key == "novels.justify" }.bool shouldBe true
        keys.first { it.key == "novels.margin" }.string shouldBe "l"
        keys.first { it.key == "novels.fontSize" }.sint64 shouldBe 22L
        keys.first { it.key == "novels.lineSpacing" }.double shouldBe 1.75
        keys.first { it.key == "novels.profiles" }.string shouldBe "[]"
        NovelSettingsBackup.fromSettings(keys, NovelReaderSettings.INITIAL) shouldBe settings
    }

    @Test
    fun `old keys are read first and the new ones win`() {
        val applied = NovelSettingsBackup.fromSettings(
            listOf(
                BackupMediaSetting(key = "novels.justify", bool = true),
                BackupMediaSetting(key = "novels.margin", string = "s"),
                BackupMediaSetting(key = "novels.marginH", sint64 = 40),
                BackupMediaSetting(key = "novels.align", string = "start"),
            ),
            defaults,
        )!!
        applied.int("marginH") shouldBe 40
        applied.string("align") shouldBe "start"
    }

    @Test
    fun `unknown and invalid keys keep the current value, other keys are skipped`() {
        val base = defaults.with("fontSize", 20)
        NovelSettingsBackup.fromSettings(
            listOf(BackupMediaSetting(key = "desktop.theme", string = "dark")),
            base,
        ) shouldBe null
        val applied = NovelSettingsBackup.fromSettings(
            listOf(
                BackupMediaSetting(key = "novels.theme", string = "neon"),
                BackupMediaSetting(key = "novels.fontSize", sint64 = 99),
                BackupMediaSetting(key = "novels.lineSpacing", double = 1.62),
                BackupMediaSetting(key = "novels.future", string = "x"),
            ),
            base,
        )!!
        applied.string("theme") shouldBe "paper"
        applied.fontSize shouldBe 40
        applied.double("lineSpacing") shouldBe 1.6
    }
}
