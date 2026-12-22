package mihon.feature.media.cloudstream

import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import mihon.feature.media.discover.CatalogMatchScoring
import mihon.feature.tracklibrary.TitleMatcher
import kotlin.math.abs

/**
 * Which Browse modes a CloudStream extension belongs to, from its `tvTypes` (`contracts/fixtures/cloudstream-anime`,
 * iOS `CloudStreamModes`, desktop `cloudstream_anime.rs`). One rule for Browse, Manage sources and search.
 */
object CloudStreamModes {
    data class Serves(val anime: Boolean, val moviesTV: Boolean)

    /** Anime, AnimeMovie and OVA are anime types. */
    fun isAnimeType(type: String): Boolean {
        val lowered = type.lowercase()
        return "anime" in lowered || lowered == "ova"
    }

    /**
     * All types anime: Anime only. Some anime, some not: both. Without anime types, or with unknown types (null or
     * empty): Movies & TV only.
     */
    fun serves(extensionTypes: List<String>?): Serves {
        if (extensionTypes.isNullOrEmpty()) return Serves(anime = false, moviesTV = true)
        val anime = extensionTypes.any(::isAnimeType)
        val other = extensionTypes.any { !isAnimeType(it) }
        return Serves(anime = anime, moviesTV = other || !anime)
    }
}

/**
 * "Watching from" a CloudStream extension: which of the extension's search results is the anime being watched. The
 * extension is searched by title (its ids are its own), so the match is strict: the name must score
 * [CatalogMatchScoring.ACCEPT] against one of the anime's titles ([TitleMatcher.similarity]: a different season number
 * caps it), and a year known on both sides must be within a year (`contracts/fixtures/cloudstream-anime`).
 */
object CloudStreamAnimeMatch {
    data class Candidate(val id: String, val type: String, val name: String, val year: Int? = null)

    fun score(candidate: Candidate, titles: List<String>): Int =
        titles.maxOfOrNull { TitleMatcher.similarity(it, candidate.name) } ?: 0

    /** The best candidate at or above the accept score; the first wins a tie (the extension's own order). */
    fun best(titles: List<String>, year: Int?, candidates: List<Candidate>): Candidate? {
        var best: Pair<Candidate, Int>? = null
        for (candidate in candidates) {
            val theirs = candidate.year
            if (year != null && theirs != null && abs(year - theirs) > 1) continue
            val score = score(candidate, titles)
            if (score >= CatalogMatchScoring.ACCEPT && score > (best?.second ?: 0)) best = candidate to score
        }
        return best?.first
    }
}

/**
 * The CloudStream extension an anime was switched to ("Watching from"): it is asked for the episode's streams first,
 * even when its manifest's id prefixes or types would not claim the entry's id.
 */
object CloudStreamChoice {
    /** [ids] with [chosen] first; added when the usual selection left it out. Without a choice, [ids] as they are. */
    fun <T> ordered(ids: List<T>, chosen: T?): List<T> =
        if (chosen == null) ids else listOf(chosen) + ids.filter { it != chosen }

    /**
     * The add-on key a title was opened from, among [keys]: the [saved] one (the catalog it was opened from), else
     * the extension an engine id `cs3:<extension>:...` names. Null when neither is among them.
     */
    fun origin(keys: List<String>, saved: String?, titleId: String): String? {
        saved?.takeIf { it in keys }?.let { return it }
        if (!titleId.startsWith("cs3:")) return null
        val extension = titleId.removePrefix("cs3:").substringBefore(':')
        return keys.firstOrNull { it == CloudStreamAddonSync.key(extension) }
            ?: keys.firstOrNull { it.startsWith("yorin-server://") && it.substringAfterLast('/') == extension }
    }
}

/**
 * The `tvTypes` of the extensions behind managed add-ons, by add-on row key: the companion's extensions
 * (`cloudstream-addon://<name>`) and each Yorin server's (`yorin-server://<id>/<name>`). Only in memory.
 */
class CloudStreamAddonTypes {
    private val flow = MutableStateFlow<Map<String, List<String>>>(emptyMap())
    val types: StateFlow<Map<String, List<String>>> = flow.asStateFlow()

    /** Replaces the types of every key starting with [prefix]. */
    fun set(prefix: String, byKey: Map<String, List<String>>) {
        flow.update { current -> current.filterKeys { !it.startsWith(prefix) } + byKey }
    }

    /** The companion's installed extensions. */
    fun setCompanion(repos: List<CloudStreamRepo>) = set(
        CloudStreamAddonSync.SCHEME,
        repos.flatMap { it.extensions }.filter { it.installed }
            .associate { CloudStreamAddonSync.key(it.internalName) to it.tvTypes },
    )

    /** An add-on's modes by its extension's types; null when it isn't a CloudStream extension with known types. */
    fun modes(key: String): CloudStreamModes.Serves? = modes(types.value, key)

    companion object {
        fun modes(types: Map<String, List<String>>, key: String): CloudStreamModes.Serves? =
            types[key]?.takeIf { it.isNotEmpty() }?.let(CloudStreamModes::serves)
    }
}
