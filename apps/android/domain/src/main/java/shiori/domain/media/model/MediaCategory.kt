package shiori.domain.media.model

data class MediaCategory(
    val id: Long,
    val name: String,
    val order: Long,
    val flags: Long,
    /** The library it belongs to: `anime`, `movies`, or null = shared by both (`MediaCategorySection`). */
    val section: String? = null,
)
