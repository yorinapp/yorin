package mihon.feature.tv

import android.content.Intent
import android.webkit.WebSettings
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerApi
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.ShowRelation
import mihon.feature.media.core.StreamKind
import mihon.feature.media.download.DownloadPhase
import mihon.feature.media.runtime.ChallengeRequired
import mihon.feature.media.seasons.AnimeSeason
import mihon.feature.media.seasons.AnimeSeasonRowModel
import mihon.feature.media.switcher.EntryChoice
import mihon.feature.media.switcher.SourceChooseSheet
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.switcher.WatchNeedsChoice
import mihon.feature.media.torrent.TorrentWarningDialog
import mihon.feature.media.tracking.TrackRow
import mihon.feature.media.tracking.TrackerScope
import mihon.feature.media.tracking.TrackingNotice
import mihon.feature.media.tracking.TrackingTexts
import mihon.feature.media.tracking.tv.TvRec
import mihon.feature.media.tracking.ui.TrackPromptDialog
import mihon.feature.media.tracking.ui.TrackSearchDialog
import mihon.feature.media.tracking.ui.TrackerSlot
import mihon.feature.media.tracking.ui.TrackingSheet
import mihon.feature.media.ui.MediaErrorState
import mihon.feature.media.ui.detail.EpisodeRow
import mihon.feature.media.ui.detail.MediaDetailViewModel
import mihon.feature.media.ui.detail.PlayPress
import mihon.feature.media.ui.detail.ShowKindTheme
import mihon.feature.media.ui.detail.StreamPickerMode
import mihon.feature.media.ui.detail.StreamPickerSheet
import mihon.feature.media.ui.library.episodeLabel
import mihon.feature.media.ui.mediaErrorMessage
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route
import yorin.navigation.SettingsSection

class TvMediaDetailScreen(
    val sourceId: Long,
    val url: String,
    val title: String = "",
    val posterUrl: String? = null,
    /** The AniList entry the anime season row switched to (docs/anime-seasons.md). */
    private val seasonAnilistId: Long? = null,
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val haptic = LocalHapticFeedback.current
        val viewModel = assistedMetroViewModel<MediaDetailViewModel, MediaDetailViewModel.Factory> {
            create(sourceId, url, seasonAnilistId)
        }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val downloads by viewModel.downloads.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        val addonsName = stringResource(MR.strings.media_watch_addons)
        LaunchedEffect(state.kind) {
            if (state.kind == MediaKind.ANIME) viewModel.loadWatchChoices(addonsName)
        }
        var pickerFor by remember { mutableStateOf<EpisodeRow?>(null) }
        var pendingChallenge by rememberSaveable { mutableStateOf<String?>(null) }
        var trackingSheet by remember { mutableStateOf(false) }
        var switchingTo by remember { mutableStateOf<String?>(null) }
        var choosing by remember { mutableStateOf<EntryChoice?>(null) }
        var promptFor by remember { mutableStateOf<Pair<List<AnimeTrackerApi>, () -> Unit>?>(null) }
        val openTrackingSettings = { appNavigator.push(Route.Settings(SettingsSection.TRACKING)) }

        var pickerNote by remember { mutableStateOf<PlayPress.Note?>(null) }
        val openPicker: (EpisodeRow, PlayPress.Note?) -> Unit = { row, note ->
            pickerNote = note
            pickerFor = row
        }
        val startPlayback: (EpisodeRow?, MediaStream?, String?) -> Unit = { row, stream, onlySource ->
            scope.launch {
                try {
                    viewModel.play(context, row, stream, onlySource)
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    val target = row ?: state.resume
                    if (onlySource != null && target != null) {
                        openPicker(target, PlayPress.Note.Failed(onlySource))
                        return@launch
                    }
                    val result = snackbar.showSnackbar(
                        message = mediaErrorMessage(context, e),
                        actionLabel = context.stringResource(MR.strings.action_open_in_web_view)
                            .takeIf { e is ChallengeRequired },
                    )
                    if (e is ChallengeRequired && result == SnackbarResult.ActionPerformed) {
                        pendingChallenge = e.host
                        appNavigator.push(Route.WebView(e.url, e.host))
                    }
                }
            }
        }
        // "Track on AniList?" once, before the first play of an entry nothing tracks.
        val playWith: (EpisodeRow?, MediaStream?, String?) -> Unit = { row, stream, onlySource ->
            scope.launch {
                val trackers = runCatching { viewModel.firstPlayPrompt() }.getOrDefault(emptyList())
                if (trackers.isEmpty()) {
                    startPlayback(row, stream, onlySource)
                } else {
                    promptFor = trackers to { startPlayback(row, stream, onlySource) }
                }
            }
        }
        val play: (EpisodeRow?, MediaStream?) -> Unit = { row, stream -> playWith(row, stream, null) }
        val playButton by remember { context.appGraph.playerPreferences.playButton }.collectAsState()
        val playSource by viewModel.playSource.collectAsStateWithLifecycle()
        // "When I press Play" (PlayPress): the last source, Where to watch, or the best stream.
        val pressPlay: (EpisodeRow?) -> Unit = { row ->
            val target = row ?: state.resume
            when (val action = PlayPress.decide(playButton, playSource)) {
                is PlayPress.Action.Ask -> if (target != null) openPicker(target, action.note) else play(row, null)
                is PlayPress.Action.PlayFrom -> playWith(row, null, action.source)
                PlayPress.Action.PlayBest -> play(row, null)
            }
        }
        val pickerRequest by viewModel.pickerRequests.collectAsStateWithLifecycle()
        LaunchedEffect(pickerRequest, state.media?.id, state.episodes) {
            val request = pickerRequest ?: return@LaunchedEffect
            viewModel.takePickerRequest(request)?.let { openPicker(it, request.note) }
        }
        LaunchedEffect(viewModel) {
            viewModel.bindFailures.collect { (name, error) ->
                snackbar.showSnackbar(context.stringResource(MR.strings.media_track_bind_failed, name, error))
            }
        }
        val notice by viewModel.trackingNotices.collectAsStateWithLifecycle()
        val mediaId = state.media?.id
        LaunchedEffect(notice?.id, mediaId) {
            val current = notice?.takeIf { it.mediaId == mediaId } ?: return@LaunchedEffect
            val result = snackbar.showSnackbar(
                message = TrackingTexts.text(context, current),
                actionLabel = TrackingTexts.action(context, current, canLogIn = true),
                withDismissAction = current.persistent,
                // A remote can't reach a snackbar's buttons: on TV, persistent notices time out instead.
                duration = if (current.persistent) SnackbarDuration.Long else SnackbarDuration.Short,
            )
            when {
                result == SnackbarResult.ActionPerformed && current.kind == TrackingNotice.Kind.AUTH -> {
                    viewModel.dismissNotice(current)
                    openTrackingSettings()
                }
                result == SnackbarResult.ActionPerformed -> viewModel.actOnNotice(current)
                else -> viewModel.dismissNotice(current)
            }
        }
        val catchUp = state.catchUp
        // On TV the question is a dialog: the remote can focus its buttons, Back answers "Not now".
        if (catchUp != null) {
            AlertDialog(
                onDismissRequest = { viewModel.answerCatchUp(false) },
                text = { Text(TrackingTexts.catchUp(context, catchUp)) },
                confirmButton = {
                    TextButton(onClick = { viewModel.answerCatchUp(true) }) {
                        Text(stringResource(MR.strings.media_track_catch_up_action))
                    }
                },
                dismissButton = {
                    TextButton(onClick = { viewModel.answerCatchUp(false) }) {
                        Text(stringResource(MR.strings.action_not_now))
                    }
                },
            )
        }

        // Back from the WebView: the cookies are in the shared jar; send its User-Agent too, then reload.
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
            pendingChallenge?.let { passed ->
                pendingChallenge = null
                val userAgent = runCatching { WebSettings.getDefaultUserAgent(context) }.getOrNull()
                viewModel.onChallengePassed(passed, userAgent)
            }
        }

        val openUrl: (String) -> Unit = { link ->
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, link.toUri())) }
        }
        val franchise = state.franchise
        val seasonRow = if (state.showsSeasonRow && franchise != null) {
            AnimeSeasonRowModel(
                list = franchise,
                current = state.currentAnilistId,
                searching = state.seasonSearching,
                missing = state.seasonMissing,
                sourceName = state.sourceName.orEmpty(),
                searchingOthers = state.seasonSearchingOthers,
            )
        } else {
            null
        }
        val selectSeason: (AnimeSeason) -> Unit = { season ->
            if (season.id != state.currentAnilistId && state.seasonSearching == null) {
                scope.launch {
                    val hit = viewModel.findSeason(season)
                    if (hit == null) {
                        haptic.performHapticFeedback(HapticFeedbackType.Reject)
                    } else if (hit.url != url) {
                        navigator.replace(TvMediaDetailScreen(sourceId, hit.url, hit.title, hit.cover, season.id))
                    }
                }
            }
        }
        // "Watching from": moves the entry to another source, or says the title isn't there.
        val switchSource: (WatchChoice) -> Unit = { choice ->
            scope.launch {
                switchingTo = choice.name
                try {
                    val moved = viewModel.switchSource(choice).media
                    if (moved.sourceId != sourceId || moved.url != url) {
                        navigator.replace(
                            TvMediaDetailScreen(moved.sourceId, moved.url, title, posterUrl),
                        )
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: WatchNeedsChoice) {
                    choosing = EntryChoice(e.sourceId, e.sourceName, e.query, e.identity, e.reason)
                } catch (_: Exception) {
                    val currentName = state.watchChoices
                        .firstOrNull { it.key == state.watchFrom }?.name
                        ?: context.stringResource(MR.strings.media_watch_all_sources)
                    snackbar.showSnackbar(
                        context.stringResource(
                            MR.strings.media_watch_not_found,
                            choice.name,
                            currentName,
                        ),
                    )
                } finally {
                    switchingTo = null
                }
            }
        }
        val openRelation: (ShowRelation) -> Unit = { relation ->
            scope.launch {
                val match = runCatching { viewModel.findRelation(relation) }.getOrNull()
                navigator.push(
                    if (match != null) {
                        TvMediaDetailScreen(match.sourceId, match.item.url, match.item.title, match.item.cover)
                    } else {
                        TvMediaDetailScreen(
                            MediaSources.ANILIST_ID,
                            AniListAnimeProvider.url(relation.anilistId),
                            relation.title,
                            relation.cover,
                        )
                    },
                )
            }
        }
        val openRec: (TvRec) -> Unit = { rec ->
            scope.launch {
                val resolved = context.appGraph.tvRecommendations.withImdb(rec)
                val url = resolved.stremioUrl ?: return@launch
                navigator.push(TvMediaDetailScreen(MediaSources.STREMIO_ID, url, rec.title, rec.poster))
            }
        }
        ShowKindTheme(state.showKind) {
            Box(Modifier.fillMaxSize().background(MaterialTheme.colorScheme.background)) {
                when {
                    state.detail == null && state.loading && state.media == null -> LoadingScreen()
                    state.detail == null && state.error != null && state.media == null -> Box(
                        Modifier.padding(top = 56.dp),
                    ) {
                        MediaErrorState(state.error!!, viewModel.host, viewModel::load)
                    }
                    else -> TvTitlePage(
                        state = state,
                        fallbackTitle = title,
                        fallbackCover = posterUrl,
                        seasonRow = seasonRow,
                        actions = TvTitleActions(
                            onPlay = pressPlay,
                            onApplyContinueOn = viewModel::applyContinueOnProgress,
                            onSources = { openPicker(it, null) },
                            onSetWatched = viewModel::setWatched,
                            onMarkPrevious = viewModel::markPreviousWatched,
                            onDownload = viewModel::download,
                            canDownload = { row ->
                                val phase = row.id?.let { downloads[it]?.phase }
                                phase == null || phase == DownloadPhase.FAILED
                            },
                            onToggleFavorite = viewModel::toggleFavorite,
                            onMoveToAnime = viewModel::moveToAnime,
                            onTrack = { trackingSheet = true },
                            onDub = { viewModel.setCategory(if (it) "dub" else "sub") },
                            onSourceSeason = viewModel::selectSeason,
                            onAnimeSeason = selectSeason,
                            onWatchFrom = switchSource,
                            onChooseAnother = { state.matchNote?.let { choosing = it.choice() } },
                            onTrailer = { openUrl("https://www.youtube.com/watch?v=$it") },
                            onOpenRelation = openRelation,
                            onOpenRec = openRec,
                        ),
                        switching = switchingTo,
                    )
                }
                SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(bottom = 80.dp))
            }
            TvDetailSheets(
                state = state,
                viewModel = viewModel,
                title = title,
                trackingSheet = trackingSheet,
                onTrackingDismiss = { trackingSheet = false },
                openTrackingSettings = openTrackingSettings,
                openUrl = openUrl,
                promptFor = promptFor,
                onPromptDone = { promptFor = null },
                pickerFor = pickerFor,
                pickerNote = pickerNote,
                onPickerDone = {
                    pickerFor = null
                    pickerNote = null
                },
                play = play,
            )
            choosing?.let { choice ->
                SourceChooseSheet(
                    choice = choice,
                    onDismissRequest = { choosing = null },
                    onPick = { item ->
                        choosing = null
                        scope.launch {
                            switchingTo = choice.sourceName
                            try {
                                val moved = viewModel.switchToChosen(choice, item.url)
                                if (moved.sourceId != sourceId || moved.url != url) {
                                    navigator.replace(TvMediaDetailScreen(moved.sourceId, moved.url, title, posterUrl))
                                }
                            } catch (e: CancellationException) {
                                throw e
                            } catch (_: Exception) {
                                snackbar.showSnackbar(
                                    context.stringResource(
                                        MR.strings.media_watch_not_found,
                                        choice.sourceName,
                                        state.watchChoices.firstOrNull { it.key == state.watchFrom }?.name
                                            ?: context.stringResource(MR.strings.media_watch_all_sources),
                                    ),
                                )
                            } finally {
                                switchingTo = null
                            }
                        }
                    },
                )
            }
        }
    }
}

/** The page's sheets and dialogs, inside its identity so they share its accent. */
@Composable
private fun TvDetailSheets(
    state: MediaDetailViewModel.State,
    viewModel: MediaDetailViewModel,
    title: String,
    trackingSheet: Boolean,
    onTrackingDismiss: () -> Unit,
    openTrackingSettings: () -> Unit,
    openUrl: (String) -> Unit,
    promptFor: Pair<List<AnimeTrackerApi>, () -> Unit>?,
    onPromptDone: () -> Unit,
    pickerFor: EpisodeRow?,
    pickerNote: PlayPress.Note?,
    onPickerDone: () -> Unit,
    play: (EpisodeRow?, MediaStream?) -> Unit,
) {
    var manageTrackers by remember(trackingSheet) { mutableStateOf(false) }
    val displayTitle = state.detail?.item?.title ?: state.media?.title ?: title
    if (trackingSheet && state.tracks.isNotEmpty() && !manageTrackers) {
        TvMediaTrackingPanel(
            title = displayTitle,
            state = state,
            viewModel = viewModel,
            onManage = { manageTrackers = true },
            onDismissRequest = onTrackingDismiss,
        )
    } else if (trackingSheet) {
        val slots = (
            state.tracks.map { TrackerSlot(it.track.trackerId, it.api?.name.orEmpty(), it) } +
                state.unlinked.map { TrackerSlot(it.trackerId, it.name, null) }
            ).sortedBy { TrackerScope.trackerIds(state.kind).indexOf(it.trackerId) }
        TrackingSheet(
            slots = slots,
            trackerNames = TrackerScope.names(state.kind),
            onStatus = viewModel::setTrackStatus,
            onProgress = viewModel::setTrackProgress,
            onScore = viewModel::setPersonalScore,
            onRetry = viewModel::retryTrack,
            onLogIn = {
                onTrackingDismiss()
                openTrackingSettings()
            },
            onOpen = { row: TrackRow -> row.track.remoteUrl.takeIf { it.isNotBlank() }?.let(openUrl) },
            onRemove = viewModel::removeTrack,
            onAdd = viewModel::trackWith,
            onDismissRequest = onTrackingDismiss,
        )
    }
    state.searchFor?.let { api ->
        TrackSearchDialog(
            trackerName = api.name,
            initialQuery = state.detail?.item?.title ?: state.media?.title ?: title,
            search = viewModel::searchTracker,
            onPick = viewModel::pickSearchResult,
            onDismissRequest = viewModel::nextSearch,
        )
    }
    promptFor?.let { (trackers, then) ->
        TrackPromptDialog(
            trackerNames = trackers.map { it.name },
            onTrack = {
                onPromptDone()
                viewModel.answerPrompt(track = true)
                then()
            },
            onNotNow = {
                onPromptDone()
                viewModel.answerPrompt(track = false)
                then()
            },
        )
    }
    val context = LocalContext.current
    var torrentWarning by remember { mutableStateOf<Pair<EpisodeRow, MediaStream>?>(null) }
    torrentWarning?.let { (row, stream) ->
        TorrentWarningDialog(
            onConfirm = {
                torrentWarning = null
                viewModel.markTorrentWarningSeen()
                play(row, stream)
            },
            onDismissRequest = { torrentWarning = null },
        )
    }
    val downloadPicker by viewModel.downloadPicker.collectAsStateWithLifecycle()
    downloadPicker?.let { row ->
        StreamPickerSheet(
            if (state.movieLayout) {
                state.detail?.item?.title ?: state.media?.title ?: title
            } else {
                episodeLabel(row.season, row.number)
            },
            lanes = { viewModel.lanes(row) },
            torrentGate = remember(row) { context.appGraph.torrentStreaming.gate() },
            onDismissRequest = viewModel::dismissDownloadPicker,
            onPick = { viewModel.downloadWith(row, it) },
            anime = state.kind == MediaKind.ANIME,
            mode = StreamPickerMode.DOWNLOAD,
        )
    }
    pickerFor?.let { row ->
        val episodeTitle = if (state.movieLayout) displayTitle else "$displayTitle · ${episodeCaption(row)}"
        val onPick: (MediaStream) -> Unit = { stream ->
            onPickerDone()
            viewModel.rememberPlaySource(stream)
            if (viewModel.needsTorrentWarning(stream)) {
                torrentWarning = row to stream
            } else {
                play(row, stream)
            }
        }
        val torrentGate = remember(row) { context.appGraph.torrentStreaming.gate() }
        val anime = state.kind == MediaKind.ANIME
        val kind = when (state.category) {
            "sub" -> StreamKind.SUB
            "dub" -> StreamKind.DUB
            else -> null
        }
        val playSource by viewModel.playSource.collectAsStateWithLifecycle()
        val onPlayBest = {
            onPickerDone()
            play(row, null)
        }
        TvSourcesPicker(
            episodeTitle,
            lanes = { viewModel.lanes(row) },
            torrentGate = torrentGate,
            onDismissRequest = onPickerDone,
            onPick = onPick,
            anime = anime,
            kind = kind,
            onPlayBest = onPlayBest,
            continueSource = playSource.ifBlank { null },
            note = pickerNote?.let { PlayPress.text(it) },
            choices = state.watchChoices,
        )
    }
}
