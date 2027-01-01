package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import coil3.compose.AsyncImage
import coil3.compose.SubcomposeAsyncImage
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.account.continueon.ContinueOnFormat
import mihon.feature.account.continueon.continueOnHintCaption
import mihon.feature.account.continueon.deviceLabel
import mihon.feature.account.continueon.rememberContinueOnHint
import mihon.feature.media.core.AniListShowClient
import mihon.feature.media.core.ShowRelation
import mihon.feature.media.seasons.AnimeSeason
import mihon.feature.media.seasons.AnimeSeasonRowModel
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.tracking.tv.TvRec
import mihon.feature.media.ui.detail.EpisodeRow
import mihon.feature.media.ui.detail.MediaDetailViewModel
import mihon.feature.media.ui.detail.detailRows
import mihon.feature.media.ui.detail.rememberMoreLikeThis
import mihon.feature.media.ui.detail.seasonLabel
import mihon.feature.media.ui.detail.suggestionsTarget
import mihon.feature.media.ui.library.formatNumber
import mihon.feature.suggestions.SuggestionsSection
import mihon.feature.suggestions.SuggestionsSeeAllScreen
import mihon.feature.suggestions.suggestionsMenuPages
import mihon.feature.suggestions.title
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Mobile
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import shiori.domain.media.model.MediaKind
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import tachiyomi.presentation.core.util.tvRow
import yorin.account.Keys
import yorin.designsystem.theme.YorinFocusTokens

private val TitleRowPadding = PaddingValues(
    start = YorinFocusTokens.SafeHorizontal,
    end = YorinFocusTokens.SafeHorizontal,
    top = 12.dp,
    bottom = 16.dp,
)

/** What the TV title page's buttons and rows do; the show page's own handlers. */
class TvTitleActions(
    val onPlay: (EpisodeRow?) -> Unit = {},
    val onApplyContinueOn: suspend (episodeId: Long, positionMs: Long, durationMs: Long) -> Unit = { _, _, _ -> },
    val onSources: (EpisodeRow) -> Unit = {},
    val onToggleFavorite: () -> Unit = {},
    val onTrack: () -> Unit = {},
    val onDub: (Boolean) -> Unit = {},
    val onSourceSeason: (Double) -> Unit = {},
    val onAnimeSeason: (AnimeSeason) -> Unit = {},
    val onWatchFrom: (WatchChoice) -> Unit = {},
    val onSetWatched: ((EpisodeRow, Boolean) -> Unit)? = null,
    val onMarkPrevious: ((EpisodeRow) -> Unit)? = null,
    val onDownload: ((EpisodeRow) -> Unit)? = null,
    val canDownload: (EpisodeRow) -> Boolean = { true },
    /** "Not right? Choose another" for the title's automatic AniList match. */
    val onChooseAnother: () -> Unit = {},
    /** "Move to Anime", for a library title saved as TV or a movie that is anime. */
    val onMoveToAnime: () -> Unit = {},
    /** Opens the YouTube trailer with this id. */
    val onTrailer: (String) -> Unit = {},
    /** Opens a related anime from the Relations row. */
    val onOpenRelation: (ShowRelation) -> Unit = {},
    /** Opens a "More like this" title. */
    val onOpenRec: (TvRec) -> Unit = {},
    /** The full Suggestions and Recommendations pages, for an anime with that section. */
    val onSuggestions: ((SuggestionsSeeAllScreen.Page) -> Unit)? = null,
)

@Composable
fun TvTitlePage(
    state: MediaDetailViewModel.State,
    fallbackTitle: String?,
    fallbackCover: String?,
    seasonRow: AnimeSeasonRowModel?,
    actions: TvTitleActions,
    /** The source being switched to, while "Watching from" moves the title. */
    switching: String? = null,
) {
    val context = LocalContext.current
    val continueOn = remember { context.appGraph.continueOn }
    val hint = rememberContinueOnHint(state.media?.let { Keys.media(it.sourceId, it.url) })
    val scope = rememberCoroutineScope()
    val suggestions = state.suggestionsTarget().takeIf { state.kind == MediaKind.ANIME }
    TvTitleShowcase(
        state = state,
        fallbackTitle = fallbackTitle,
        fallbackCover = fallbackCover,
        seasonRow = seasonRow,
        actions = actions,
        switching = switching,
        recommendations = rememberMoreLikeThis(state, state.showKind).orEmpty(),
        suggestions = suggestions?.let { target -> { SuggestionsSection(target) } },
    ) {
        if (hint != null) {
            val row = if (state.movieLayout) {
                state.resume
            } else {
                state.decorated().firstOrNull { Keys.episode(it.season, it.number) == hint.record.unitKey }
            }
            if (row != null) {
                val position = hint.card.position(continueOn.now())
                TvPillButton(
                    label = stringResource(
                        MR.strings.continue_on_hint,
                        ContinueOnFormat.clock(position),
                        hint.deviceLabel(),
                    ),
                    subtitle = continueOnHintCaption(hint, continueOn.now()),
                    icon = MaterialSymbols.Rounded.Mobile,
                    onClick = {
                        scope.launch {
                            row.id?.let {
                                actions.onApplyContinueOn(it, position, maxOf(row.durationMs, hint.record.length))
                            }
                            actions.onPlay(row)
                        }
                    },
                )
            }
        }
    }
}

internal enum class TvTitleSection { Episodes, Similar, Cast, Details }

internal class TvTitleTab(val label: String, val selected: Boolean, val select: () -> Unit)

@Composable
internal fun TvTitleTabs(tabs: List<TvTitleTab>, summary: String) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = YorinFocusTokens.SafeHorizontal),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(16.dp),
    ) {
        Row(
            Modifier.weight(1f).horizontalScroll(rememberScrollState()).focusGroup().padding(vertical = 10.dp),
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            tabs.forEach { TvFilterPill(it.label, it.selected, it.select) }
        }
        Text(
            summary,
            style = TvType.Caption,
            color = TvPalette.TextSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.widthIn(max = 340.dp),
        )
    }
}

@Composable
internal fun TvTitleShowcase(
    state: MediaDetailViewModel.State,
    fallbackTitle: String? = null,
    fallbackCover: String? = null,
    seasonRow: AnimeSeasonRowModel? = null,
    actions: TvTitleActions = TvTitleActions(),
    switching: String? = null,
    recommendations: List<TvRec> = emptyList(),
    suggestions: (@Composable () -> Unit)? = null,
    continueAction: @Composable () -> Unit = {},
) {
    TvTheme(accent = if (state.kind == MediaKind.ANIME) TvModeAccents.Anime else TvModeAccents.Movies) {
        val detail = state.detail
        val info = state.info
        val anilist = info?.anilist
        val title = detail?.item?.title?.ifBlank { null } ?: state.media?.title ?: fallbackTitle.orEmpty()
        val cover = detail?.item?.cover ?: state.media?.thumbnailUrl ?: fallbackCover
        val backdrop = info?.cinemeta?.background ?: anilist?.banner ?: state.media?.backgroundUrl
        val description = detail?.description?.ifBlank { null } ?: anilist?.description ?: state.media?.description
        val genres = anilist?.genres.orEmpty().ifEmpty { info?.cinemeta?.genres.orEmpty() }
            .ifEmpty { detail?.genres.orEmpty().ifEmpty { detail?.item?.genres.orEmpty() } }
        val year = detail?.item?.year ?: anilist?.seasonYear ?: info?.cinemeta?.releaseInfo?.take(4)?.toIntOrNull()
        val movie = state.movieLayout
        val episodes = if (movie) emptyList() else state.decorated().distinctBy { it.url }
        val resume = state.resume?.let { next -> episodes.find { it.url == next.url } ?: state.displayed(next) }
        val count = episodes.size.takeIf { it > 0 } ?: anilist?.episodes
        val length = if (movie) {
            info?.cinemeta?.runtime ?: anilist?.durationMinutes?.let { stringResource(MR.strings.media_minutes, it) }
                ?: resume?.durationLabel()
        } else {
            count?.let { pluralStringResource(MR.plurals.media_episode_count, it, it) }
        }
        val facts = listOfNotNull(
            year?.toString(),
            length,
            genres.take(3).joinToString(", ").ifEmpty { null },
        ).joinToString("  ·  ")
        val director = stringResource(MR.strings.media_details_director)
        val writers = stringResource(MR.strings.media_details_writers)
        val cast = info?.tmdb?.cast.orEmpty().map { TvCastMember(it.name, it.character, it.profile) }
            .ifEmpty { anilist?.characters.orEmpty().map { TvCastMember(it.person.name, it.role, it.person.image) } }
            .ifEmpty { info?.cinemeta?.cast.orEmpty().map { TvCastMember(it, null, null) } }
            .plus(info?.cinemeta?.directors.orEmpty().map { TvCastMember(it, director, null) })
            .plus(info?.cinemeta?.writers.orEmpty().map { TvCastMember(it, writers, null) })
        val relations = remember(anilist) { AniListShowClient.watchable(anilist?.relations.orEmpty()) }
        val details = detailRows(detail, info, state.sourceName)
        val backdropItem = remember(backdrop, cover) { TvItem("backdrop", title, cover, backdrop, onClick = {}) }

        val playFocus = remember { FocusRequester() }
        val libraryFocus = remember { FocusRequester() }
        val scroll = rememberScrollState()
        val scope = rememberCoroutineScope()
        var moved by remember { mutableStateOf(false) }
        LaunchedEffect(resume != null) {
            withFrameNanos {}
            if (!moved) {
                (if (resume != null) playFocus else libraryFocus).requestFocus()
                scroll.scrollTo(0)
            }
        }

        val trailer = state.trailer ?: info?.tmdb?.trailerYoutube
        var selectedSection by remember(movie) { mutableStateOf<TvTitleSection?>(null) }
        val section = selectedSection ?: when {
            !movie -> TvTitleSection.Episodes
            cast.isNotEmpty() -> TvTitleSection.Cast
            else -> TvTitleSection.Similar
        }
        var more by remember { mutableStateOf(false) }
        var options by remember { mutableStateOf<EpisodeRow?>(null) }
        var choosingSource by remember { mutableStateOf(false) }
        val source = state.watchChoices.firstOrNull { it.key == state.watchFrom }?.name ?: state.sourceName
        val watching = switching?.let { stringResource(MR.strings.media_watch_switching, it) }
            ?: source?.let { stringResource(MR.strings.media_watching_from, it) }
        if (more) {
            val choices = mutableListOf<Pair<String, () -> Unit>>()
            if (state.watchChoices.isNotEmpty() && switching == null) {
                choices += (watching ?: stringResource(MR.strings.tvui_watch_from)) to { choosingSource = true }
            }
            if (state.showsSubDub) {
                val dub = state.category == "dub"
                choices += stringResource(if (dub) MR.strings.media_sub else MR.strings.media_dub) to {
                    actions.onDub(!dub)
                }
            }
            if (state.offersMoveToAnime) {
                choices += stringResource(MR.strings.media_move_to_anime) to actions.onMoveToAnime
            }
            if (state.matchNote != null) {
                choices += stringResource(MR.strings.media_match_choose_another) to actions.onChooseAnother
            }
            actions.onSuggestions?.let { open ->
                suggestionsMenuPages().forEach { page -> choices += stringResource(page.title) to { open(page) } }
            }
            choices += stringResource(MR.strings.tvui_tab_details) to { selectedSection = TvTitleSection.Details }
            TvSidePanel(
                eyebrow = title,
                title = stringResource(MR.strings.label_more),
                footerHint = stringResource(MR.strings.tvui_panel_back_closes),
                onDismissRequest = { more = false },
            ) { first ->
                itemsIndexed(choices) { index, (label, action) ->
                    TvPanelRow(
                        label = label,
                        selected = false,
                        modifier = if (index == 0) Modifier.focusRequester(first) else Modifier,
                        onClick = {
                            more = false
                            action()
                        },
                    )
                }
            }
        }
        options?.let { row ->
            TvEpisodeOptionsPanel(title, row, actions, onDismissRequest = { options = null })
        }
        if (choosingSource) {
            TvChoicePanel(
                title = stringResource(MR.strings.tvui_watch_from),
                choices = state.watchChoices.map { it.key to it.name },
                current = state.watchFrom,
                sources = state.watchChoices.associateBy { it.key },
                onDismissRequest = { choosingSource = false },
                onPick = { key ->
                    choosingSource = false
                    state.watchChoices.firstOrNull { it.key == key }
                        ?.takeIf { it.key != state.watchFrom }
                        ?.let(actions.onWatchFrom)
                },
            )
        }
        Box(
            Modifier
                .fillMaxSize()
                .background(TvBackground)
                .onPreviewKeyEvent {
                    if (it.type == KeyEventType.KeyDown) moved = true
                    false
                }
                .tvKeepFocus(playFocus, libraryFocus),
        ) {
            TvBackdrop(backdropItem)
            val safe = YorinFocusTokens.SafeHorizontal
            Column(
                Modifier.fillMaxSize().verticalScroll(scroll).padding(vertical = YorinFocusTokens.SafeVertical),
            ) {
                Column(Modifier.padding(start = safe).widthIn(max = TvDimens.TitleTextWidth)) {
                    TvTitleMark(title, info?.cinemeta?.logo)
                    Row(
                        Modifier.padding(top = 8.dp),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        info?.rating?.let { (value, _) ->
                            Text(
                                stringResource(MR.strings.tvui_rating, "%.1f".format(value)),
                                style = TvType.Label,
                                color = TvPalette.StarGold,
                            )
                        }
                        info?.tmdb?.certification?.takeIf { it.isNotBlank() }?.let {
                            Text(
                                it,
                                style = TvType.Caption,
                                modifier = Modifier.background(TvPalette.TrackOff, RoundedCornerShape(6.dp))
                                    .padding(horizontal = 7.dp, vertical = 1.dp),
                            )
                        }
                        Text(facts, style = TvType.Body, maxLines = 1, overflow = TextOverflow.Ellipsis)
                    }
                    description?.let { TvDescription(title, it, maxLines = 3) }
                }
                FlowRow(
                    modifier = Modifier.padding(horizontal = safe, vertical = 18.dp)
                        .onFocusChanged { if (it.hasFocus) scope.launch { scroll.animateScrollTo(0) } }
                        .tvRow().focusGroup(),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalArrangement = Arrangement.spacedBy(14.dp),
                ) {
                    val playLabel = when {
                        resume == null || !state.started -> stringResource(MR.strings.media_play)
                        movie -> stringResource(MR.strings.tvui_resume)
                        else -> stringResource(MR.strings.media_resume, resume.code())
                    }
                    TvPillButton(
                        label = listOfNotNull(playLabel, resume?.timeLeft()).joinToString(" · "),
                        icon = MaterialSymbols.RoundedFilled.PlayArrow,
                        onClick = { actions.onPlay(resume) },
                        primary = true,
                        enabled = resume != null,
                        modifier = Modifier.focusRequester(playFocus),
                    )
                    TvPillButton(
                        label = stringResource(MR.strings.tvui_where_to_watch),
                        onClick = { resume?.let(actions.onSources) },
                        enabled = resume != null,
                    )
                    TvPillButton(
                        label = stringResource(
                            if (state.favorite) MR.strings.in_library else MR.strings.add_to_library,
                        ),
                        icon = if (state.favorite) MaterialSymbols.Rounded.Check else MaterialSymbols.Rounded.Add,
                        onClick = actions.onToggleFavorite,
                        modifier = Modifier.focusRequester(libraryFocus),
                    )
                    if (trailer != null) {
                        TvPillButton(
                            label = stringResource(MR.strings.media_trailer),
                            onClick = { actions.onTrailer(trailer) },
                        )
                    }
                    TvCircleIconButton(
                        MaterialSymbols.Rounded.Sync,
                        stringResource(MR.strings.tvui_tracking_panel_title),
                        actions.onTrack,
                        active = state.tracks.isNotEmpty(),
                    )
                    TvCircleIconButton(
                        MaterialSymbols.Rounded.MoreHoriz,
                        stringResource(MR.strings.label_more),
                        onClick = { more = true },
                    )
                    continueAction()
                }
                Spacer(Modifier.height(50.dp))
                val tabs = mutableListOf<TvTitleTab>()
                if (movie) {
                    tabs += TvTitleTab(stringResource(MR.strings.media_tab_cast), section == TvTitleSection.Cast) {
                        selectedSection = TvTitleSection.Cast
                    }
                } else {
                    val active = section == TvTitleSection.Episodes
                    if (seasonRow != null) {
                        (seasonRow.list.seasons + seasonRow.list.extras).forEach { season ->
                            tabs += TvTitleTab(season.label, active && season.id == seasonRow.current) {
                                selectedSection = TvTitleSection.Episodes
                                actions.onAnimeSeason(season)
                            }
                        }
                    } else {
                        state.seasons.ifEmpty { listOf(1.0) }.forEach { season ->
                            tabs += TvTitleTab(seasonLabel(season), active && season == (state.shownSeason ?: 1.0)) {
                                selectedSection = TvTitleSection.Episodes
                                actions.onSourceSeason(season)
                            }
                        }
                    }
                }
                val similar = stringResource(MR.strings.tvui_tab_more_like_this)
                tabs += TvTitleTab(similar, section == TvTitleSection.Similar) {
                    selectedSection = TvTitleSection.Similar
                }
                tabs += TvTitleTab(stringResource(MR.strings.tvui_tab_details), section == TvTitleSection.Details) {
                    selectedSection = TvTitleSection.Details
                }
                TvTitleTabs(tabs, listOfNotNull(watching, length).joinToString(" · "))
                when (section) {
                    TvTitleSection.Episodes -> {
                        val resumeIndex = episodes.indexOfFirst { it.url == resume?.url }
                        val startIndex = (resumeIndex - 1).coerceAtLeast(0)
                        val list = rememberLazyListState(initialFirstVisibleItemIndex = startIndex)
                        LaunchedEffect(state.shownSeason, startIndex) {
                            list.scrollToItem(startIndex)
                        }
                        LazyRow(
                            state = list,
                            modifier = Modifier.tvRow().focusRestorer(),
                            contentPadding = TitleRowPadding,
                            horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
                        ) {
                            items(episodes, key = { it.url }) { row ->
                                EpisodeCard(row, backdrop ?: cover, { actions.onPlay(row) }, { options = row })
                            }
                        }
                    }
                    TvTitleSection.Similar -> {
                        val posters = recommendations.map { rec ->
                            TvItem(
                                key = "rec:${rec.imdbId ?: rec.tmdbId ?: rec.title}",
                                title = rec.title,
                                image = rec.poster,
                                onClick = { actions.onOpenRec(rec) },
                            )
                        } + relations.map { relation ->
                            TvItem(
                                key = "rel:${relation.anilistId}",
                                title = relation.title,
                                image = relation.cover,
                                onClick = { actions.onOpenRelation(relation) },
                            )
                        }
                        if (posters.isNotEmpty()) {
                            LazyRow(
                                modifier = Modifier.tvRow().focusRestorer(),
                                contentPadding = TitleRowPadding,
                                horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
                            ) {
                                items(posters.distinctBy { it.key }, key = { it.key }) {
                                    TvCard(it, TvDimens.PosterWidth, wide = false, onFocus = {})
                                }
                            }
                        } else if (suggestions == null) {
                            TvTitleEmpty()
                        }
                        CompositionLocalProvider(LocalTvSectionHeading provides similar) {
                            suggestions?.invoke()
                        }
                    }
                    TvTitleSection.Cast -> if (cast.isEmpty()) TvTitleEmpty() else TvCastRow(cast)
                    TvTitleSection.Details -> {
                        if (details.isNotEmpty()) TvDetailsRow(details)
                        if (!movie && cast.isNotEmpty()) TvCastRow(cast)
                        if (details.isEmpty() && (movie || cast.isEmpty())) TvTitleEmpty()
                    }
                }
            }
        }
    }
}

@Composable
internal fun TvTitleEmpty() {
    Text(
        stringResource(MR.strings.tvui_nothing_yet),
        style = TvType.Body,
        color = TvPalette.TextSecondary,
        modifier = Modifier.padding(horizontal = YorinFocusTokens.SafeHorizontal, vertical = 12.dp),
    )
}

@Composable
internal fun TvDetailsRow(rows: List<Pair<String, String>>) {
    LazyRow(
        modifier = Modifier.tvRow().focusRestorer(),
        contentPadding = TitleRowPadding,
        horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
    ) {
        items(rows) { (label, value) ->
            val interaction = remember { MutableInteractionSource() }
            val focused by interaction.collectIsFocusedAsState()
            val shape = RoundedCornerShape(10.dp)
            Box(
                Modifier
                    .width(DetailWidth)
                    .focusable(interactionSource = interaction)
                    .tvFocusGapRing(focused, 10.dp)
                    .clip(shape)
                    .background(MaterialTheme.colorScheme.surfaceVariant),
            ) {
                Column(Modifier.padding(horizontal = 14.dp, vertical = 12.dp)) {
                    Text(
                        label,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Text(
                        value,
                        style = MaterialTheme.typography.bodyMedium,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }
    }
}

private val DetailWidth = 170.dp

private class TvCastMember(val name: String, val role: String?, val image: String?)

/**
 * The title as its logo (the transparent wordmark Stremio shows), else as large text; the text also stands in
 * while the logo loads and when it fails.
 */
@Composable
private fun TvTitleMark(title: String, logo: String?) {
    val text: @Composable () -> Unit = {
        Text(
            title,
            style = TvType.Display,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
        )
    }
    if (logo == null) return text()
    SubcomposeAsyncImage(
        model = logo,
        contentDescription = title,
        contentScale = ContentScale.Fit,
        alignment = Alignment.CenterStart,
        loading = { text() },
        error = { text() },
        modifier = Modifier.widthIn(max = TvDimens.TitleLogoWidth).heightIn(max = TvDimens.TitleLogoHeight),
    )
}

/**
 * Cast photos with name and role; focusable so the remote can scroll down to them. OK does nothing, so focus only rings
 * the photo: a card's growth and glow would promise an action.
 */
@Composable
private fun TvCastRow(cast: List<TvCastMember>) {
    LazyRow(
        modifier = Modifier.tvRow().focusRestorer(),
        contentPadding = TitleRowPadding,
        horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
    ) {
        // One card per person and role: an actor voicing several main characters is listed once per character.
        items(cast.distinctBy { it.name to it.role }, key = { "${it.name}/${it.role}" }) { member ->
            val interaction = remember { MutableInteractionSource() }
            val focused by interaction.collectIsFocusedAsState()
            val colors = MaterialTheme.colorScheme
            Column(Modifier.width(CastWidth), horizontalAlignment = Alignment.CenterHorizontally) {
                Box(
                    Modifier
                        .size(CastWidth)
                        .focusable(interactionSource = interaction)
                        .tvFocusGapRing(focused, CastWidth / 2)
                        .clip(CircleShape)
                        .background(colors.surfaceVariant),
                    contentAlignment = Alignment.Center,
                ) {
                    if (member.image != null) {
                        AsyncImage(
                            model = member.image,
                            contentDescription = null,
                            contentScale = ContentScale.Crop,
                            modifier = Modifier.fillMaxSize(),
                        )
                    } else {
                        Text(
                            member.name.split(' ').mapNotNull { it.firstOrNull()?.uppercase() }.take(2)
                                .joinToString(""),
                            style = MaterialTheme.typography.titleLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                }
                Text(
                    member.name,
                    style = MaterialTheme.typography.bodyMedium,
                    color = if (focused) colors.onSurface else colors.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.padding(top = 12.dp),
                )
                member.role?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.75f),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
}

private val CastWidth = 110.dp

@Composable
internal fun EpisodeRow.durationLabel(): String? = durationMs.takeIf { it > 0 }?.let {
    stringResource(MR.strings.minute_short, (it / 60_000).toInt().coerceAtLeast(1))
}

@Composable
internal fun EpisodeRow.timeLeft(): String? = if (!seen && positionMs in 1L until durationMs) {
    stringResource(MR.strings.player_minutes_left, ((durationMs - positionMs) / 60_000).toInt().coerceAtLeast(1))
} else {
    null
}

@Composable
private fun EpisodeRow.code() = stringResource(MR.strings.player_episode_short, formatNumber(number))

@Composable
internal fun episodeCaption(row: EpisodeRow): String {
    val generic = stringResource(MR.strings.player_episode_title, formatNumber(row.number))
    val name = row.title?.trim()?.takeUnless { it.isEmpty() || it.equals(generic, ignoreCase = true) }
    return listOfNotNull(row.code(), name).joinToString(" · ")
}

@Composable
private fun EpisodeCard(row: EpisodeRow, fallback: String?, onClick: () -> Unit, onLongClick: () -> Unit) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    Column(Modifier.width(TvDimens.EpisodeWidth)) {
        Box(
            Modifier.fillMaxWidth().aspectRatio(16f / 9f)
                .tvFocusGapRing(focused)
                .clip(RoundedCornerShape(12.dp))
                .background(TvPalette.CardSurface)
                .tvMenuKey(onLongClick)
                .combinedClickable(
                    interactionSource = interaction,
                    indication = null,
                    onClick = onClick,
                    onLongClick = onLongClick,
                ),
        ) {
            AsyncImage(
                model = row.still ?: fallback,
                contentDescription = episodeCaption(row),
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
            row.durationLabel()?.let {
                Text(
                    it,
                    style = TvType.Caption,
                    color = TvPalette.FocusWhite,
                    modifier = Modifier.align(Alignment.TopEnd).padding(10.dp)
                        .background(TvPalette.Ground.copy(alpha = 0.74f), CircleShape)
                        .padding(horizontal = 8.dp, vertical = 3.dp),
                )
            }
            TvProgressBar(if (row.seen) 1f else row.progress)
        }
        Text(
            episodeCaption(row),
            style = TvType.CardTitle,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 10.dp),
        )
        val status = if (row.seen) stringResource(MR.strings.media_watched) else row.timeLeft()
        status?.let { Text(it, style = TvType.Caption, color = TvPalette.TextSecondary) }
    }
}
