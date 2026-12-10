package shiori.domain.novel.repository

import shiori.domain.novel.model.NovelSourceRepo

interface NovelSourceRepoRepository {

    suspend fun getAll(): List<NovelSourceRepo>

    /** Adds a repository, or updates the name and kind of the one with the same url, keeping its position. */
    suspend fun save(url: String, name: String, kind: String = "lnreader", now: Long = System.currentTimeMillis())

    suspend fun remove(url: String)

    /** Writes the position of every repository to its place in [urls]. */
    suspend fun reorder(urls: List<String>)
}
