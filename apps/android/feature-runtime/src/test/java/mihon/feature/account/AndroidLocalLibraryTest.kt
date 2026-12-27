package mihon.feature.account

import io.kotest.matchers.shouldBe
import kotlinx.serialization.json.jsonPrimitive
import org.junit.jupiter.api.Test

class AndroidLocalLibraryTest {

    private fun data(novelKind: String?) = AndroidLocalLibrary.libraryData(
        title = "The Quiet Tower",
        cover = null,
        sourceId = 3635821895227388696,
        url = "/novel/the-quiet-tower/",
        favorite = true,
        categories = emptyList(),
        externalIds = emptyMap(),
        addedAt = 1,
        novelKind = novelKind,
    )

    @Test
    fun `a novel row carries its kind, other rows don't`() {
        data("light")["novel_kind"]?.jsonPrimitive?.content shouldBe "light"
        data(null).containsKey("novel_kind") shouldBe false
    }
}
