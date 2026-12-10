package shiori.data.novel

import io.kotest.matchers.shouldBe
import kotlinx.coroutines.test.runTest
import org.junit.jupiter.api.Test
import shiori.domain.novel.model.NovelIds
import shiori.domain.novel.model.NovelKind

/** The kind a novel gets when account sync creates it from another device's library row (`novel_kind`). */
class AccountNovelSourceTest {

    private suspend fun created(source: AccountNovelSource, sourceId: Long, url: String): AccountNovelSource.Title =
        source.title(sourceId, url)!!

    @Test
    fun `the row's own kind wins`() = runTest {
        val source = AccountNovelSource(inMemoryNovelDatabase())
        source.insert(11, "/n/1", "A", null, 1, novelKind = "light")
        source.insert(11, "/n/2", "B", null, 1, novelKind = "book")
        source.insert(12, "sha256:ab", "C", null, 1, novelKind = "web")
        created(source, 11, "/n/1").kind shouldBe NovelKind.LIGHT.value
        created(source, 11, "/n/2").kind shouldBe NovelKind.BOOK.value
        created(source, 12, "sha256:ab").kind shouldBe NovelKind.WEB.value
    }

    @Test
    fun `local books, Gutenberg and OPDS servers are books`() = runTest {
        val source = AccountNovelSource(inMemoryNovelDatabase())
        val hash = "ab".repeat(32)
        val opds = 4_242_000_111L
        source.insert(NovelIds.LOCAL_SOURCE_ID, "sha256:$hash", "A", null, 1)
        source.insert(NovelIds.GUTENBERG_SOURCE_ID, "1342", "B", null, 1)
        source.insert(opds, "urn:uuid:1", "C", null, 1, bookSources = setOf(opds))
        created(source, NovelIds.LOCAL_SOURCE_ID, "sha256:$hash").kind shouldBe NovelKind.BOOK.value
        created(source, NovelIds.GUTENBERG_SOURCE_ID, "1342").kind shouldBe NovelKind.BOOK.value
        created(source, opds, "urn:uuid:1").kind shouldBe NovelKind.BOOK.value
    }

    @Test
    fun `a source keeps the kind its other novels have`() = runTest {
        val source = AccountNovelSource(inMemoryNovelDatabase())
        source.insert(21, "/a", "A", null, 1, novelKind = "light")
        source.insert(21, "/b", "B", null, 1)
        source.insert(22, "/c", "C", null, 1)
        created(source, 21, "/b").kind shouldBe NovelKind.LIGHT.value
        created(source, 22, "/c").kind shouldBe NovelKind.WEB.value
    }

    @Test
    fun `inference rules`() {
        NovelIds.syncKind("BOOK", 1, "x") shouldBe NovelKind.BOOK
        NovelIds.syncKind("nonsense", 1, "x") shouldBe NovelKind.WEB
        NovelIds.syncKind(null, 1, "sha256:ab") shouldBe NovelKind.BOOK
        NovelIds.syncKind(null, 1, "x", siblingKind = NovelKind.LIGHT) shouldBe NovelKind.LIGHT
        NovelKind.entries.forEach { NovelKind.fromSyncName(it.syncName) shouldBe it }
    }
}
