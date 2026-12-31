package mihon.feature.hosts

import eu.kanade.domain.source.service.SourcePreferences
import mihon.feature.novels.NovelPreferences
import shiori.domain.novel.repository.NovelRepository

/**
 * Legacy id to current id of the hosted sources, without the legacy ids an installed source in [owned] (a Mihon or
 * Tsundoku source for the same site) has now: what was saved under those is that source's.
 */
fun legacyNovelIdMoves(sources: List<HostedNovelPlugin>, owned: Set<Long>): Map<Long, Long> {
    val taken = owned + sources.map { it.sourceId }
    return buildMap {
        sources.forEach { source ->
            source.legacyIds.filter { it !in taken }.forEach { putIfAbsent(it, source.sourceId) }
        }
    }
}

/** Moves saved novels and per-source choices to the new ids; does nothing for an id nothing is saved under. */
suspend fun moveLegacyNovelIds(
    moves: Map<Long, Long>,
    novels: NovelRepository,
    sourcePreferences: SourcePreferences,
    novelPreferences: NovelPreferences,
) {
    val choices = listOf(
        sourcePreferences.disabledSources,
        sourcePreferences.pinnedSources,
        novelPreferences.catalogFirstSources,
    )
    moves.forEach { (from, to) ->
        novels.moveSource(from, to)
        choices.forEach { choice ->
            val ids = choice.get()
            if (from.toString() in ids) choice.set(ids - from.toString() + to.toString())
        }
    }
}
