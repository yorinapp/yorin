package shiori.domain.novel.model

/** Novel categories are separate from manga's and media's. [syncUuid] identifies it across devices. */
data class NovelCategory(
    val id: Long,
    val name: String,
    val order: Long,
    val flags: Long,
    val syncUuid: String,
)
