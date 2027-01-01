package mihon.feature.whatsnew

import eu.kanade.tachiyomi.BuildConfig
import io.kotest.matchers.ints.shouldBeGreaterThanOrEqual
import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

/**
 * Every release needs a What's new entry: add one to `notesByVersion` (WhatsNewSheet.kt) for the release's
 * versionCode, or the update shows nothing. The newest entry may be ahead of the current versionCode (it is written
 * before the release bumps it) but never behind.
 */
class WhatsNewNotesTest {

    private val versions = notesByVersion.map { it.first }

    @Test
    fun `the current release has a What's new entry`() {
        versions.max() shouldBeGreaterThanOrEqual BuildConfig.VERSION_CODE
    }

    @Test
    fun `entries are unique, oldest first and never empty`() {
        versions shouldBe versions.distinct().sorted()
        notesByVersion.all { it.second.isNotEmpty() } shouldBe true
    }

    @Test
    fun `an update from 64 opens with the accounts showcase`() {
        whatsNewVersions(sinceVersion = 64, all = listOf(63, ACCOUNTS_SHOWCASE_VERSION)) shouldBe
            listOf(ACCOUNTS_SHOWCASE_VERSION)
        (ACCOUNTS_SHOWCASE_VERSION in versions) shouldBe true
    }

    @Test
    fun `an update from before accounts shows the TV release too`() {
        whatsNewVersions(sinceVersion = 62, all = listOf(58, 63, ACCOUNTS_SHOWCASE_VERSION)) shouldBe
            listOf(ACCOUNTS_SHOWCASE_VERSION, 63)
        shouldShowWhatsNew(seenVersion = 64, currentVersion = 65, onboarded = true) shouldBe true
    }

    @Test
    fun `an update from 65 shows the final app ID notes as a list`() {
        whatsNewVersions(sinceVersion = 65) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74,
                73, 72, 71, 70, 69, 68, 67, 66,
            )
        notesByVersion.first { it.first == 66 }.second.size shouldBe 4
    }

    @Test
    fun `an update from 66 shows only the first-launch fix`() {
        whatsNewVersions(sinceVersion = 66) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74, 73,
                72, 71, 70,
                69,
                68, 67,
            )
    }

    @Test
    fun `an update from 67 shows Find repositories and the closed beta`() {
        whatsNewVersions(sinceVersion = 67) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74, 73,
                72, 71, 70,
                69,
                68,
            )
        notesByVersion.first { it.first == 68 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 68 shows torrent streaming, servers, hub, live results, search, seasons, subtitles, fixes`() {
        whatsNewVersions(sinceVersion = 68) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74, 73,
                72, 71, 70,
                69,
            )
        notesByVersion.first { it.first == 69 }.second.size shouldBe 13
    }

    @Test
    fun `an update from 69 shows Aniyomi extensions, category layouts, Show in library and repository links`() {
        whatsNewVersions(sinceVersion = 69) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74,
                73, 72, 71, 70,
            )
        notesByVersion.first { it.first == 70 }.second.size shouldBe 5
    }

    @Test
    fun `an update from 70 shows the library and extension install fixes`() {
        whatsNewVersions(sinceVersion = 70) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74,
                73, 72,
                71,
            )
        notesByVersion.first { it.first == 71 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 71 shows Manage sources`() {
        whatsNewVersions(sinceVersion = 71) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74,
                73, 72,
            )
        notesByVersion.first { it.first == 72 }.second.size shouldBe 1
    }

    @Test
    fun `an update from 72 shows Novels and the rest of 0_22_13`() {
        whatsNewVersions(sinceVersion = 72) shouldBe
            listOf(
                100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74, 73,
            )
        notesByVersion.first { it.first == 73 }.second.size shouldBe 6
    }

    @Test
    fun `an update from 73 shows Novels is now Books`() {
        whatsNewVersions(sinceVersion = 73) shouldBe
            listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75, 74)
        notesByVersion.first { it.first == 74 }.second.size shouldBe 1
    }

    @Test
    fun `an update from 74 shows the customizable title pages`() {
        whatsNewVersions(sinceVersion = 74) shouldBe
            listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76, 75)
        notesByVersion.first { it.first == 75 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 75 shows Browse and Modes`() {
        whatsNewVersions(sinceVersion = 75) shouldBe
            listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77, 76)
        notesByVersion.first { it.first == 76 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 76 shows removing a server`() {
        whatsNewVersions(sinceVersion = 76) shouldBe listOf(
            100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78, 77,
        )
        notesByVersion.first { it.first == 77 }.second.size shouldBe 1
    }

    @Test
    fun `an update from 77 shows uninstalling extensions`() {
        whatsNewVersions(sinceVersion = 77) shouldBe listOf(
            100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83, 80, 79, 78,
        )
        notesByVersion.first { it.first == 78 }.second.size shouldBe 1
    }

    @Test
    fun `an update from 80 shows CloudStream, Stremio, Yorin Server, library display, Contributors and fixes`() {
        whatsNewVersions(sinceVersion = 80) shouldBe listOf(
            100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84, 83,
        )
        notesByVersion.first { it.first == 83 }.second.size shouldBe 6
    }

    @Test
    fun `an update from 83 shows the book reader, novel trackers and fixes`() {
        whatsNewVersions(sinceVersion = 83) shouldBe listOf(
            100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85, 84,
        )
        notesByVersion.first { it.first == 84 }.second.size shouldBe 4
    }

    @Test
    fun `an update from 84 shows the add-on update, novel tracker logos and WebView`() {
        whatsNewVersions(sinceVersion = 84) shouldBe listOf(
            100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86, 85,
        )
        notesByVersion.first { it.first == 85 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 85 shows source icons, CloudStream for anime and the fixes`() {
        whatsNewVersions(sinceVersion = 85) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87, 86)
        notesByVersion.first { it.first == 86 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 86 shows the novel theme, Update all and the add-on install`() {
        whatsNewVersions(sinceVersion = 86) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88, 87)
        notesByVersion.first { it.first == 87 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 87 shows the add-on install fix and Remove repository`() {
        whatsNewVersions(sinceVersion = 87) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89, 88)
        notesByVersion.first { it.first == 88 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 88 shows the add-on update fixes`() {
        whatsNewVersions(sinceVersion = 88) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90, 89)
        notesByVersion.first { it.first == 89 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 89 shows more time to find links`() {
        whatsNewVersions(sinceVersion = 89) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91, 90)
        notesByVersion.first { it.first == 90 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 90 shows the mode categories fix`() {
        whatsNewVersions(sinceVersion = 90) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92, 91)
        notesByVersion.first { it.first == 91 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 91 shows the hotfix notes`() {
        whatsNewVersions(sinceVersion = 91) shouldBe listOf(100, 99, 98, 97, 96, 95, 94, 93, 92)
        notesByVersion.first { it.first == 92 }.second.size shouldBe 4
    }

    @Test
    fun `an update from 93 shows the fixes`() {
        whatsNewVersions(sinceVersion = 93) shouldBe listOf(100, 99, 98, 97, 96, 95, 94)
        notesByVersion.first { it.first == 94 }.second.size shouldBe 3
    }

    @Test
    fun `an update from 94 shows page width and the simpler Play`() {
        whatsNewVersions(sinceVersion = 94) shouldBe listOf(100, 99, 98, 97, 96, 95)
        notesByVersion.first { it.first == 95 }.second.size shouldBe 2
    }

    @Test
    fun `an update from 95 shows downloads, backups, sources and streaming`() {
        whatsNewVersions(sinceVersion = 95) shouldBe listOf(100, 99, 98, 97, 96)
        notesByVersion.first { it.first == 96 }.second.size shouldBe 4
    }
}
