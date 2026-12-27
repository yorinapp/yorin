package mihon.feature.sources.browse

import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.media.ui.MediaMode
import mihon.feature.sources.AvailableSource
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourceUpdate
import mihon.feature.sources.kinds

/** "a of b installed", the update count and the bar of one repository row, for one kind. */
data class RepoProgress(val installed: Int, val offered: Int, val updates: Int) {
    /** 0 when the repository lists nothing to compare with. */
    val fraction: Float get() = if (offered > 0) (installed.toFloat() / offered).coerceIn(0f, 1f) else 0f
}

/** The per-type sections of Settings › Sources (`docs/design/browse-sources`). */
object SourcesSettingsPlanner {

    /** The kinds a section's rows are filed under: Books holds LNReader plugins and OPDS catalogs. */
    fun kindsOf(mode: MediaMode): Set<SourceKind> = when (mode) {
        MediaMode.NOVELS -> setOf(SourceKind.NOVELS, SourceKind.BOOKS)
        else -> setOf(SourceKind.of(mode))
    }

    /** Sections in the order Manga, Anime, Movies & TV, Books, only for modes that are on. */
    fun sections(modesOn: Collection<MediaMode>): List<MediaMode> = MediaMode.entries.filter { it in modesOn }

    fun repoProgress(
        repo: ManagedItem,
        repoUrl: String?,
        mode: MediaMode,
        available: List<AvailableSource>,
        items: List<ManagedItem>,
        updates: List<SourceUpdate>,
    ): RepoProgress {
        val kinds = kindsOf(mode)
        val listed = available.filter { it.isListedBy(repoUrl) && it.kind in kinds && it.runnable }
        val members = items.filter { !it.ref.isRepository && it.repo == repo.ref && it.kinds.any { k -> k in kinds } }
        val updateKeys = updates.mapTo(HashSet()) { it.rowKey }
        return RepoProgress(
            installed = if (listed.isNotEmpty()) listed.count { it.installed } else members.size,
            offered = listed.size,
            updates = members.count { it.ref.key in updateKeys },
        )
    }

    /** The other mode an add-on in [mode]'s section also serves, for "Also in Anime"; null when it serves one. */
    fun alsoIn(item: ManagedItem, mode: MediaMode): MediaMode? {
        if (item.ref !is ManagedRef.StremioAddon) return null
        val other = if (mode == MediaMode.ANIME) SourceKind.MOVIES_TV else SourceKind.ANIME
        return if (other in item.kinds) other.mode else null
    }
}
