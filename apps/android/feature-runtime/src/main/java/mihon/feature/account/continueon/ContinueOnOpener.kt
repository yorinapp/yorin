package mihon.feature.account.continueon

import android.content.Context
import cafe.adriel.voyager.navigator.Navigator
import eu.kanade.tachiyomi.ui.browse.migration.search.MigrateSearchScreen
import eu.kanade.tachiyomi.ui.home.HomeTabBus
import eu.kanade.tachiyomi.ui.home.HomeTabRequest
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import kotlinx.coroutines.CancellationException
import mihon.app.di.appGraph
import mihon.feature.media.ui.detail.MediaSourceMissingException
import mihon.feature.media.ui.detail.PlayPress
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import yorin.account.Keys
import yorin.account.NowPlayingRecord
import yorin.navigation.Route
import mihon.app.di.FeatureRuntimeGraph as AppGraph

/** A reading record whose source this device doesn't have: what the "isn't installed here" sheet needs. */
data class MissingSource(
    val sourceId: Long,
    val sourceName: String,
    val url: String,
    val title: String,
    val cover: String?,
    val deviceName: String,
    val unitLabel: String?,
    val page: Int,
)

/**
 * A tap on a Continue on card: the reader at the other device's page, or the player at its position. Manga whose source
 * is missing come back as a [MissingSource] for the sheet; media never stops (it plays from the providers installed
 * here, or the title page opens on Where to watch).
 */
object ContinueOnOpener {

    /** Opens [item]'s record; returns the missing source for the sheet, else null. */
    suspend fun open(context: Context, navigator: Navigator, item: ContinueOnItem, positionMs: Long): MissingSource? {
        return openRecord(context, navigator, item.record, positionMs, item.deviceName)
    }

    /** Opens a standalone [record] (e.g. from Android TV Watch Next). */
    suspend fun openRecord(
        context: Context,
        navigator: Navigator,
        record: NowPlayingRecord,
        positionMs: Long = record.position,
        deviceName: String = "",
    ): MissingSource? {
        return when (record.kind) {
            NowPlayingRecord.Kind.MEDIA -> {
                openMedia(context, navigator, record, positionMs)
                null
            }
            else -> openReading(context, navigator, record, deviceName)
        }
    }

    private suspend fun openReading(
        context: Context,
        navigator: Navigator,
        record: NowPlayingRecord,
        deviceName: String,
    ): MissingSource? {
        val parsed = Keys.parseItem(record.itemKey) ?: return null
        val graph = context.appGraph
        val title = record.title ?: parsed.url
        if (graph.sourceManager.get(parsed.sourceId) == null) {
            return MissingSource(
                sourceId = parsed.sourceId,
                sourceName = record.source?.name.orEmpty(),
                url = parsed.url,
                title = title,
                cover = record.cover,
                deviceName = deviceName,
                unitLabel = record.unitLabel,
                page = ContinueOnFormat.page(record),
            )
        }
        val manga = graph.yorinAccount.mangaSource
        val id = manga.title(parsed.sourceId, parsed.url)?.id
            ?: manga.insert(parsed.sourceId, parsed.url, title, record.cover, null)
        val chapter = manga.chapters(id, listOf(record.unitKey.removePrefix("ch:"))).firstOrNull()
        if (chapter == null) {
            navigator.push(graph.routeRegistry.resolve(Route.MangaDetail(id, fromSource = true)))
        } else {
            context.startActivity(ReaderActivity.newIntent(context, id, chapter.id, record.position.toInt()))
        }
        return null
    }

    /** "Find on another source": the title is made here from the record and the migrate search takes it from there. */
    suspend fun findElsewhere(context: Context, navigator: Navigator, missing: MissingSource) {
        val id = migrationId(context, missing)
        val screen = if (id != null) {
            MigrateSearchScreen(id)
        } else {
            context.appGraph.routeRegistry.resolve(Route.GlobalSearch(missing.title))
        }
        navigator.push(screen)
    }

    suspend fun migrationId(context: Context, missing: MissingSource): Long? {
        val manga = context.appGraph.yorinAccount.mangaSource
        return try {
            manga.title(missing.sourceId, missing.url)?.id
                ?: manga.insert(missing.sourceId, missing.url, missing.title, missing.cover, null)
        } catch (e: CancellationException) {
            throw e
        } catch (_: Exception) {
            null
        }
    }

    /** "Install <Source>": Browse's extensions with the name searched. */
    suspend fun install(missing: MissingSource) {
        HomeTabBus.openTab(HomeTabRequest.Browse(toExtensions = true, query = missing.sourceName.ifBlank { null }))
    }

    private suspend fun openMedia(context: Context, navigator: Navigator, record: NowPlayingRecord, positionMs: Long) {
        val parsed = Keys.parseItem(record.itemKey) ?: return
        val graph = context.appGraph
        val media = graph.mediaRepository.getByUrlAndSourceId(parsed.url, parsed.sourceId)
        if (media == null) {
            // Not in this device's media library: the title page, or a search for it when its source is missing.
            navigator.push(
                if (graph.mediaSourceAvailable(parsed.sourceId)) {
                    graph.mediaScreen(parsed.sourceId, parsed.url, record.title, record.cover)
                } else {
                    graph.routeRegistry.resolve(Route.GlobalSearch(record.title.orEmpty()))
                },
            )
            return
        }
        val episodes = graph.mediaEpisodeRepository.getByMediaId(media.id)
        val episode = episodes.firstOrNull {
            if (media.kind ==
                MediaKind.MOVIE
            ) {
                true
            } else {
                Keys.episode(it.seasonNumber, it.episodeNumber) == record.unitKey
            }
        }
        if (episode == null) {
            navigator.push(graph.mediaScreen(media.sourceId, media.url, media.title, media.thumbnailUrl))
            return
        }
        // The other device's position is this episode's saved one, which the player starts from.
        if (positionMs > 0) {
            graph.mediaEpisodeRepository.updateProgress(
                episode.id,
                seen = false,
                positionMs = positionMs,
                durationMs = maxOf(episode.durationMs, record.length),
            )
        }
        val launcher = graph.mediaPlaybackLauncher
        try {
            launcher.pressPlay(context, media, episode.id)
        } catch (e: MediaSourceMissingException) {
            launcher.askWhereToWatch(
                media,
                episode.id,
                PlayPress.Note.NotInstalled(record.source?.name?.ifBlank { null } ?: record.provider?.name.orEmpty()),
            )
            navigator.push(graph.mediaScreen(media.sourceId, media.url, media.title, media.thumbnailUrl))
        }
    }

    private fun AppGraph.mediaScreen(sourceId: Long, url: String, title: String?, cover: String?) =
        routeRegistry.resolve(Route.MediaDetail(sourceId, url, title.orEmpty(), cover))

    private fun AppGraph.mediaSourceAvailable(sourceId: Long): Boolean =
        sourceId == MediaSources.STREMIO_ID ||
            sourceId == MediaSources.ANILIST_ID ||
            mediaSourceManager.installed.value?.containsKey(sourceId) == true
}
