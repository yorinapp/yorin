package shiori.domain.novel.model

/** A plugin repository: an LNReader-style index url. [kind] is `lnreader`. */
data class NovelSourceRepo(
    val id: Long,
    val url: String,
    val name: String,
    val kind: String,
    val addedAt: Long,
    val position: Long,
)
