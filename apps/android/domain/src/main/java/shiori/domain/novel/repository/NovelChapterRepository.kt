package shiori.domain.novel.repository

import kotlinx.coroutines.flow.Flow
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.model.NovelHistory
import shiori.domain.novel.model.NovelProgress
import shiori.domain.novel.model.NovelRecent

interface NovelChapterRepository {

    suspend fun getById(id: Long): NovelChapter?

    /** In source order. */
    suspend fun getByNovelId(novelId: Long): List<NovelChapter>

    fun getByNovelIdAsFlow(novelId: Long): Flow<List<NovelChapter>>

    /**
     * Stores the chapter list a source returned, in its order. New chapters get `date_fetch` = [now]; known ones
     * (same url) keep their read state and locator and take the source's name, numbers and upload date; chapters the
     * source dropped are removed unless they carry state or history. A novel's first sync stores `date_fetch` = 0, so
     * it is never "new".
     *
     * @return how many chapters were new (0 on a first sync).
     */
    suspend fun sync(list: List<NovelChapter>, novelId: Long, now: Long = System.currentTimeMillis()): Int

    /** Marking unread also clears the locator and progress, so the chapter starts over. */
    suspend fun setRead(ids: List<Long>, read: Boolean)

    suspend fun setBookmark(ids: List<Long>, bookmark: Boolean)

    /** One write from the reader: locator, progress, the read mark, `last_read` and history. Incognito skips it. */
    suspend fun saveProgress(chapterId: Long, progress: NovelProgress, time: Long = System.currentTimeMillis())

    /** Flags chapters whose HTML is saved for offline reading. */
    suspend fun setDownloaded(ids: List<Long>, downloaded: Boolean)

    /** The latest history rows over all novels, newest first. */
    fun getRecentAsFlow(limit: Long): Flow<List<NovelRecent>>

    suspend fun getHistory(novelId: Long): List<NovelHistory>

    /** Clears the reading history of one novel; read marks stay. */
    suspend fun removeHistory(novelId: Long)
}
