package mihon.feature.media.switcher

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.withTimeoutOrNull
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.aniyomi.AniyomiSourceHost
import mihon.feature.media.cloudstream.CloudStreamAddonTypes
import mihon.feature.media.cloudstream.CloudStreamAnimeMatch
import mihon.feature.media.core.StreamRanker
import mihon.feature.media.discover.AniListCatalogClient
import mihon.feature.media.discover.AnimeLookup
import mihon.feature.media.discover.CatalogMatch
import mihon.feature.media.discover.CatalogMatcher
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.runtime.MediaOptions
import mihon.feature.media.stremio.AnimeStremio
import mihon.feature.media.stremio.AnimeStremioBridge
import mihon.feature.media.stremio.InstalledAddon
import mihon.feature.media.stremio.KitsuMappingClient
import mihon.feature.media.stremio.StremioRef
import mihon.feature.media.stremio.StremioSelection
import mihon.feature.media.ui.MediaPreferences
import mihon.feature.media.ui.detail.MediaProviders
import mihon.feature.media.ui.detail.MediaShowInfo
import mihon.feature.media.ui.detail.MediaSync
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import shiori.domain.media.repository.MediaRepository
import java.util.concurrent.ConcurrentHashMap

/** One "Watching from" choice: an installed anime source, an anime CloudStream extension, or [ADDONS]. */
data class WatchChoice(
    val key: String,
    val name: String,
    val kind: WatchSourceKind? = WatchSourceKind.forChoiceKey(key),
    /** The source's real icon (a URL or a local file path); null shows the generic kind icon. */
    val icon: String? = null,
) {
    companion object {
        const val ADDONS = "addons"

        fun source(id: Long) = "source:$id"

        /** A CloudStream extension (a Stremio add-on, by its row key) searched by title. */
        fun addon(key: String) = "addon:$key"

        fun addonKey(key: String): String? = key.removePrefix("addon:").takeIf { key.startsWith("addon:") }

        fun sourceId(key: String): Long? = key.removePrefix("source:").takeIf {
            key.startsWith("source:")
        }?.toLongOrNull()
    }
}

/** A switch's result: the moved entry and, when it was matched now, the source's entry AniList's title matched. */
data class Switched(val media: Media, val match: CatalogMatch? = null)

/** "Matched: <title> · <source>" with what "Not right? Choose another" searches. */
data class MatchNote(val match: CatalogMatch, val identity: CatalogMedia) {
    fun choice() = EntryChoice(match.sourceId, match.sourceName, identity.romaji ?: identity.title, identity, null)
}

/** Why the user picks a source's entry from its search instead of an automatic match (`docs/anime-match.md`). */
enum class Fallback { ANILIST_UNAVAILABLE, ANILIST_UNKNOWN, NO_MATCH }

/** The source's entry has to be chosen from its search for [query]; [identity] is AniList's title when it knew it. */
class WatchNeedsChoice(
    val sourceId: Long,
    val sourceName: String,
    val query: String,
    val identity: CatalogMedia?,
    val reason: Fallback,
) : Exception("Choose $query on $sourceName ($reason)")

/** The chosen source doesn't have the title (or the add-ons can't map it); the entry stays where it was. */
class WatchSourceNotFound(val sourceName: String) : Exception("$sourceName doesn't have this title")

/** Writing the switch failed; the move is one transaction, so the entry stays where it was. */
class WatchSourceFailed(val sourceName: String, val reason: String) :
    Exception("Couldn't switch to $sourceName ($reason)")

/**
 * "Watching from": an anime title's source, switchable on its page and in the player. Switching re-maps the stored
 * entry to the new source (the strict title match over AniList's titles; the Stremio add-ons through the Kitsu id),
 * keeps progress per episode number and is remembered with the entry itself.
 */
@Inject
@SingleIn(AppScope::class)
class MediaSourceSwitcher(
    private val mediaRepository: MediaRepository,
    private val providers: MediaProviders,
    private val matcher: CatalogMatcher,
    private val catalog: AniListCatalogClient,
    private val sync: MediaSync,
    private val preferences: MediaPreferences,
    private val kitsu: KitsuMappingClient,
    private val showInfo: MediaShowInfo,
    private val addonTypes: CloudStreamAddonTypes,
) {

    private val notes = ConcurrentHashMap<String, MatchNote>()

    /** The automatic match that brought the title to this entry in this session, for "Matched: … · Not right?". */
    fun note(sourceId: Long, url: String): MatchNote? = notes[key(sourceId, url)]

    fun forgetNote(sourceId: Long, url: String) {
        notes.remove(key(sourceId, url))
    }

    /** Anime titles; a Stremio entry only when "Watching from" moved it to a CloudStream extension. */
    fun supports(media: Media) = media.kind == MediaKind.ANIME &&
        (media.sourceId != MediaSources.STREMIO_ID || current(media) != null)

    /**
     * The Stremio add-ons (when one is on for anime), the anime CloudStream extensions (each searched by title,
     * `CloudStreamModes`), then the installed anime sources.
     */
    suspend fun choices(addonsName: String): List<WatchChoice> {
        val addons = providers.stremio.streamAddons().any { AnimeStremio.useForAnime(it.manifest) }
        return listOfNotNull(WatchChoice(WatchChoice.ADDONS, addonsName).takeIf { addons }) +
            animeExtensions().map { WatchChoice(WatchChoice.addon(it.key), it.name, icon = it.manifest.logo) } +
            matcher.animeSources().map {
                val key = WatchChoice.source(it.id)
                WatchChoice(
                    key,
                    it.entry.name,
                    kind = WatchSourceKind.forChoiceKey(key, isAniyomi = it.host is AniyomiSourceHost),
                    icon = it.icon?.absolutePath ?: it.entry.iconUrl,
                )
            }
    }

    /** Usable add-ons whose CloudStream extension serves anime and can be searched. */
    private suspend fun animeExtensions(): List<InstalledAddon> = providers.stremio.enabledAddons()
        .filter { !it.unavailable && addonTypes.modes(it.key)?.anime == true }
        .filter { StremioSelection.searchCatalogs(listOf(it)).isNotEmpty() }

    /** The name of the one source "Watching from" names for [media] (its own source or CloudStream extension), else null. */
    suspend fun watchingFromName(media: Media): String? {
        val current = current(media) ?: return null
        WatchChoice.addonKey(current)?.let { addonKey ->
            return providers.stremio.enabledAddons().firstOrNull { it.key == addonKey }?.name
        }
        return WatchChoice.sourceId(current)?.let { id -> runCatching { providers.require(id).name }.getOrNull() }
    }

    /** What a source has for one episode, found without moving the title (Watch from sheet). */
    sealed interface Probe {
        data class Has(val streams: Int, val quality: String?) : Probe

        data object Missing : Probe
    }

    /**
     * Whether [key]'s source has episode [number] of [media] and how many streams it lists; null when it can't be
     * told (an add-on, an unmatched title, a failing source). The title is matched as [switch] does, but nothing
     * is stored or moved.
     */
    suspend fun probe(media: Media, key: String, number: Double): Probe? {
        val target = WatchChoice.sourceId(key) ?: return null
        return try {
            withTimeoutOrNull(PROBE_TIMEOUT_MS) {
                val ids = externalIds(media)
                val anilist = ids["anilist"]?.toLongOrNull()
                val stored = anilist?.let { matcher.storedOn(it.toInt(), target) }?.url
                val url = when {
                    target == media.sourceId -> media.url
                    stored != null -> stored
                    else -> {
                        val lookup = AnimeLookup.resolve(
                            anilistId = anilist,
                            titles = listOf(media.title),
                            byId = catalog::media,
                            search = { catalog.search(it, adult = false) },
                        )
                        val identity = (lookup as? AnimeLookup.Found)?.media ?: return@withTimeoutOrNull null
                        matcher.matchOn(identity, target)?.url ?: return@withTimeoutOrNull Probe.Missing
                    }
                }
                val provider = providers.require(target)
                val category = preferences.preferredCategory(key(media.sourceId, media.url)).get()
                val options = MediaOptions(category = category.ifBlank { null })
                val episode = provider.episodesOf(url, options)
                    .firstOrNull { it.number == number }
                    ?: return@withTimeoutOrNull Probe.Missing
                val streams = provider.offer(episode.url, options).streams
                if (streams.isEmpty()) {
                    Probe.Missing
                } else {
                    val best = streams.mapNotNull { it.quality }.maxByOrNull { StreamRanker.qualityHeight(it) ?: 0 }
                    Probe.Has(streams.size, best)
                }
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    /** The current choice; null for an AniList-backed title that lists every source and add-on. */
    fun current(media: Media): String? = when (media.sourceId) {
        MediaSources.ANILIST_ID ->
            WatchChoice.ADDONS.takeIf { preferences.addonsOnly(key(media.sourceId, media.url)).get() }
        MediaSources.STREMIO_ID -> preferences.watchExtension(key(media.sourceId, media.url)).get()
            .ifBlank { null }?.let(WatchChoice::addon)
        else -> WatchChoice.source(media.sourceId)
    }

    /**
     * Moves [media] to [key]'s source. A source's entry is the one matching the title AniList identifies
     * (`docs/anime-match.md`); without AniList, or without a confident match, nothing moves and the user chooses.
     * @throws WatchSourceNotFound when that source (or the add-ons) doesn't have the title.
     * @throws WatchNeedsChoice when the user has to pick the source's entry from its search.
     */
    suspend fun switch(media: Media, key: String, choiceName: String): Switched {
        if (key == current(media)) return Switched(media)
        val ids = externalIds(media)
        val anilist = ids["anilist"]?.toLongOrNull()
        val mal = ids["mal"]?.toLongOrNull()
        WatchChoice.addonKey(key)?.let { addonKey ->
            return Switched(switchToExtension(media, addonKey, choiceName, anilist))
        }
        if (key == WatchChoice.ADDONS) {
            val id = anilist ?: throw WatchSourceNotFound(choiceName)
            // Add-ons take Kitsu ids: without one they would find nothing.
            val kitsuId = kitsu.entry(id, mal)?.id
                ?: showInfo.aniZipJson(id, mal)?.let(AnimeStremioBridge::parse)?.kitsu
            if (kitsuId == null) throw WatchSourceNotFound(choiceName)
            return Switched(
                moveTo(media, MediaSources.ANILIST_ID, AniListAnimeProvider.url(id), choiceName, addonsOnly = true),
            )
        }
        val target = WatchChoice.sourceId(key) ?: throw WatchSourceNotFound(choiceName)
        anilist?.let { matcher.storedOn(it.toInt(), target) }?.let { stored ->
            return Switched(moveTo(media, target, stored.url, choiceName))
        }
        val lookup = AnimeLookup.resolve(
            anilistId = anilist,
            titles = listOf(media.title),
            byId = catalog::media,
            search = { catalog.search(it, adult = false) },
        )
        val identity = (lookup as? AnimeLookup.Found)?.media
            ?: throw WatchNeedsChoice(target, choiceName, media.title, null, lookup.reason())
        val match = matcher.matchOn(identity, target)
            ?: throw WatchNeedsChoice(target, choiceName, identity.romaji ?: media.title, identity, Fallback.NO_MATCH)
        matcher.remember(identity, target, match.url)
        notes[key(target, match.url)] = MatchNote(match, identity)
        return Switched(moveTo(media, target, match.url, choiceName), match)
    }

    /** "Not right? Choose another" or a fallback pick: moves [media] to the entry the user chose on [sourceId]. */
    suspend fun switchToChosen(
        media: Media,
        sourceId: Long,
        name: String,
        url: String,
        identity: CatalogMedia?,
    ): Media {
        identity?.let { matcher.choose(it, sourceId, url) }
        return moveTo(media, sourceId, url, name)
    }

    /**
     * Searches the CloudStream extension by the anime's titles (AniList's when known), takes the strict match
     * ([CloudStreamAnimeMatch]) and moves the entry to it as a Stremio entry: the same page and streams as when the
     * anime is opened from Movies & TV, with progress kept per episode number.
     */
    private suspend fun switchToExtension(media: Media, addonKey: String, name: String, anilist: Long?): Media {
        val addon = animeExtensions().firstOrNull { it.key == addonKey } ?: throw WatchSourceNotFound(name)
        val lookup = AnimeLookup.resolve(
            anilistId = anilist,
            titles = listOf(media.title),
            byId = catalog::media,
            search = { catalog.search(it, adult = false) },
        )
        val identity = (lookup as? AnimeLookup.Found)?.media
        val titles = (listOf(media.title) + identity?.titles.orEmpty()).distinctBy(String::lowercase)
        val candidates = StremioSelection.searchCatalogs(listOf(addon)).flatMap { (_, searchCatalog) ->
            titles.take(2).flatMap { title ->
                val found = try {
                    withTimeoutOrNull(EXTENSION_SEARCH_TIMEOUT_MS) {
                        providers.stremio.catalog(addon, searchCatalog, listOf("search" to title))
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (_: Exception) {
                    null
                }
                found.orEmpty().map { CloudStreamAnimeMatch.Candidate(it.id, it.type, it.name, it.year) }
            }
        }
        val match = CloudStreamAnimeMatch.best(titles, identity?.startYear, candidates)
            ?: throw WatchSourceNotFound(name)
        val url = StremioRef(match.type, match.id).url
        val moved = moveTo(media, MediaSources.STREMIO_ID, url, name)
        val movedKey = key(MediaSources.STREMIO_ID, url)
        preferences.watchExtension(movedKey).set(addonKey)
        // Play continues on the extension: it is the title's remembered source, over what the old one played from
        preferences.playSource(movedKey).set(addon.name)
        return moved
    }

    private suspend fun externalIds(media: Media) =
        mediaRepository.getExternalIdsByMediaIds(listOf(media.id))[media.id].orEmpty()
            .associate { it.provider to it.externalId }

    private fun AnimeLookup.reason() =
        if (this == AnimeLookup.Unavailable) Fallback.ANILIST_UNAVAILABLE else Fallback.ANILIST_UNKNOWN

    private suspend fun moveTo(
        media: Media,
        sourceId: Long,
        url: String,
        name: String,
        addonsOnly: Boolean = false,
    ): Media {
        val oldKey = key(media.sourceId, media.url)
        val newKey = key(sourceId, url)
        preferences.addonsOnly(newKey).set(addonsOnly)
        if (sourceId == media.sourceId && url == media.url) return media
        val category = preferences.preferredCategory(oldKey).get()
        val provider = providers.require(sourceId)
        val options = MediaOptions(category = category.ifBlank { null })
        val detail = provider.getDetail(url, options)
        val episodes = detail.episodes.ifEmpty { provider.episodesOf(url, options) }
        if (episodes.isEmpty()) throw WatchSourceNotFound(name)
        val moved = try {
            sync.moveTo(media, sourceId, url, detail, episodes)
        } catch (e: CancellationException) {
            throw e
        } catch (e: Exception) {
            throw WatchSourceFailed(name, e.message ?: e.javaClass.simpleName)
        }
        if (category.isNotBlank()) preferences.preferredCategory(newKey).set(category)
        return moved
    }

    companion object {
        private const val EXTENSION_SEARCH_TIMEOUT_MS = 25_000L
        private const val PROBE_TIMEOUT_MS = 20_000L

        fun key(sourceId: Long, url: String) = "$sourceId|$url"
    }
}
