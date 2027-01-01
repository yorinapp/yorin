package mihon.feature.media.ui.detail

import android.content.Intent
import android.webkit.WebSettings
import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateContentSize
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SnackbarDuration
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
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.core.net.toUri
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.data.track.anime.AnimeTrackerApi
import eu.kanade.tachiyomi.ui.setting.SettingsScreen
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.account.AndroidLocalLibrary
import mihon.feature.account.RecommendDialog
import mihon.feature.account.rememberCanRecommend
import mihon.feature.media.anilist.AniListAnimeProvider
import mihon.feature.media.anilist.AniListMatchSheet
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.ShowRelation
import mihon.feature.media.core.StreamKind
import mihon.feature.media.runtime.ChallengeRequired
import mihon.feature.media.seasons.AnimeSeasonRowActions
import mihon.feature.media.seasons.AnimeSeasonRowModel
import mihon.feature.media.switcher.EntryChoice
import mihon.feature.media.switcher.PrefetchSourceIcons
import mihon.feature.media.switcher.SourceChooseSheet
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.switcher.WatchNeedsChoice
import mihon.feature.media.switcher.WatchSourceFailed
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
import mihon.feature.media.ui.MediaChips
import mihon.feature.media.ui.MediaErrorState
import mihon.feature.media.ui.library.MediaCategoriesScreen
import mihon.feature.media.ui.library.MediaCategorySheet
import mihon.feature.media.ui.library.MediaSections
import mihon.feature.media.ui.library.episodeLabel
import mihon.feature.media.ui.library.formatNumber
import mihon.feature.media.ui.mediaErrorMessage
import mihon.feature.suggestions.SuggestionsSeeAllScreen
import mihon.feature.tv.TvSourcesPicker
import mihon.feature.tv.TvTitleActions
import mihon.feature.tv.TvTitlePage
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.BookmarkAdd
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.roundedfilled.Bookmark
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.SnackbarHost
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.LocalIsTv
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.tvInitialFocus

/** A media entry from a source: the show page (see docs/media-show-page.md). */
class MediaDetailScreen(
    private val sourceId: Long,
    private val url: String,
    private val title: String? = null,
    private val cover: String? = null,
    /** The AniList entry the anime season row switched to (docs/anime-seasons.md). */
    private val seasonAnilistId: Long? = null,
) : Screen() {

    fun shows(sourceId: Long, url: String) = this.sourceId == sourceId && this.url == url

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val haptic = LocalHapticFeedback.current
        val viewModel = assistedMetroViewModel<MediaDetailViewModel, MediaDetailViewModel.Factory> {
            create(sourceId, url, seasonAnilistId)
        }
        val state by viewModel.state.collectAsStateWithLifecycle()
        val snackbar = remember { SnackbarHostState() }
        val addonsName = stringResource(MR.strings.media_watch_addons)
        LaunchedEffect(state.kind) {
            if (state.kind == MediaKind.ANIME) viewModel.loadWatchChoices(addonsName)
        }
        var pickerFor by remember { mutableStateOf<EpisodeRow?>(null) }
        var watchSheetFor by remember { mutableStateOf<EpisodeRow?>(null) }
        var watchNote by remember { mutableStateOf<PlayPress.Note?>(null) }
        var pendingChallenge by rememberSaveable { mutableStateOf<String?>(null) }
        var trackingSheet by remember { mutableStateOf(false) }
        var matchAniList by remember { mutableStateOf(false) }
        val canRecommend = rememberCanRecommend()
        var recommending by remember { mutableStateOf(false) }
        var switchingTo by remember { mutableStateOf<String?>(null) }
        var choosing by remember { mutableStateOf<EntryChoice?>(null) }
        var categorySheet by remember { mutableStateOf(false) }
        var displaySheet by remember { mutableStateOf(false) }
        var searchOpen by rememberSaveable { mutableStateOf(false) }
        var resolving by remember { mutableStateOf<Long?>(null) }
        var selectedTab by rememberSaveable { mutableStateOf(ShowTab.EPISODES.name) }
        var promptFor by remember { mutableStateOf<Pair<List<AnimeTrackerApi>, () -> Unit>?>(null) }
        val openTrackingSettings = { navigator.push(SettingsScreen(SettingsScreen.Destination.Tracking)) }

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
                        navigator.push(WebViewScreen(e.url, e.host))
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
        val playSource by viewModel.playSource.collectAsStateWithLifecycle()
        val playedFrom by viewModel.playedFrom.collectAsStateWithLifecycle()
        // "When I press Play" (PlayPress): the last source, Where to watch, or the best stream.
        val pressPlay: (EpisodeRow?) -> Unit = { row ->
            val target = row ?: state.resume
            val watchingFrom = state.watchFrom
                ?.takeIf { it != WatchChoice.ADDONS }
                ?.let { from -> state.watchChoices.firstOrNull { it.key == from }?.name }
            // A metadata provider (AniList...) is never a stream source (ResumeSource).
            val played = playSource?.takeUnless(mihon.feature.media.core.ResumeSource::isMetadataOnly)
            val picked = watchingFrom?.takeUnless(mihon.feature.media.core.ResumeSource::isMetadataOnly)
            when (val action = PlayPress.press(played, watchingFrom = picked)) {
                is PlayPress.Action.Ask -> if (target != null) openPicker(target, action.note) else play(row, null)
                is PlayPress.Action.PlayFrom -> playWith(row, null, action.source)
                PlayPress.Action.PlayBest -> play(row, null)
            }
        }
        val pickerRequest by viewModel.pickerRequests.collectAsStateWithLifecycle()
        val isTvNow = LocalIsTv.current
        LaunchedEffect(pickerRequest, state.media?.id, state.episodes, state.watchChoices) {
            val request = pickerRequest ?: return@LaunchedEffect
            viewModel.takePickerRequest(request)?.let { row ->
                if (!isTvNow && state.kind == MediaKind.ANIME && state.watchChoices.isNotEmpty()) {
                    watchNote = request.note
                    watchSheetFor = row
                } else {
                    openPicker(row, request.note)
                }
            }
        }
        LaunchedEffect(viewModel) {
            viewModel.bindFailures.collect { (name, error) ->
                snackbar.showSnackbar(context.stringResource(MR.strings.media_track_bind_failed, name, error))
            }
        }
        val tv = LocalIsTv.current
        val notice by viewModel.trackingNotices.collectAsStateWithLifecycle()
        val mediaId = state.media?.id
        LaunchedEffect(notice?.id, mediaId) {
            val current = notice?.takeIf { it.mediaId == mediaId } ?: return@LaunchedEffect
            val result = snackbar.showSnackbar(
                message = TrackingTexts.text(context, current),
                actionLabel = TrackingTexts.action(context, current, canLogIn = true),
                withDismissAction = current.persistent,
                // A remote can't reach a snackbar's buttons: on TV, persistent notices time out instead.
                duration = when {
                    !current.persistent -> SnackbarDuration.Short
                    tv -> SnackbarDuration.Long
                    else -> SnackbarDuration.Indefinite
                },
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
        if (tv && catchUp != null) {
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
        LaunchedEffect(catchUp) {
            if (catchUp == null || tv) return@LaunchedEffect
            val result = snackbar.showSnackbar(
                message = TrackingTexts.catchUp(context, catchUp),
                actionLabel = context.stringResource(MR.strings.media_track_catch_up_action),
                withDismissAction = true,
                duration = SnackbarDuration.Indefinite,
            )
            viewModel.answerCatchUp(result == SnackbarResult.ActionPerformed)
        }

        // Back from the WebView: the cookies are in the shared jar; send its User-Agent too, then reload.
        LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
            pendingChallenge?.let { passed ->
                pendingChallenge = null
                val userAgent = runCatching { WebSettings.getDefaultUserAgent(context) }.getOrNull()
                viewModel.host?.challengePassed(passed, userAgent)
                viewModel.load()
            }
        }

        val downloads by viewModel.downloads.collectAsStateWithLifecycle()
        val downloadSource by viewModel.downloadSource.collectAsStateWithLifecycle()
        val selection by viewModel.selection.collectAsStateWithLifecycle()
        BackHandler(enabled = selection != null, onBack = viewModel::endSelection)
        val pageTitle = state.detail?.item?.title?.ifBlank { null } ?: state.media?.title ?: title.orEmpty()
        val openUrl: (String) -> Unit = { link ->
            runCatching { context.startActivity(Intent(Intent.ACTION_VIEW, link.toUri())) }
        }
        val openCategories = {
            viewModel.loadCategories()
            categorySheet = true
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
        val seasonActions = AnimeSeasonRowActions(
            // Another season loads in place of this page: the stack doesn't grow and Back still leaves.
            onSelect = { season ->
                if (season.id != state.currentAnilistId && state.seasonSearching == null) {
                    scope.launch {
                        val hit = viewModel.findSeason(season)
                        if (hit == null) {
                            haptic.performHapticFeedback(HapticFeedbackType.Reject)
                        } else if (hit.url != url) {
                            navigator.replace(MediaDetailScreen(sourceId, hit.url, hit.title, hit.cover, season.id))
                        }
                    }
                }
            },
            onSearchOthers = { season ->
                if (!state.seasonSearchingOthers) {
                    scope.launch {
                        val match = viewModel.findSeasonElsewhere(season)
                        navigator.push(
                            if (match != null) {
                                MediaDetailScreen(match.sourceId, match.item.url, match.item.title, match.item.cover)
                            } else {
                                MediaDetailScreen(
                                    MediaSources.ANILIST_ID,
                                    AniListAnimeProvider.url(season.id),
                                    season.englishTitle ?: season.title,
                                    season.cover,
                                )
                            },
                        )
                    }
                }
            },
        )
        // "Watching from": moves the entry to another source, or says the title isn't there.
        val switchSource: (WatchChoice, Double?) -> Unit = { choice, thenPlay ->
            scope.launch {
                switchingTo = choice.name
                try {
                    val moved = viewModel.switchSource(choice).media
                    // A tap on a source in the sheet plays from it once the title has moved there.
                    if (thenPlay != null) viewModel.playMoved(context, moved, thenPlay, choice.name)
                    if (moved.sourceId != sourceId || moved.url != url) {
                        navigator.replace(
                            MediaDetailScreen(moved.sourceId, moved.url, title, cover),
                        )
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: WatchNeedsChoice) {
                    choosing = EntryChoice(e.sourceId, e.sourceName, e.query, e.identity, e.reason)
                } catch (e: Exception) {
                    val currentName = state.watchChoices
                        .firstOrNull { it.key == state.watchFrom }?.name
                        ?: context.stringResource(MR.strings.media_watch_all_sources)
                    snackbar.showSnackbar(
                        if (e is WatchSourceFailed) {
                            context.stringResource(MR.strings.media_watch_failed, choice.name, e.reason, currentName)
                        } else {
                            context.stringResource(MR.strings.media_watch_not_found, choice.name, currentName)
                        },
                    )
                } finally {
                    switchingTo = null
                }
            }
        }
        val openRelation: (ShowRelation) -> Unit = { relation ->
            scope.launch {
                resolving = relation.anilistId
                val match = runCatching { viewModel.findRelation(relation) }.getOrNull()
                resolving = null
                navigator.push(
                    if (match != null) {
                        MediaDetailScreen(match.sourceId, match.item.url, match.item.title, match.item.cover)
                    } else {
                        MediaDetailScreen(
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
                navigator.push(MediaDetailScreen(MediaSources.STREMIO_ID, url, rec.title, rec.poster))
            }
        }
        val isTv = LocalIsTv.current
        val suggestions = state.suggestionsTarget()
            ?.takeIf { state.showKind == ShowKind.ANIME && viewModel.host != null }
        val openSuggestions: ((SuggestionsSeeAllScreen.Page) -> Unit)? = suggestions?.let { target ->
            { page -> navigator.push(SuggestionsSeeAllScreen(target, page)) }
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
                    isTv -> TvTitlePage(
                        state = state,
                        fallbackTitle = title,
                        fallbackCover = cover,
                        seasonRow = seasonRow,
                        actions = TvTitleActions(
                            onPlay = pressPlay,
                            onSources = { pickerFor = it },
                            onToggleFavorite = viewModel::toggleFavorite,
                            onMoveToAnime = viewModel::moveToAnime,
                            onTrack = { trackingSheet = true },
                            onDub = { viewModel.setCategory(if (it) "dub" else "sub") },
                            onSourceSeason = viewModel::selectSeason,
                            onAnimeSeason = seasonActions.onSelect,
                            onWatchFrom = { switchSource(it, null) },
                            onChooseAnother = { state.matchNote?.let { choosing = it.choice() } },
                            onTrailer = { openUrl("https://www.youtube.com/watch?v=$it") },
                            onOpenRelation = openRelation,
                            onOpenRec = openRec,
                            onSuggestions = openSuggestions,
                        ),
                        switching = switchingTo,
                    )
                    else -> ShowPage(
                        state = state,
                        fallbackTitle = title,
                        fallbackCover = cover,
                        actions = ShowPageActions(
                            onBack = navigator::pop,
                            onToggleFavorite = viewModel::toggleFavorite,
                            onMoveToAnime = viewModel::moveToAnime,
                            onEditCategories = openCategories,
                            onShare = {
                                val intent = Intent(Intent.ACTION_SEND).apply {
                                    type = "text/plain"
                                    putExtra(Intent.EXTRA_TEXT, viewModel.shareUrl())
                                }
                                context.startActivity(Intent.createChooser(intent, null))
                            },
                            onWebView = { navigator.push(WebViewScreen(viewModel.shareUrl(), pageTitle)) },
                            onOpenBrowser = { openUrl(viewModel.shareUrl()) },
                            onTrailer = { openUrl("https://www.youtube.com/watch?v=$it") },
                            onRefresh = viewModel::load,
                            onMarkAll = viewModel::markAllWatched,
                            onOpenTracking = { trackingSheet = true },
                            onOpenRelation = openRelation,
                            onOpenRec = openRec,
                            onPlay = pressPlay,
                            onPicker = { pickerFor = it },
                            onMatchAniList = { matchAniList = true }.takeIf {
                                sourceId != MediaSources.STREMIO_ID && sourceId != MediaSources.ANILIST_ID
                            },
                            onRecommend = { recommending = true }.takeIf { canRecommend },
                            onSuggestions = openSuggestions,
                        ),
                        resolving = resolving,
                        episodeActions = EpisodesTabActions(
                            onSeason = viewModel::selectSeason,
                            onDub = { viewModel.setCategory(if (it) "dub" else "sub") },
                            onQuery = viewModel::setQuery,
                            onToggleSearch = {
                                searchOpen = !searchOpen
                                if (!searchOpen) viewModel.setQuery("")
                            },
                            onOptions = { displaySheet = true },
                            onPlay = pressPlay,
                            onPicker = { pickerFor = it },
                            onWatched = viewModel::setWatched,
                            onPrevious = viewModel::markPreviousWatched,
                            onDownload = viewModel::download,
                            onDownloadAction = viewModel::downloadAction,
                            onChooseDownload = viewModel::chooseDownload,
                            onBulkDownload = viewModel::bulkDownload,
                            onSelect = viewModel::startSelection,
                            onToggleSelected = viewModel::toggleSelected,
                            onToggleSelectAll = { viewModel.toggleSelectAll(state.decorated()) },
                            onEndSelection = viewModel::endSelection,
                        ),
                        searchOpen = searchOpen,
                        selectedTab = selectedTab,
                        onSelectTab = { selectedTab = it.name },
                        seasonRow = seasonRow,
                        seasonActions = seasonActions,
                        downloads = downloads,
                        downloadSource = downloadSource,
                        selection = selection,
                    )
                }
                // The loading and error screens have no bar of their own; the page draws its own back button.
                val bare = state.detail == null && state.media == null && (state.loading || state.error != null)
                if (bare) {
                    AppBar(title = null, backgroundColor = Color.Transparent, navigateUp = navigator::pop)
                }
                val resume = state.resume?.let { state.displayed(it) }
                // Cached episodes can be played before (or without) the source answering.
                val playable = state.detail != null || state.episodes.isNotEmpty()
                // Movies have their own Play button; over episodes only, so it never covers cast or details.
                val selected = selection
                if (!isTv && selected != null && selectedTab == ShowTab.EPISODES.name) {
                    PlayCapsule(
                        label = stringResource(MR.strings.media_download_selected),
                        icon = MaterialSymbols.Rounded.Download,
                        onClick = viewModel::downloadSelected,
                        onLongClick = {},
                        enabled = selected.isNotEmpty(),
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .navigationBarsPadding()
                            .padding(bottom = 16.dp),
                    )
                } else if (!isTv && resume != null && playable && !state.movieLayout &&
                    selectedTab == ShowTab.EPISODES.name
                ) {
                    Column(
                        modifier = Modifier
                            .align(Alignment.BottomCenter)
                            .navigationBarsPadding()
                            .padding(bottom = 16.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                        verticalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        val dock = state.kind == MediaKind.ANIME && state.watchChoices.isNotEmpty()
                        Row(
                            horizontalArrangement = Arrangement.spacedBy(10.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            if (dock) {
                                WatchSourceChip(
                                    choices = state.watchChoices,
                                    current = state.watchFrom,
                                    playedFrom = playedFrom,
                                    dub = if (state.showsSubDub) state.category == "dub" else null,
                                    switching = switchingTo != null,
                                    onClick = { watchSheetFor = resume },
                                )
                            } else if (state.showsSubDub) {
                                SubDubToggle(
                                    dub = state.category == "dub",
                                    onDub = { viewModel.setCategory(if (it) "dub" else "sub") },
                                )
                            }
                            PlayCapsule(
                                label = if (state.started) {
                                    stringResource(MR.strings.media_resume, episodeLabel(resume.season, resume.number))
                                } else {
                                    stringResource(
                                        MR.strings.media_play_episode,
                                        episodeLabel(resume.season, resume.number),
                                    )
                                },
                                onClick = { pressPlay(resume) },
                                onLongClick = { if (dock) watchSheetFor = resume else pickerFor = resume },
                            )
                        }
                    }
                }
                SnackbarHost(snackbar, Modifier.align(Alignment.BottomCenter).padding(bottom = 80.dp))
            }
            Sheets(
                state = state,
                viewModel = viewModel,
                title = title,
                displaySheet = displaySheet,
                onDisplayDismiss = { displaySheet = false },
                trackingSheet = trackingSheet,
                onTrackingDismiss = { trackingSheet = false },
                openTrackingSettings = openTrackingSettings,
                categorySheet = categorySheet,
                onCategoryDismiss = { categorySheet = false },
                onEditCategories = { navigator.push(MediaCategoriesScreen(MediaSections.of(state.kind))) },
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
            watchSheetFor?.let { row ->
                val anime = state.kind == MediaKind.ANIME
                WatchFromSheet(
                    episodeLabel = episodeLabel(row.season, row.number),
                    title = state.detail?.item?.title ?: state.media?.title ?: title.orEmpty(),
                    choices = state.watchChoices,
                    current = state.watchFrom,
                    showsSubDub = state.showsSubDub && anime,
                    dub = state.category == "dub",
                    onDub = { viewModel.setCategory(if (it) "dub" else "sub") },
                    lanes = { viewModel.lanes(row) },
                    matchNote = state.matchNote,
                    note = watchNote?.let { PlayPress.text(it) },
                    onRetry = {
                        watchSheetFor = null
                        watchNote = null
                        pressPlay(row)
                    },
                    probe = { choice -> viewModel.probeSource(choice, row) },
                    onChooseAnother = { note ->
                        watchSheetFor = null
                        choosing = note.choice()
                    },
                    onPick = { choice ->
                        watchSheetFor = null
                        watchNote = null
                        if (choice.key == state.watchFrom) pressPlay(row) else switchSource(choice, row.number)
                    },
                    onServers = {
                        watchSheetFor = null
                        pickerFor = row
                    },
                    onAddons = {
                        watchSheetFor = null
                        pickerFor = row
                    },
                    onDismissRequest = {
                        watchSheetFor = null
                        watchNote = null
                    },
                )
            }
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
                                    navigator.replace(MediaDetailScreen(moved.sourceId, moved.url, title, cover))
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
            if (matchAniList) {
                AniListMatchSheet(
                    title = state.detail?.item?.title ?: state.media?.title ?: title.orEmpty(),
                    altTitle = state.detail?.item?.englishTitle,
                    onDismissRequest = { matchAniList = false },
                    onPick = {
                        matchAniList = false
                        viewModel.linkAniList(it.id.toLong(), it.idMal)
                    },
                )
            }
            if (recommending) {
                RecommendDialog(
                    kind = AndroidLocalLibrary.kindName(state.kind.value),
                    item = {
                        context.appGraph.yorinAccount.mediaItem(
                            state.media?.id,
                            sourceId,
                            url,
                            state.detail?.item?.title?.ifBlank { null } ?: state.media?.title ?: title.orEmpty(),
                            state.detail?.item?.cover ?: state.media?.thumbnailUrl ?: cover,
                        )
                    },
                    onDismiss = { recommending = false },
                )
            }
        }
    }
}

/** The page's sheets and dialogs, inside its identity so they share its accent. */
@Composable
private fun Sheets(
    state: MediaDetailViewModel.State,
    viewModel: MediaDetailViewModel,
    title: String?,
    displaySheet: Boolean,
    onDisplayDismiss: () -> Unit,
    trackingSheet: Boolean,
    onTrackingDismiss: () -> Unit,
    openTrackingSettings: () -> Unit,
    categorySheet: Boolean,
    onCategoryDismiss: () -> Unit,
    onEditCategories: () -> Unit,
    openUrl: (String) -> Unit,
    promptFor: Pair<List<AnimeTrackerApi>, () -> Unit>?,
    onPromptDone: () -> Unit,
    pickerFor: EpisodeRow?,
    pickerNote: PlayPress.Note?,
    onPickerDone: () -> Unit,
    play: (EpisodeRow?, MediaStream?) -> Unit,
) {
    if (displaySheet) {
        EpisodeDisplaySheet(
            display = state.display,
            isOwn = state.displayIsOwn,
            onChange = viewModel::setDisplay,
            onUseForAll = viewModel::useDisplayAsDefault,
            onDismissRequest = onDisplayDismiss,
        )
    }
    if (trackingSheet) {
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
    if (categorySheet) {
        viewModel.categoryEntry()?.let { entry ->
            MediaCategorySheet(
                entries = listOf(entry),
                categories = state.categories,
                onDismissRequest = onCategoryDismiss,
                onApply = viewModel::setCategories,
                onAddCategory = viewModel::addCategory,
                onEditCategories = onEditCategories,
            )
        }
    }
    state.searchFor?.let { api ->
        TrackSearchDialog(
            trackerName = api.name,
            initialQuery = state.detail?.item?.title ?: state.media?.title ?: title.orEmpty(),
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
    val torrentPreferences = remember { context.appGraph.torrentPreferences }
    // The first torrent the user picks waits for the P2P warning.
    PrefetchSourceIcons(state.watchChoices)
    var torrentWarning by remember { mutableStateOf<Pair<EpisodeRow, MediaStream>?>(null) }
    torrentWarning?.let { (row, stream) ->
        TorrentWarningDialog(
            onConfirm = {
                torrentWarning = null
                torrentPreferences.warningSeen.set(true)
                play(row, stream)
            },
            onDismissRequest = { torrentWarning = null },
        )
    }
    val downloadPicker by viewModel.downloadPicker.collectAsStateWithLifecycle()
    downloadPicker?.let { row ->
        StreamPickerSheet(
            if (state.movieLayout) {
                state.detail?.item?.title ?: state.media?.title ?: title.orEmpty()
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
        val episodeTitle = if (state.movieLayout) {
            state.detail?.item?.title ?: state.media?.title ?: title.orEmpty()
        } else {
            episodeLabel(row.season, row.number)
        }
        val onPick: (MediaStream) -> Unit = { stream ->
            onPickerDone()
            viewModel.rememberPlaySource(stream)
            if (stream.torrent != null && !torrentPreferences.warningSeen.get()) {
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
        if (LocalIsTv.current) {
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
        } else {
            StreamPickerSheet(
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
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun PlayCapsule(
    label: String,
    onClick: () -> Unit,
    onLongClick: () -> Unit,
    modifier: Modifier = Modifier,
    icon: ImageVector = MaterialSymbols.RoundedFilled.PlayArrow,
    enabled: Boolean = true,
) {
    val haptic = LocalHapticFeedback.current
    Row(
        modifier = modifier
            .then(tvInitialFocus())
            .shadow(10.dp, CircleShape)
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primary)
            .alpha(if (enabled) 1f else 0.5f)
            .combinedClickable(
                enabled = enabled,
                role = Role.Button,
                onClick = {
                    haptic.performHapticFeedback(HapticFeedbackType.Confirm)
                    onClick()
                },
                onLongClick = {
                    haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                    onLongClick()
                },
            )
            .padding(horizontal = 26.dp, vertical = 14.dp)
            .semantics { contentDescription = label },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, null, tint = MaterialTheme.colorScheme.onPrimary)
        Spacer(Modifier.width(6.dp))
        Text(label, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onPrimary)
    }
}

/** Sub | Dub beside the play button: two segments in a capsule, the chosen one filled with the accent. */
@Composable
internal fun SubDubToggle(dub: Boolean, onDub: (Boolean) -> Unit, modifier: Modifier = Modifier) {
    val haptic = LocalHapticFeedback.current
    val colors = MaterialTheme.colorScheme
    Row(
        modifier = modifier
            .shadow(8.dp, CircleShape)
            .clip(CircleShape)
            .background(colors.surfaceContainerHigh)
            .padding(3.dp),
        horizontalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        listOf(false to MR.strings.media_sub, true to MR.strings.media_dub).forEach { (value, label) ->
            val selected = value == dub
            Text(
                text = stringResource(label),
                style = MaterialTheme.typography.titleSmall,
                color = if (selected) colors.onPrimary else colors.onSurface,
                modifier = Modifier
                    .clip(CircleShape)
                    .background(if (selected) colors.primary else Color.Transparent)
                    .clickable(role = Role.Tab) {
                        if (!selected) {
                            haptic.performHapticFeedback(HapticFeedbackType.SegmentTick)
                            onDub(value)
                        }
                    }
                    .padding(horizontal = 16.dp, vertical = 11.dp),
            )
        }
    }
}
