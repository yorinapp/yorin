package app.yorin.yorin_extensions.host

import eu.kanade.tachiyomi.animesource.AnimeCatalogueSource
import eu.kanade.tachiyomi.animesource.AnimeSource
import eu.kanade.tachiyomi.animesource.ConfigurableAnimeSource
import eu.kanade.tachiyomi.animesource.model.AnimeFilterList
import eu.kanade.tachiyomi.animesource.model.AnimesPage
import eu.kanade.tachiyomi.animesource.model.FetchType
import eu.kanade.tachiyomi.animesource.model.Hoster
import eu.kanade.tachiyomi.animesource.model.SAnime
import eu.kanade.tachiyomi.animesource.model.SEpisode
import eu.kanade.tachiyomi.animesource.model.Video
import eu.kanade.tachiyomi.animesource.online.AnimeHttpSource
import eu.kanade.tachiyomi.animesource.online.ParsedAnimeHttpSource
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive
import kotlinx.serialization.json.buildJsonArray
import kotlinx.serialization.json.buildJsonObject
import kotlinx.serialization.json.put
import mihon.data.extension.host.FilterJson

/**
 * The `anime.*` methods of the extension host, for Aniyomi sources: the same protocol as Yorin Server's host and the
 * iOS runtime (`LocalAniyomiAddons.swift`), the shapes of the native app's `AniyomiMapping`.
 *
 * - `anime.popular`, `anime.latest` `{source, page}` and `anime.search` `{source, page, query, filters?}`:
 *   `{animes: [anime], hasNextPage}`; `anime.filters` `{source}` is [FilterJson]'s form, and search takes it back.
 * - `anime.details` `{source, anime}`: the anime merged with what the source answered.
 * - `anime.episodes` `{source, anime}`: the episodes as the source lists them (newest first, usually).
 * - `anime.videos` `{source, episode}`: every hoster's videos, resolved to playable URLs.
 * - `anime.preferences` `{source, set?}`: `{preferences, rejected}`.
 *
 * An anime is `{url, title, thumbnailUrl, backgroundUrl, artist, author, description, genre, status, seasonNumber,
 * updateStrategy, fetchType, initialized, memo}`; an episode `{url, name, episodeNumber, dateUpload, scanlator,
 * fillermark, previewUrl, summary, memo}`; a video `{url, quality, title, hoster, headers, preferred, subtitleTracks,
 * subtitles, audioTracks, timestamps}`.
 */
class AnimeHost(private val registry: ExtensionRegistry, private val settings: SourceSettings?) {

    fun dispatch(method: String, args: JsonObject): JsonElement = when (method) {
        "popular" -> page(args) { source, page -> source.getPopularAnime(page) }
        "latest" -> page(args) { source, page ->
            if (!source.supportsLatest) throw HostException("unsupported", "${source.name} has no latest updates")
            source.getLatestUpdates(page)
        }
        "search" -> page(args) { source, page ->
            val filters = source.getFilterList()
            (args["filters"] as? JsonArray)?.let { state ->
                val twins = AnimeFilters.toManga(filters)
                FilterJson.apply(twins, state)
                AnimeFilters.writeBack(twins)
            }
            source.getSearchAnime(page, args.stringOrNull("query").orEmpty(), filters)
        }
        "filters" -> FilterJson.encode(AnimeFilters.toManga(catalogue(args).getFilterList()))
        "details" -> {
            val source = source(args)
            val anime = animeFrom(args.obj("anime"))
            val update = runBlocking {
                source.getAnimeEpisodeUpdate(anime, emptyList(), fetchDetails = true, fetchEpisodes = false)
            }
            anime(merged(anime, update.anime))
        }
        "episodes" -> {
            val source = source(args)
            val anime = animeFrom(args.obj("anime"))
            val update = runBlocking {
                source.getAnimeEpisodeUpdate(anime, emptyList(), fetchDetails = false, fetchEpisodes = true)
            }
            JsonArray(update.episodes.map(::episode))
        }
        "videos" -> {
            val source = source(args)
            val episode = episodeFrom(args.obj("episode"))
            JsonArray(runBlocking { videos(source, episode) })
        }
        "preferences" -> {
            val source = source(args) as? ConfigurableAnimeSource
                ?: throw HostException("unsupported", "the source has no settings")
            val settings = settings ?: throw HostException("unsupported", "settings are not available here")
            settings.animePreferences(source, args["set"] as? JsonObject)
        }
        else -> throw HostException("unknownMethod", "unknown method anime.$method")
    }

    private fun source(args: JsonObject): AnimeSource {
        val id = (args["source"] as? JsonPrimitive)?.content ?: throw HostException("badRequest", "missing source")
        return registry.installed().firstNotNullOfOrNull { e -> e.animeSources.firstOrNull { it.id.toString() == id } }
            ?: throw HostException("unknownSource", "no source $id")
    }

    private fun catalogue(args: JsonObject): AnimeCatalogueSource =
        source(args) as? AnimeCatalogueSource ?: throw HostException("unsupported", "not a catalogue source")

    private fun page(args: JsonObject, load: suspend (AnimeCatalogueSource, Int) -> AnimesPage): JsonElement {
        val source = catalogue(args)
        val result = runBlocking { load(source, args.int("page") ?: 1) }
        return buildJsonObject {
            put("animes", JsonArray(result.animes.map { anime(it) }))
            put("hasNextPage", result.hasNextPage)
        }
    }

    // Videos, the way the native AniyomiSourceHost lists them: the hoster list (or a pre-lib-16 video list as one
    // hoster), each hoster's videos, and every video resolved to a URL the player can open.

    private suspend fun videos(source: AnimeSource, episode: SEpisode): List<JsonObject> {
        val http = source as? AnimeHttpSource
        val hosters = if (http != null && !usesHosters(http)) {
            @Suppress("DEPRECATION")
            val videos = with(http) { source.getVideoList(episode).sortVideos() }
            listOf(Hoster(hosterName = NO_HOSTER, videoList = videos))
        } else {
            source.getHosterList(episode).let { list -> http?.run { list.sortHosters() } ?: list }
        }
        val resolves = http?.let(::overridesResolve) == true
        return coroutineScope {
            hosters.map { hoster ->
                async {
                    val listed = try {
                        hoster.videoList ?: source.getVideoList(hoster)
                    } catch (e: CancellationException) {
                        throw e
                    } catch (_: Exception) {
                        emptyList()
                    }
                    val sorted = http?.run { listed.sortVideos() } ?: listed
                    sorted.map { video ->
                        async {
                            val ready = try {
                                if (needsResolving(http, video, resolves)) resolve(http, video, resolves) else video
                            } catch (e: CancellationException) {
                                throw e
                            } catch (_: Exception) {
                                null
                            }
                            ready?.takeIf { it.videoUrl.isNotBlank() && it.videoUrl != "null" }
                                ?.let { video(it, http, hoster.hosterName) }
                        }
                    }.awaitAll().filterNotNull()
                }
            }.awaitAll().flatten()
        }
    }

    private fun needsResolving(http: AnimeHttpSource?, video: Video, resolves: Boolean): Boolean =
        http != null && !video.initialized && (video.videoUrl == "null" || resolves)

    /** The video's playable URL: a pre-lib-16 second call, then `resolveVideo`. */
    private suspend fun resolve(http: AnimeHttpSource?, video: Video, resolves: Boolean): Video? {
        if (http == null) return video
        var current = video
        if (current.videoUrl == "null") current = current.copy(videoUrl = http.getVideoUrl(current))
        if (!current.initialized && resolves) current = http.resolveVideo(current) ?: return null
        return current
    }

    companion object {
        private const val NO_HOSTER = "no_hoster_list"
        private val RESOLUTION = Regex("""(\d{3,4})[pP]""")
        private val HOSTER_METHODS = setOf("getHosterList", "hosterListRequest", "hosterListParse")

        /** Whether the source resolves its videos in a second call (lib 16 `resolveVideo`). */
        fun overridesResolve(source: AnimeHttpSource): Boolean = overrides(source) { it == "resolveVideo" }

        /** Whether the source overrides the lib 16 hoster calls; older ones list videos per episode. */
        fun usesHosters(source: AnimeHttpSource): Boolean = overrides(source) { it in HOSTER_METHODS }

        private fun overrides(source: AnimeHttpSource, named: (String) -> Boolean): Boolean {
            var current: Class<*> = source.javaClass
            while (current != ParsedAnimeHttpSource::class.java &&
                current != AnimeHttpSource::class.java &&
                current != Any::class.java
            ) {
                if (current.declaredMethods.any { named(it.name) }) return true
                current = current.superclass ?: return false
            }
            return false
        }

        /** "Hoster" label's placeholder name is dropped, as the native mapping's `label`. */
        fun hosterLabel(name: String?): String? = name?.takeIf { it != NO_HOSTER && it.isNotBlank() }

        fun anime(anime: SAnime): JsonObject = buildJsonObject {
            put("url", runCatching { anime.url }.getOrNull())
            put("title", runCatching { anime.title }.getOrNull())
            put("thumbnailUrl", anime.thumbnail_url)
            put("backgroundUrl", anime.background_url)
            put("artist", anime.artist)
            put("author", anime.author)
            put("description", anime.description)
            put("genre", anime.genre)
            put("status", anime.status)
            put("seasonNumber", anime.season_number)
            put("updateStrategy", anime.update_strategy.name)
            put("fetchType", anime.fetch_type.name)
            put("initialized", anime.initialized)
            if (anime.memo.isNotEmpty()) put("memo", anime.memo)
        }

        fun animeFrom(o: JsonObject): SAnime = SAnime.create().apply {
            url = o.string("url")
            title = o.stringOrNull("title").orEmpty()
            thumbnail_url = o.stringOrNull("thumbnailUrl")
            background_url = o.stringOrNull("backgroundUrl")
            artist = o.stringOrNull("artist")
            author = o.stringOrNull("author")
            description = o.stringOrNull("description")
            genre = o.stringOrNull("genre")
            status = (o["status"] as? JsonPrimitive)?.content?.toIntOrNull() ?: SAnime.UNKNOWN
            season_number = (o["seasonNumber"] as? JsonPrimitive)?.content?.toDoubleOrNull() ?: -1.0
            o.stringOrNull("updateStrategy")
                ?.let { s -> eu.kanade.tachiyomi.animesource.model.AnimeUpdateStrategy.entries.firstOrNull { it.name == s } }
                ?.let { update_strategy = it }
            o.stringOrNull("fetchType")?.let { s -> FetchType.entries.firstOrNull { it.name == s } }?.let { fetch_type = it }
            initialized = (o["initialized"] as? JsonPrimitive)?.content == "true"
            (o["memo"] as? JsonObject)?.let { memo = it }
        }

        /**
         * [details] copied over [base] (a copy of it is returned). A source's details object may leave its lateinit url
         * and title unset; those keep [base]'s values. Blank strings and nulls don't overwrite what [base] has.
         * (The native `AniyomiMapping.merged`.)
         */
        fun merged(base: SAnime, details: SAnime): SAnime = base.copy().also { out ->
            runCatching { details.url }.getOrNull()?.takeIf { it.isNotBlank() }?.let { out.url = it }
            runCatching { details.title }.getOrNull()?.takeIf { it.isNotBlank() }?.let { out.title = it }
            details.artist?.let { out.artist = it }
            details.author?.let { out.author = it }
            details.description?.let { out.description = it }
            details.genre?.let { out.genre = it }
            details.thumbnail_url?.let { out.thumbnail_url = it }
            details.background_url?.let { out.background_url = it }
            if (details.status != SAnime.UNKNOWN) out.status = details.status
            out.update_strategy = details.update_strategy
            out.fetch_type = details.fetch_type
            out.season_number = details.season_number
            out.memo = details.memo
            out.initialized = true
        }

        fun episode(episode: SEpisode): JsonObject = buildJsonObject {
            put("url", episode.url)
            put("name", episode.name)
            put("episodeNumber", episode.episode_number)
            put("dateUpload", episode.date_upload)
            put("scanlator", episode.scanlator)
            put("fillermark", episode.fillermark)
            put("previewUrl", episode.preview_url)
            put("summary", episode.summary)
            if (episode.memo.isNotEmpty()) put("memo", episode.memo)
        }

        fun episodeFrom(o: JsonObject): SEpisode = SEpisode.create().apply {
            url = o.string("url")
            name = o.stringOrNull("name").orEmpty()
            episode_number = (o["episodeNumber"] as? JsonPrimitive)?.content?.toFloatOrNull() ?: -1f
            date_upload = (o["dateUpload"] as? JsonPrimitive)?.content?.toLongOrNull() ?: 0L
            scanlator = o.stringOrNull("scanlator")
            fillermark = (o["fillermark"] as? JsonPrimitive)?.content == "true"
            preview_url = o.stringOrNull("previewUrl")
            summary = o.stringOrNull("summary")
            (o["memo"] as? JsonObject)?.let { memo = it }
        }

        /** The native `AniyomiMapping.stream`: quality from the resolution or the title, the source's headers as a fallback. */
        fun video(video: Video, http: AnimeHttpSource?, hosterName: String?): JsonObject = buildJsonObject {
            val title = video.videoTitle.ifBlank { null }
            put("url", video.videoUrl)
            put("quality", video.resolution?.let { "${it}p" } ?: title?.let { RESOLUTION.find(it)?.value?.lowercase() })
            put("title", title)
            put("hoster", hosterLabel(hosterName))
            put("preferred", video.preferred)
            val headers = video.headers ?: runCatching { http?.headers }.getOrNull()
            put("headers", buildJsonObject { headers?.forEach { (name, value) -> put(name, value) } })
            put("subtitleTracks", tracks(video.subtitleTracks, "Subtitles"))
            put("subtitles", tracks(video.subtitleTracks, "Subtitles"))
            put("audioTracks", tracks(video.audioTracks, "Audio"))
            put(
                "timestamps",
                buildJsonArray {
                    for (stamp in video.timestamps) {
                        add(
                            buildJsonObject {
                                put("type", stamp.type.name)
                                put("name", stamp.name)
                                put("start", stamp.start)
                                put("end", stamp.end)
                            },
                        )
                    }
                },
            )
        }

        private fun tracks(tracks: List<eu.kanade.tachiyomi.animesource.model.Track>, fallback: String) = buildJsonArray {
            for (track in tracks) {
                add(
                    buildJsonObject {
                        put("url", track.url)
                        put("lang", track.lang)
                        put("label", track.lang.ifBlank { fallback })
                    },
                )
            }
        }
    }
}
