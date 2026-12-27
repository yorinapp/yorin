package mihon.feature.sources.browse

import mihon.feature.browse.modern.BrowseSection
import mihon.feature.browse.modern.SourceTileItem

private fun owners(entries: List<BrowseEntry>): Map<Long, BrowseEntry> =
    entries.flatMap { entry -> entry.choiceIds.map { it to entry } }.toMap()

/**
 * Modern Browse's tiles with one per source, standing for the language its group opens in. A tile of a group with no
 * language shown is left out.
 */
fun groupTiles(tiles: List<SourceTileItem>, entries: List<BrowseEntry>): List<SourceTileItem> {
    val owners = owners(entries)
    val byId = tiles.associateBy { it.id }
    return tiles.mapNotNull { tile ->
        val entry = tile.id.toLongOrNull()?.let(owners::get) ?: return@mapNotNull null
        val opens = entry.choiceId?.toString() ?: tile.id
        (byId[opens] ?: tile).copy(
            id = opens,
            name = entry.name,
            lang = if (tile.lang == "other") tile.lang else entry.lang,
            pinned = entry.pinned && !tile.lastUsed,
            lastUsed = tile.lastUsed,
            group = entry,
        )
    }.distinctBy { it.group?.groupId }
}

/** One shelf per source: the one in the language its group opens in, else the group's first. */
fun groupSections(sections: List<String>, entries: List<BrowseEntry>): List<String> {
    val owners = owners(entries)
    fun owner(section: String) = BrowseSection.sourceIdOf(section)?.let(owners::get)
    val kept = sections.filter { owner(it) != null }
        .groupBy { owner(it)!!.groupId }
        .values
        .map { shelves ->
            shelves.firstOrNull { BrowseSection.sourceIdOf(it) == owner(it)?.choiceId } ?: shelves.first()
        }
        .toSet()
    return sections.filter { BrowseSection.sourceIdOf(it) == null || it in kept }
}
