package shiori.domain.novel.repository

import shiori.domain.novel.model.NovelAnnotation

/** Bookmarks with a location, highlights and notes of the novel reader (`docs/NOVELS_PLAN.md`, "Annotations"). */
interface NovelAnnotationRepository {

    /** A novel's annotations, oldest first; [chapterUrl] narrows them to one chapter. */
    suspend fun getByNovelId(novelId: Long, chapterUrl: String? = null): List<NovelAnnotation>

    /** In insert order, as a backup writes them. */
    suspend fun getForBackup(novelId: Long): List<NovelAnnotation>

    /**
     * Adds or updates an annotation and returns it as stored. With an id (not -1) that row is updated; without one
     * it upserts on (novel, chapter, locator, kind). Stamps `updatedAt` (and `createdAt` when new), clamps the colour
     * to 0..3 and cuts the text to 1000 code points.
     */
    suspend fun save(annotation: NovelAnnotation, now: Long = System.currentTimeMillis()): NovelAnnotation

    suspend fun delete(id: Long)

    /**
     * Merges backed-up annotations into [novelId] (`contracts/fixtures/novels/annotations`): unknown kinds or colours
     * and empty chapter urls or locators are skipped; the rest merge by (chapter url, locator, kind), the side with
     * the later `updatedAt` winning colour, text, note and `updatedAt` (a tie keeps the local row), and `createdAt`
     * keeping the earlier non-zero value. Runs in the caller's transaction. @return how many rows were added.
     */
    suspend fun restore(novelId: Long, annotations: List<NovelAnnotation>): Int
}
