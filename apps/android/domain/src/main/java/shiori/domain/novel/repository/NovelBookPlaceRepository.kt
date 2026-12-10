package shiori.domain.novel.repository

import shiori.domain.novel.model.NovelBookPlace

/** [NovelBookPlace] over the database: each call is one transaction. */
interface NovelBookPlaceRepository {

    /** After a book file of [webId] was downloaded and imported into [bookId] at [now]. */
    suspend fun afterDownload(
        webId: Long,
        bookId: Long,
        now: Long = System.currentTimeMillis(),
    ): NovelBookPlace.Navigate

    /** The one-time startup pass; returns how many entries left the library. */
    suspend fun cleanup(): Int

    /** The row as the rules see it, or null when there is none. */
    suspend fun entry(id: Long): NovelBookPlace.Entry?
}
