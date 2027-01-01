package mihon.feature.sources.browse

import io.kotest.matchers.shouldBe
import mihon.feature.browse.modern.BrowseSection
import mihon.feature.browse.modern.SourceTileItem
import org.junit.jupiter.api.Test

class GroupedTilesTest {

    private val japanese = BrowseEntry(
        key = "media-2",
        name = "Moonlit",
        lang = "ja",
        target = BrowseTarget.Media(2),
        pinned = true,
        groupId = "moonlit",
        groupIds = listOf(1, 2, 3),
    )

    private fun tile(id: Long, lang: String) = SourceTileItem(id = id.toString(), name = "Moonlit ($lang)", lang = lang)

    @Test
    fun `a group shows once, as the language it opens in`() {
        val tiles = listOf(tile(1, "en"), tile(2, "ja"), tile(3, "fr"), tile(9, "de"))

        groupTiles(tiles, listOf(japanese)).map { listOf(it.id, it.name, it.lang, it.pinned) } shouldBe
            listOf(listOf("2", "Moonlit", "ja", true))
    }

    @Test
    fun `a group keeps one shelf, of the language it opens in`() {
        val sections = listOf(BrowseSection.SEARCH) + listOf(1L, 2L, 9L).map(BrowseSection::sourceShelf)

        groupSections(sections, listOf(japanese)) shouldBe
            listOf(BrowseSection.SEARCH, BrowseSection.sourceShelf(2))
    }
}
