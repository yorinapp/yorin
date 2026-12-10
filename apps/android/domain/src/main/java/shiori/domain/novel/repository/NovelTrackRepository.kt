package shiori.domain.novel.repository

import shiori.domain.novel.model.NovelTrack

interface NovelTrackRepository {

    suspend fun getByNovelId(novelId: Long): List<NovelTrack>

    /** Inserts or replaces the novel's record for that tracker (one per tracker). */
    suspend fun upsert(track: NovelTrack)

    suspend fun delete(novelId: Long, trackerId: Long)
}
