package shiori.domain.novel.model

/** Stored and backed up as [value] (`BackupNovel.10`), shared with the iOS app. */
enum class NovelKind(val value: Long) {
    WEB(0),
    LIGHT(1),
    BOOK(2),
    ;

    /** The kind as account sync writes it (`novel_kind` of a library row): `web`, `light` or `book`. */
    val syncName: String get() = name.lowercase()

    companion object {
        fun from(value: Long): NovelKind = entries.firstOrNull { it.value == value } ?: WEB

        /** A `novel_kind` value (any case); null for anything else. */
        fun fromSyncName(name: String): NovelKind? = entries.firstOrNull { it.syncName == name.lowercase() }
    }
}
