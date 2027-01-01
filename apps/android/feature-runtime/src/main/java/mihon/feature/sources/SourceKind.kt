package mihon.feature.sources

import mihon.feature.managesources.ManageTab
import mihon.feature.managesources.ManagedItem
import mihon.feature.media.ui.MediaMode

/** The chips of the Sources page. */
enum class SourceKind {
    ALL,
    MANGA,
    ANIME,
    MOVIES_TV,
    NOVELS,
    BOOKS,
    ;

    val mode: MediaMode?
        get() = when (this) {
            MANGA -> MediaMode.MANGA
            ANIME -> MediaMode.ANIME
            MOVIES_TV -> MediaMode.MOVIES_TV
            NOVELS, BOOKS -> MediaMode.NOVELS
            ALL -> null
        }

    /** Anime and Movies & TV start with "How you watch". */
    val watches: Boolean get() = this == ANIME || this == MOVIES_TV

    companion object {
        fun of(tab: ManageTab): SourceKind = when (tab) {
            ManageTab.MANGA -> MANGA
            ManageTab.ANIME -> ANIME
            ManageTab.MOVIES_TV -> MOVIES_TV
        }

        fun of(mode: MediaMode): SourceKind = when (mode) {
            MediaMode.MANGA -> MANGA
            MediaMode.ANIME -> ANIME
            MediaMode.MOVIES_TV -> MOVIES_TV
            MediaMode.NOVELS -> NOVELS
        }
    }
}

/** The chips a row belongs under. */
val ManagedItem.kinds: Set<SourceKind>
    get() = tabs.mapTo(HashSet()) { SourceKind.of(it) } + extraKinds
