package shiori.domain.novel.repository

import shiori.domain.novel.model.RestoredNovel

/** Merges backed-up novels into the library (`docs/media-backup-format.md`, "Restore rules (novels)"). */
interface NovelRestoreRepository {

    /** Restores [entries] in one transaction. @return the local id of each, in order. */
    suspend fun restore(entries: List<RestoredNovel>, now: Long = System.currentTimeMillis()): List<Long>
}
