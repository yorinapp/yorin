package mihon.feature.media.ui

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test

class MediaModesTest {

    @Test
    fun `the feature switch off always means manga`() {
        MediaModes.effective(enabled = false, remembered = MediaMode.ANIME, hidden = emptySet()) shouldBe
            MediaMode.MANGA
    }

    @Test
    fun `the remembered mode is used while it is visible`() {
        MediaModes.effective(true, MediaMode.MOVIES_TV, emptySet()) shouldBe MediaMode.MOVIES_TV
    }

    @Test
    fun `a hidden remembered mode falls back to the first visible one`() {
        MediaModes.effective(true, MediaMode.ANIME, setOf("ANIME")) shouldBe MediaMode.MANGA
        MediaModes.effective(true, MediaMode.MANGA, setOf("MANGA")) shouldBe MediaMode.ANIME
    }

    @Test
    fun `the last visible mode can't be hidden`() {
        val hidden = MediaModes.toggleHidden(setOf("MANGA", "ANIME"), MediaMode.MOVIES_TV)
        hidden shouldBe setOf("MANGA", "ANIME")
        MediaModes.visible(hidden) shouldBe listOf(MediaMode.MOVIES_TV)
    }

    @Test
    fun `toggling shows a hidden mode again`() {
        MediaModes.toggleHidden(setOf("ANIME"), MediaMode.ANIME) shouldBe emptySet()
        MediaModes.toggleHidden(emptySet(), MediaMode.ANIME) shouldBe setOf("ANIME")
    }

    @Test
    fun `anime and movies and tv never share kinds`() {
        (MediaMode.ANIME.kinds intersect MediaMode.MOVIES_TV.kinds) shouldBe emptySet()
        MediaMode.MANGA.isMedia shouldBe false
    }

    @Test
    fun `novels show only with their own switch`() {
        MediaModes.visible(emptySet()) shouldBe listOf(MediaMode.MANGA, MediaMode.ANIME, MediaMode.MOVIES_TV)
        MediaModes.visible(emptySet(), novelsEnabled = true).last() shouldBe MediaMode.NOVELS
        MediaModes.visible(emptySet(), mediaEnabled = false, novelsEnabled = true) shouldBe
            listOf(MediaMode.MANGA, MediaMode.NOVELS)
    }

    @Test
    fun `novels can be the only feature on`() {
        MediaModes.effective(false, MediaMode.NOVELS, emptySet(), novelsEnabled = true) shouldBe MediaMode.NOVELS
        MediaModes.effective(true, MediaMode.NOVELS, emptySet(), novelsEnabled = false) shouldBe MediaMode.MANGA
    }

    private val allOn = MediaModes.Flags(emptySet(), mediaEnabled = true, novelsEnabled = true)

    @Test
    fun `anime or movies on means the media flag is on`() {
        val off = MediaModes.Flags(setOf("ANIME", "MOVIES_TV"), mediaEnabled = false, novelsEnabled = false)
        MediaModes.on(off) shouldBe setOf(MediaMode.MANGA)
        val anime = MediaModes.setOn(off, MediaMode.ANIME, true)
        anime.mediaEnabled shouldBe true
        MediaModes.on(anime) shouldBe setOf(MediaMode.MANGA, MediaMode.ANIME)
    }

    @Test
    fun `turning on one media mode does not bring back the other`() {
        val off = MediaModes.Flags(emptySet(), mediaEnabled = false, novelsEnabled = false)
        val next = MediaModes.setOn(off, MediaMode.MOVIES_TV, true)
        MediaModes.on(next) shouldBe setOf(MediaMode.MANGA, MediaMode.MOVIES_TV)
    }

    @Test
    fun `both media modes off turns the media flag off`() {
        val one = MediaModes.setOn(allOn, MediaMode.ANIME, false)
        one.mediaEnabled shouldBe true
        val none = MediaModes.setOn(one, MediaMode.MOVIES_TV, false)
        none.mediaEnabled shouldBe false
        MediaModes.on(none) shouldBe setOf(MediaMode.MANGA, MediaMode.NOVELS)
    }

    @Test
    fun `books follow the novels flag and an on mode is not hidden`() {
        val off = MediaModes.setOn(allOn, MediaMode.NOVELS, false)
        off.novelsEnabled shouldBe false
        val back = MediaModes.setOn(off.copy(hidden = off.hidden + "NOVELS"), MediaMode.NOVELS, true)
        back.novelsEnabled shouldBe true
        back.hidden shouldBe emptySet()
    }

    @Test
    fun `manga off hides manga and on shows it`() {
        val off = MediaModes.setOn(allOn, MediaMode.MANGA, false)
        off.hidden shouldBe setOf("MANGA")
        MediaModes.setOn(off, MediaMode.MANGA, true).hidden shouldBe emptySet()
    }

    @Test
    fun `the last mode that is on stays on`() {
        val onlyBooks = MediaModes.Flags(setOf("MANGA", "ANIME", "MOVIES_TV"), false, true)
        MediaModes.on(onlyBooks) shouldBe setOf(MediaMode.NOVELS)
        MediaModes.canTurnOff(onlyBooks, MediaMode.NOVELS) shouldBe false
        MediaModes.setOn(onlyBooks, MediaMode.NOVELS, false) shouldBe onlyBooks
        MediaModes.canTurnOff(allOn, MediaMode.NOVELS) shouldBe true
    }

    @Test
    fun `turning a mode off keeps the others as they were`() {
        val next = MediaModes.setOn(allOn, MediaMode.ANIME, false)
        MediaModes.on(next) shouldBe setOf(MediaMode.MANGA, MediaMode.MOVIES_TV, MediaMode.NOVELS)
        MediaModes.setOn(next, MediaMode.ANIME, false) shouldBe next
    }

    @Test
    fun `the media switch of What's new shows both media modes again`() {
        val hiddenAll = MediaModes.Flags(setOf("ANIME", "MOVIES_TV"), false, false)
        val on = MediaModes.setMediaOn(hiddenAll, true)
        on.mediaEnabled shouldBe true
        MediaModes.on(on) shouldBe setOf(MediaMode.MANGA, MediaMode.ANIME, MediaMode.MOVIES_TV)
    }

    @Test
    fun `the What's new switches never turn off the last mode`() {
        val mediaOnly = MediaModes.Flags(setOf("MANGA"), true, false)
        MediaModes.canTurnOffMedia(mediaOnly) shouldBe false
        MediaModes.setMediaOn(mediaOnly, false) shouldBe mediaOnly
        MediaModes.canTurnOffMedia(allOn) shouldBe true
        MediaModes.on(MediaModes.setMediaOn(allOn, false)) shouldBe setOf(MediaMode.MANGA, MediaMode.NOVELS)
        val booksOnly = MediaModes.Flags(setOf("MANGA", "ANIME", "MOVIES_TV"), false, true)
        MediaModes.setNovelsOn(booksOnly, false) shouldBe booksOnly
        MediaModes.on(MediaModes.setNovelsOn(allOn, false)) shouldBe
            setOf(MediaMode.MANGA, MediaMode.ANIME, MediaMode.MOVIES_TV)
    }
}
