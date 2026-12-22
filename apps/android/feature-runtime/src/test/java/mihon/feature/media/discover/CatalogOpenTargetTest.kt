package mihon.feature.media.discover

import io.kotest.matchers.shouldBe
import mihon.feature.media.discover.ui.CatalogOpenTarget
import org.junit.jupiter.api.Test
import shiori.domain.media.model.MediaSources

class CatalogOpenTargetTest {

    private val media = CatalogMedia(
        id = 154587,
        romaji = "Sousou no Frieren",
        english = "Frieren: Beyond Journey's End",
        cover = "https://img/c.jpg",
    )

    @Test
    fun `every list opens the AniList-backed detail like Search`() {
        val target = CatalogOpenTarget.of(media, englishTitles = false)
        target.sourceId shouldBe MediaSources.ANILIST_ID
        target.url shouldBe "anime/154587"
        target.title shouldBe "Sousou no Frieren"
        target.cover shouldBe "https://img/c.jpg"
    }

    @Test
    fun `english titles setting picks the English title`() {
        CatalogOpenTarget.of(media, englishTitles = true).title shouldBe "Frieren: Beyond Journey's End"
    }

    @Test
    fun `the target does not depend on installed sources`() {
        CatalogOpenTarget.of(media.copy(synonyms = emptyList(), idMal = null), false).url shouldBe "anime/154587"
    }
}
