package mihon.feature.media.stremio.importer

import eu.kanade.tachiyomi.data.track.anime.AnimeTrackers
import kotlinx.coroutines.CancellationException
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.core.MediaHttp
import mihon.feature.media.stremio.AddonPreview
import mihon.feature.media.stremio.StremioAddonManager
import mihon.feature.media.stremio.StremioLibrary
import mihon.feature.media.stremio.StremioManifest
import mihon.feature.media.stremio.StremioMeta
import mihon.feature.media.stremio.StremioProvider
import mihon.feature.media.stremio.StremioRef
import mihon.feature.media.tracking.AniZipIds
import mihon.feature.media.ui.detail.MediaSync
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaExternalId
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import shiori.domain.media.repository.MediaEpisodeRepository
import shiori.domain.media.repository.MediaRepository
import java.time.ZoneOffset
import java.time.format.DateTimeFormatter

/** What an import did, for the result page. */
data class StremioImportResult(
    val added: Int = 0,
    val alreadyThere: Int = 0,
    val episodesWatched: Int = 0,
    val resumePoints: Int = 0,
    val addonsAdded: Int = 0,
    val addonsSkipped: Int = 0,
    val skippedTitles: List<String> = emptyList(),
)

/**
 * Writes Stremio items into the media tables as the tracker import does: `series/tt…` and `movie/tt…` Stremio items
 * (episodes from the meta's video list when progress is imported), `kitsu:` ids as AniList-backed anime through
 * ani.zip's Kitsu mapping, add-ons through the add-on manager. One bad item never stops the run.
 */
class StremioImportWriter(
    private val mediaRepository: MediaRepository,
    private val episodeRepository: MediaEpisodeRepository,
    private val sync: MediaSync,
    private val provider: StremioProvider,
    private val addons: StremioAddonManager,
    private val http: MediaHttp,
    private val options: StremioImportRules.Options,
    private val now: () -> Long = System::currentTimeMillis,
) {
    /** Anime whose Kitsu id maps to nothing Yorin can use. */
    val unmapped = mutableListOf<String>()

    private var animeIndex: Map<String, Long>? = null

    suspend fun apply(fetched: StremioFetchedItem, output: Counts) {
        val entry = fetched.item.entryOrNull ?: return
        // History-only titles (Continue watching) are not in the library: only their progress comes over.
        val inLibrary = fetched.item is StremioImportRules.Item.Library
        try {
            if (entry.kind == StremioImportRules.Kind.ANIME) {
                applyAnime(entry, inLibrary, output)
            } else {
                applyTitle(entry, inLibrary, output)
            }
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            // One bad item never stops the import.
        }
    }

    class Counts {
        var added = 0
        var alreadyThere = 0
        var episodesWatched = 0
        var resumePoints = 0
    }

    private suspend fun applyTitle(entry: StremioImportRules.Entry, isLibrary: Boolean, output: Counts) {
        val url = entry.stremioUrl ?: return
        val existing = mediaRepository.getByUrlAndSourceId(url, MediaSources.STREMIO_ID)
        val wantsProgress = options.progress &&
            (entry.watched == true || entry.watchedField != null || entry.resume != null)
        val meta = if (wantsProgress) runCatching { provider.meta(url) }.getOrNull() else null
        val videos = meta?.videos.orEmpty().map {
            StremioImportRules.Video(it.id, it.season, it.episode, it.releasedMs?.let(::iso))
        }
        val watchedIds = entry.watchedField?.let { StremioImportRules.decodeWatched(it, videos) }.orEmpty()
        val local = localState(existing)
        val imported = StremioImportRules.Imported(
            inLibrary = isLibrary,
            watched = entry.watched,
            watchedVideoIds = watchedIds.toSet(),
            resume = entry.resume,
            lastWatched = entry.lastWatched,
            mtime = entry.mtime,
        )
        val merge = StremioImportRules.merge(local, imported, null, options)
        val target = merge.result
        if ((merge.action != StremioImportRules.Action.ADDED && merge.action != StremioImportRules.Action.UPDATED) ||
            target == null
        ) {
            if (merge.action == StremioImportRules.Action.ALREADY_THERE) output.alreadyThere++
            return
        }
        var media = ensureRecord(entry, existing, meta)
        if (target.inLibrary && !media.favorite) {
            media = media.copy(favorite = true, dateAdded = now())
            mediaRepository.update(media)
        }
        val (watched, resumed) = applyProgress(target, media.id, local, entry)
        output.episodesWatched += watched
        output.resumePoints += resumed
        if (merge.action == StremioImportRules.Action.ADDED) {
            if (isLibrary) output.added++
        } else {
            output.alreadyThere++
        }
    }

    /** The stored title: filled from the meta when there is one, else a bare Stremio item like the tracker import's. */
    private suspend fun ensureRecord(
        entry: StremioImportRules.Entry,
        existing: Media?,
        meta: StremioMeta?,
    ): Media {
        val url = entry.stremioUrl.orEmpty()
        if (meta != null) {
            val detail = StremioLibrary.detail(meta)
            return sync.store(MediaSources.STREMIO_ID, url, detail, provider.info, detail.episodes)
        }
        if (existing != null) return existing
        val kind = if (entry.stremioType == "movie") MediaKind.MOVIE else MediaKind.TV
        val fresh = Media.create(MediaSources.STREMIO_ID, url, entry.title).copy(
            kind = kind,
            year = entry.year,
            thumbnailUrl = entry.poster,
        )
        val media = fresh.copy(id = mediaRepository.insert(fresh))
        entry.imdbId?.let {
            mediaRepository.upsertExternalId(MediaExternalId(media.id, "imdb", it))
            mediaRepository.upsertExternalId(
                MediaExternalId(media.id, MediaExternalId.STREMIO_PREFIX + entry.stremioType, it),
            )
        }
        return media
    }

    private suspend fun applyProgress(
        target: StremioImportRules.Local,
        mediaId: Long,
        local: StremioImportRules.Local?,
        entry: StremioImportRules.Entry,
    ): Pair<Int, Int> {
        val episodes = episodeRepository.getByMediaId(mediaId)
        val isMovie = entry.stremioType == "movie"
        fun episodeFor(videoId: String) =
            episodes.firstOrNull { it.url == StremioRef(entry.stremioType, videoId).url }
                ?: episodes.firstOrNull().takeIf { isMovie }

        val newlySeen = mutableSetOf<Long>()
        (target.watchedVideoIds - local?.watchedVideoIds.orEmpty()).forEach { videoId ->
            episodeFor(videoId)?.takeIf { !it.seen }?.let { newlySeen += it.id }
        }
        if (target.watched && local?.watched != true && isMovie) {
            episodes.firstOrNull()?.takeIf { !it.seen }?.let { newlySeen += it.id }
        }
        episodes.filter { it.id in newlySeen }.forEach {
            episodeRepository.updateProgress(it.id, true, it.positionMs, it.durationMs)
        }
        var resumed = 0
        val resume = target.resume
        if (resume != null && resume != local?.resume) {
            val episode = episodeFor(resume.videoId)
            if (episode != null && episode.id !in newlySeen && !episode.seen) {
                episodeRepository.updateProgress(
                    episode.id,
                    false,
                    resume.positionMs,
                    resume.durationMs ?: episode.durationMs,
                )
                episodeRepository.upsertHistory(episode.id, resume.lastWatched ?: now(), 0)
                resumed = 1
            }
        }
        return newlySeen.size to resumed
    }

    /** The title as Yorin has it, for the merge rules. */
    private suspend fun localState(media: Media?): StremioImportRules.Local? {
        media ?: return null
        val episodes = episodeRepository.getByMediaId(media.id)
        val isMovie = media.kind == MediaKind.MOVIE
        val seen = episodes.filter { it.seen }.mapNotNull { StremioRef.parse(it.url)?.id }.toSet()
        val started = episodes.filter { !it.seen && it.positionMs > 0 }
        val history = episodeRepository.getHistoryByMediaIds(listOf(media.id))[media.id].orEmpty()
            .groupBy { it.episodeId }.mapValues { (_, rows) -> rows.maxOf { it.lastSeen } }
        val latest = started.maxByOrNull { history[it.id] ?: 0 }
        return StremioImportRules.Local(
            inLibrary = media.favorite,
            categories = emptyList(),
            watched = isMovie && seen.isNotEmpty(),
            watchedVideoIds = if (isMovie) emptySet() else seen,
            resume = latest?.let { episode ->
                StremioRef.parse(episode.url)?.let {
                    StremioImportRules.LocalResume(
                        it.id,
                        episode.positionMs,
                        episode.durationMs.takeIf { d -> d > 0 },
                        history[episode.id],
                    )
                }
            },
        )
    }

    private suspend fun applyAnime(entry: StremioImportRules.Entry, inLibrary: Boolean, output: Counts) {
        val kitsu = entry.kitsuId ?: return
        // Kitsu anime go to the library only: no progress comes over for them.
        if (!options.library || !inLibrary) return
        val (found, anilist) = findAnime(kitsu)
        val media = found?.let { mediaRepository.getById(it) }
        val local = media?.let {
            StremioImportRules.Local(it.favorite, emptyList(), false, emptySet(), null)
        }
        val imported = StremioImportRules.Imported(true, null, emptySet(), null, null, entry.mtime)
        val merge = StremioImportRules.merge(local, imported, null, options)
        when (merge.action) {
            StremioImportRules.Action.ALREADY_THERE, StremioImportRules.Action.UPDATED -> {
                output.alreadyThere++
                if (media != null && !media.favorite) {
                    mediaRepository.update(media.copy(favorite = true, dateAdded = now()))
                }
            }
            StremioImportRules.Action.ADDED -> {
                if (anilist != null && runCatching { createAnime(entry, kitsu, anilist) }.isSuccess) {
                    output.added++
                } else {
                    unmapped += entry.title
                }
            }
            else -> Unit
        }
    }

    /** The anime already in Yorin for a Kitsu id (directly, or through its AniList id from ani.zip), and that AniList id. */
    private suspend fun findAnime(kitsu: Long): Pair<Long?, Long?> {
        val index = animeIndex ?: run {
            val favorites = mediaRepository.getFavorites().map { it.id }
            mediaRepository.getExternalIdsByMediaIds(favorites).flatMap { (id, ids) ->
                ids.filter { it.provider == KITSU }.map { it.externalId to id }
            }.toMap().also { animeIndex = it }
        }
        index[kitsu.toString()]?.let { return it to null }
        val anilist = runCatching {
            val body = http.get("https://api.ani.zip/mappings?kitsu_id=$kitsu", emptyMap()).body
            AniZipIds.parse(body)[AnimeTrackers.ANILIST]
        }.getOrNull() ?: return null to null
        val existing = mediaRepository.getByUrlAndSourceId(AniListAnimeProvider.url(anilist), MediaSources.ANILIST_ID)
        return existing?.id to anilist
    }

    /** An AniList-backed anime, as the tracker import makes them, in the library with no category. */
    private suspend fun createAnime(entry: StremioImportRules.Entry, kitsu: Long, anilist: Long) {
        val fresh = Media.create(MediaSources.ANILIST_ID, AniListAnimeProvider.url(anilist), entry.title).copy(
            kind = MediaKind.ANIME,
            year = entry.year,
            thumbnailUrl = entry.poster,
            favorite = true,
            dateAdded = now(),
        )
        val id = mediaRepository.insert(fresh)
        mediaRepository.upsertExternalId(MediaExternalId(id, AnimeTrackers.provider(AnimeTrackers.ANILIST), "$anilist"))
        mediaRepository.upsertExternalId(MediaExternalId(id, KITSU, "$kitsu"))
    }

    /**
     * Installs the plan's add-ons like pasted manifest links (configured URLs go to the secret store); returns how
     * many went in.
     */
    suspend fun install(plan: StremioImportRules.AddonPlan, collection: JsonObject): Int {
        val list = (collection["addons"] as? JsonArray).orEmpty().mapNotNull { it as? JsonObject }
        var added = 0
        plan.add.forEach { addon ->
            val manifest = list.firstOrNull { (it["transportUrl"] as? JsonPrimitive)?.content == addon.url }
                ?.get("manifest") as? JsonObject ?: return@forEach
            try {
                addons.install(AddonPreview(addon.url, StremioManifest.parse(manifest.toString())))
                added++
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                // Skipped; counted with the others.
            }
        }
        return added
    }

    private fun iso(millis: Long): String = ISO.format(java.time.Instant.ofEpochMilli(millis))

    private companion object {
        val KITSU = AnimeTrackers.provider(AnimeTrackers.KITSU)
        val ISO: DateTimeFormatter = DateTimeFormatter.ofPattern(
            "yyyy-MM-dd'T'HH:mm:ss.SSS'Z'",
        ).withZone(ZoneOffset.UTC)
    }
}
