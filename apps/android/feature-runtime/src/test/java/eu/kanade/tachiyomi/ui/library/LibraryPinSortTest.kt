package eu.kanade.tachiyomi.ui.library

import io.kotest.matchers.shouldBe
import org.junit.jupiter.api.Test
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.model.Manga

class LibraryPinSortTest {

    private fun item(id: Long, pinnedAt: Long = 0) = LibraryItem(
        libraryManga = LibraryManga(
            manga = Manga.create().copy(id = id),
            categories = listOf(0),
            totalChapters = 0,
            readCount = 0,
            bookmarkCount = 0,
            latestUpload = null,
            chapterFetchedAt = null,
            lastRead = null,
        ),
        downloadCount = 0,
        unreadCount = 0,
        isLocal = false,
        sourceName = "",
        sourceLanguage = "",
        badges = LibraryItem.Badges(0, 0, false, ""),
        pinnedAt = pinnedAt,
    )

    @Test
    fun `pinned titles lead the sorted ids, the latest pin first, the rest in order`() {
        val items = listOf(item(1), item(2, 50), item(3), item(4, 90), item(5, 50)).associateBy { it.id }
        listOf(1L, 2L, 3L, 4L, 5L).pinnedFirst(items) shouldBe listOf(4L, 2L, 5L, 1L, 3L)
    }

    @Test
    fun `nothing pinned keeps the order`() {
        val items = listOf(item(1), item(2)).associateBy { it.id }
        listOf(2L, 1L).pinnedFirst(items) shouldBe listOf(2L, 1L)
    }
}
