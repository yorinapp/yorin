package mihon.feature.media.ui.library

import io.kotest.matchers.shouldBe
import mihon.feature.media.ui.MediaMode
import org.junit.jupiter.api.Test

class MediaCategoriesModeTest {

    @Test
    fun `anime and movies use the media categories`() {
        MediaMode.ANIME.usesMediaCategories() shouldBe true
        MediaMode.MOVIES_TV.usesMediaCategories() shouldBe true
    }

    @Test
    fun `manga and novels do not use the media categories`() {
        MediaMode.MANGA.usesMediaCategories() shouldBe false
        MediaMode.NOVELS.usesMediaCategories() shouldBe false
    }

    @Test
    fun `only novels use the novel categories`() {
        MediaMode.entries.filter { it.usesNovelCategories() } shouldBe listOf(MediaMode.NOVELS)
    }

    @Test
    fun `only manga has the manga category list`() {
        MediaMode.entries.filter { it.usesMangaCategories() } shouldBe listOf(MediaMode.MANGA)
    }

    @Test
    fun `each mode opens its own editor`() {
        categoriesScreenFor(MediaMode.NOVELS)::class shouldBe NovelCategoriesScreen::class
        categoriesScreenFor(MediaMode.ANIME)::class shouldBe MediaCategoriesScreen::class
        categoriesScreenFor(MediaMode.MOVIES_TV)::class shouldBe MediaCategoriesScreen::class
    }
}
