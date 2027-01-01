package mihon.feature.tv

import android.content.Context
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.text.HtmlCompat
import androidx.lifecycle.compose.LifecycleResumeEffect
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.util.formattedMessage
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.account.continueon.MissingSource
import mihon.feature.account.continueon.TvMissingSourcePanel
import mihon.feature.account.continueon.rememberTvContinueOnRow
import mihon.feature.account.rememberTvFriendsRow
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.DiscoverRow
import mihon.feature.media.discover.DiscoverViewModel
import mihon.feature.media.discover.Loadable
import mihon.feature.media.discover.seeall.SeeAllScreen
import mihon.feature.media.discover.seeall.SeeAllSource
import mihon.feature.media.discover.ui.CatalogActions
import mihon.feature.media.discover.ui.rememberCatalogActions
import mihon.feature.media.runtime.MediaItem
import mihon.feature.media.stremio.StremioMetaPreview
import mihon.feature.media.stremio.TvDiscoverRows
import mihon.feature.media.stremio.TvRow
import mihon.feature.media.stremio.seeAllSource
import mihon.feature.media.stremio.ui.TvDiscoverViewModel
import mihon.feature.media.stremio.ui.tvRowTitles
import mihon.feature.media.tracking.tv.TvRec
import mihon.feature.media.ui.MediaLibrarySort
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.library.ContinueWatchingHides
import mihon.feature.media.ui.library.MediaLibraryEntry
import mihon.feature.media.ui.library.MediaLibraryGrouping
import mihon.feature.media.ui.library.MediaLibraryViewModel
import mihon.feature.media.ui.library.episodeLabel
import mihon.feature.media.ui.library.remainingText
import mihon.feature.media.ui.library.rememberContinueHidden
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.MoreHoriz
import shiori.domain.media.model.Media
import shiori.domain.media.model.MediaKind
import shiori.domain.media.model.MediaSources
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.domain.manga.model.Manga
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.theme.YorinFocusTokens

/** Turns the app's titles into [TvItem]s whose actions open or play them. */
class TvItems(
    private val context: Context,
    private val navigator: Navigator,
    private val scope: CoroutineScope,
    private val catalog: CatalogActions,
) {
    fun details(media: Media) =
        navigator.push(TvMediaDetailScreen(media.sourceId, media.url, media.title, media.thumbnailUrl))

    /** Plays where the user left off; the page instead when that fails (source gone, nothing stored yet). */
    fun resume(entry: MediaLibraryEntry) {
        scope.launch {
            try {
                context.appGraph.mediaPlaybackLauncher.pressPlay(context, entry.media, entry.resume?.id)
            } catch (e: CancellationException) {
                throw e
            } catch (_: Exception) {
                details(entry.media)
            }
        }
    }

    /** The library card whose menu (Open page, Categories, Remove) is open. */
    var libraryMenuFor by mutableStateOf<MediaLibraryEntry?>(null)

    /** A library title: opens its page, a long press its menu; the hero also offers Play. */
    fun library(entry: MediaLibraryEntry, eyebrow: String? = null) = TvItem(
        key = "media:${entry.media.id}",
        title = entry.media.title,
        image = entry.media.thumbnailUrl,
        backdrop = entry.media.backgroundUrl,
        meta = meta(entry.media.year?.toString(), entry.media.genre.take(3).joinToString(", ")),
        description = entry.media.description?.let(::plainText),
        progress = entry.progress.takeIf { entry.started && it < 1f },
        accent = accent(entry.media.kind),
        eyebrow = eyebrow,
        onPlay = { resume(entry) }.takeIf { entry.total > 0 },
        onLongClick = { if (entry.media.favorite) libraryMenuFor = entry else menuFor = entry },
        onClick = { details(entry.media) },
    )

    /** The Continue watching card whose menu (Open page, Remove) is open. */
    var menuFor by mutableStateOf<MediaLibraryEntry?>(null)

    /** A Continue watching card: plays right away; a long press offers its page and removing it from the row. */
    fun continuing(entry: MediaLibraryEntry): TvItem {
        val episode = entry.resume
        return TvItem(
            key = "continue:${entry.media.id}",
            title = entry.media.title,
            image = episode?.previewUrl ?: entry.media.backgroundUrl ?: entry.media.thumbnailUrl,
            backdrop = entry.media.backgroundUrl,
            meta = episode?.let {
                meta(
                    episodeLabel(it.seasonNumber, it.episodeNumber).takeIf { _ -> entry.total > 1 },
                    remainingText(it.positionMs, it.durationMs),
                )
            },
            progress = episode?.takeIf { it.durationMs > 0 }?.let { it.positionMs.toFloat() / it.durationMs },
            accent = accent(entry.media.kind),
            onLongClick = { menuFor = entry },
            onClick = { resume(entry) },
        )
    }

    fun catalog(media: CatalogMedia, eyebrow: String? = null) = TvItem(
        key = "anilist:${media.id}",
        title = media.title,
        image = media.cover,
        backdrop = media.banner,
        meta = meta(
            media.startYear?.toString(),
            media.format?.replace('_', ' '),
            media.averageScore?.let { context.stringResource(MR.strings.tvui_rating, "%.1f".format(it / 10.0)) },
            media.genres.take(2).joinToString(", "),
        ),
        description = media.description?.let(::plainText),
        accent = TvAccents.Anime,
        eyebrow = eyebrow,
        onClick = { catalog.open(media) },
    )

    fun stremio(item: StremioMetaPreview, eyebrow: String? = null): TvItem {
        val anime = context.appGraph.animeDetector.knownAnime(item.id.substringBefore(':'))
        return stremioItem(item, eyebrow, anime)
    }

    private fun stremioItem(item: StremioMetaPreview, eyebrow: String?, anime: Boolean) = TvItem(
        key = "stremio:${item.type}:${item.id}",
        title = item.name,
        image = item.poster,
        backdrop = item.background,
        meta = meta(
            context.stringResource(MR.strings.media_kind_anime).takeIf { anime },
            item.releaseInfo,
            item.imdbRating?.let { context.stringResource(MR.strings.tvui_rating, it.toString()) },
            item.genres.take(2).joinToString(", "),
        ),
        description = item.description,
        accent = when {
            anime -> TvAccents.Anime
            item.type == "movie" -> TvAccents.Movies
            else -> TvAccents.Shows
        },
        eyebrow = eyebrow,
        onClick = {
            navigator.push(TvMediaDetailScreen(MediaSources.STREMIO_ID, item.ref.url, item.name, item.poster))
        },
    )

    fun recommendation(rec: TvRec) = TvItem(
        key = "rec:${rec.imdbId ?: rec.tmdbId ?: rec.traktId ?: rec.title}",
        title = rec.title,
        image = rec.poster,
        meta = rec.year?.toString(),
        accent = accent(rec.kind),
        onClick = {
            scope.launch {
                val url = context.appGraph.tvRecommendations.withImdb(rec).stremioUrl ?: return@launch
                navigator.push(TvMediaDetailScreen(MediaSources.STREMIO_ID, url, rec.title, rec.poster))
            }
        },
    )

    fun source(sourceId: Long, item: MediaItem) = TvItem(
        key = "source:$sourceId:${item.url}",
        title = item.title,
        image = item.cover,
        meta = meta(item.year?.toString(), item.type),
        accent = TvAccents.Anime,
        onClick = { navigator.push(TvMediaDetailScreen(sourceId, item.url, item.title, item.cover)) },
    )

    fun manga(
        manga: Manga,
        fromSource: Boolean = false,
        onSelect: ((Manga) -> Unit)? = null,
    ): TvItem {
        val open = { navigator.push(TvMangaDetailScreen(manga.id, fromSource = fromSource)) }
        return TvItem(
            key = "manga:${manga.source}:${manga.url}",
            title = manga.title,
            image = manga.asMangaCover(),
            accent = TvAccents.Manga,
            badge = if (fromSource && manga.favorite) context.stringResource(MR.strings.in_library) else null,
            onClick = { if (onSelect == null) open() else onSelect(manga) },
            onLongClick = open.takeIf { onSelect != null },
        )
    }

    private fun accent(kind: MediaKind) = when (kind) {
        MediaKind.ANIME -> TvAccents.Anime
        MediaKind.TV -> TvAccents.Shows
        MediaKind.MOVIE -> TvAccents.Movies
        else -> null
    }

    private fun meta(vararg parts: String?) = parts.filterNot {
        it.isNullOrBlank()
    }.joinToString("  ·  ").ifBlank { null }
}

@Composable
fun rememberTvItems(): TvItems {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val catalog = rememberCatalogActions()
    val items = remember(navigator, catalog) { TvItems(context, navigator, scope, catalog) }
    items.menuFor?.let { entry ->
        TvChoicePanel(
            title = entry.media.title,
            choices = listOf(
                "open" to stringResource(MR.strings.media_continue_open_page),
                "remove" to stringResource(MR.strings.media_continue_remove),
            ),
            current = null,
            onDismissRequest = { items.menuFor = null },
        ) { choice ->
            items.menuFor = null
            if (choice == "open") {
                navigator.push(TvMediaDetailScreen(entry.media.sourceId, entry.media.url, entry.media.title))
            } else {
                val hidden = context.appGraph.mediaPreferences.continueHidden
                hidden.set(ContinueWatchingHides.hide(hidden.get(), entry.media.id, System.currentTimeMillis()))
            }
        }
    }
    items.libraryMenuFor?.let { entry ->
        TvLibraryEntryPanel(entry, onOpen = { items.details(entry.media) }, close = { items.libraryMenuFor = null })
    }
    return items
}

@Composable
private fun TvLibraryEntryPanel(entry: MediaLibraryEntry, onOpen: () -> Unit, close: () -> Unit) {
    val viewModel = metroViewModel<MediaLibraryViewModel>()
    val categories = viewModel.state.collectAsStateWithLifecycle().value.categories
    val ids = listOf(entry.media.id)
    var editing by remember { mutableStateOf(false) }
    if (editing) {
        var checked by remember { mutableStateOf(entry.categoryIds.toSet()) }
        TvTogglePanel(
            title = stringResource(MR.strings.action_move_category),
            toggles = categories.map { category ->
                TvToggle(
                    key = category.id.toString(),
                    label = category.name,
                    state = if (category.id in checked) TvToggleState.On else TvToggleState.Off,
                    onClick = {
                        checked = if (category.id in checked) checked - category.id else checked + category.id
                    },
                )
            },
            onDismissRequest = close,
            actions = listOf(
                stringResource(MR.strings.action_ok) to {
                    close()
                    viewModel.setCategories(ids, checked, categories.map { it.id }.toSet() - checked)
                },
            ),
        )
        return
    }
    TvChoicePanel(
        title = entry.media.title,
        choices = listOfNotNull(
            "open" to stringResource(MR.strings.media_continue_open_page),
            ("categories" to stringResource(MR.strings.action_move_category)).takeIf { categories.isNotEmpty() },
            "remove" to stringResource(MR.strings.media_remove_from_library),
        ),
        current = null,
        onDismissRequest = close,
    ) { choice ->
        when (choice) {
            "open" -> {
                close()
                onOpen()
            }
            "categories" -> editing = true
            "remove" -> {
                close()
                viewModel.removeFromLibrary(ids)
            }
        }
    }
}

/** AniList descriptions come with HTML. */
fun plainText(html: String): String =
    HtmlCompat.fromHtml(html, HtmlCompat.FROM_HTML_MODE_LEGACY).toString().replace(Regex("\\s+"), " ").trim()

@Composable
internal fun <T> Loadable<List<T>>?.row(
    key: String,
    title: String,
    retry: (() -> Unit)?,
    onSeeAll: (() -> Unit)? = null,
    map: (T) -> TvItem,
): TvRowData = when (this) {
    null, Loadable.Loading -> TvRowData(key, title, emptyList(), loading = true)
    is Loadable.Ready -> TvRowData(key, title, value.map(map), onSeeAll = onSeeAll)
    is Loadable.Failed -> {
        val message = with(LocalContext.current) { error.formattedMessage }
        TvRowData(key, title, emptyList(), error = TvRowError(message, retry))
    }
}

private fun <T> interleave(a: List<T>, b: List<T>): List<T> = buildList {
    for (i in 0 until maxOf(a.size, b.size)) {
        a.getOrNull(i)?.let(::add)
        b.getOrNull(i)?.let(::add)
    }
}

private fun <T> Loadable<List<T>>.readyOrEmpty(): List<T> = (this as? Loadable.Ready)?.value.orEmpty()

/** The library, re-read when the page comes back from the player. */
@Composable
internal fun libraryState(): MediaLibraryViewModel.State {
    val library = metroViewModel<MediaLibraryViewModel>()
    LifecycleResumeEffect(library) {
        library.refresh()
        onPauseOrDispose {}
    }
    return library.state.collectAsStateWithLifecycle().value
}

internal fun MediaLibraryViewModel.State.ofMode(mode: MediaMode) =
    entries.filter { MediaLibraryGrouping.matches(it.media, mode) }

internal fun MediaLibraryViewModel.State.continuing(mode: MediaMode?, hidden: Map<Long, Long>) =
    MediaLibraryGrouping.continueWatching(
        ungrouped.filter {
            mode == null ||
                MediaLibraryGrouping.matches(it.media, mode)
        },
        hidden = hidden,
    )

private fun recent(entries: List<MediaLibraryEntry>) =
    entries.sortedByDescending { maxOf(it.lastWatched, it.media.dateAdded) }.take(30)

@Composable
private fun anilistTitles() = mapOf(
    DiscoverRow.TRENDING to stringResource(MR.strings.discover_row_trending),
    DiscoverRow.SEASON to stringResource(MR.strings.discover_row_season),
    DiscoverRow.POPULAR to stringResource(MR.strings.discover_row_popular),
    DiscoverRow.TOP_RATED to stringResource(MR.strings.discover_row_top_rated),
)

@Composable
private fun recommendations(): List<TvRec> {
    val context = LocalContext.current
    return produceState(emptyList<TvRec>()) { value = context.appGraph.tvRecommendations.recommendedForYou() }.value
}

/** The See all tiles of the Discover rows. */
@Composable
private fun rememberTvSeeAll(): TvSeeAllTiles {
    val navigator = LocalNavigator.currentOrThrow
    return remember(navigator) { TvSeeAllTiles(navigator) }
}

private class TvSeeAllTiles(private val navigator: Navigator) {
    fun anime(viewModel: DiscoverViewModel, row: DiscoverRow, title: String): () -> Unit = {
        navigator.push(SeeAllScreen(title, SeeAllSource.AniList(viewModel.queryFor(row))))
    }

    fun catalog(state: TvDiscoverViewModel.State, rowId: String, title: String): (() -> Unit)? =
        state.row(rowId)?.let { row -> { navigator.push(SeeAllScreen(title, row.seeAllSource())) } }

    fun recommended(title: String): () -> Unit = {
        navigator.push(SeeAllScreen(title, SeeAllSource.TraktRecommendations))
    }
}

@Composable
fun TvHomePage() {
    val context = LocalContext.current
    val items = rememberTvItems()
    val library = libraryState()
    val hidden by context.appGraph.mediaPreferences.hiddenModes.collectAsState()
    val animeOn = MediaMode.ANIME.name !in hidden
    val moviesOn = MediaMode.MOVIES_TV.name !in hidden
    val reading = if (MediaMode.MANGA.name !in hidden) rememberTvContinueReading() else emptyList()
    val moviesModel = if (moviesOn) metroViewModel<TvDiscoverViewModel>() else null
    val movies = moviesModel?.state?.collectAsStateWithLifecycle()?.value
    val animeModel = if (animeOn) metroViewModel<DiscoverViewModel>() else null
    val anime = animeModel?.state?.collectAsStateWithLifecycle()?.value
    val seeAll = rememberTvSeeAll()
    val recommendedLabel = stringResource(MR.strings.tv_recommended_for_you)
    val popularMoviesLabel = stringResource(MR.strings.tv_row_popular_movies)
    val popularSeriesLabel = stringResource(MR.strings.tv_row_popular_series)
    val topMoviesLabel = stringResource(MR.strings.tv_row_top_movies)
    val recs = if (moviesOn) recommendations() else emptyList()
    val anilist = anilistTitles()
    val fromFriends = rememberTvFriendsRow()
    var missingSource by remember { mutableStateOf<MissingSource?>(null) }
    val continueOn = rememberTvContinueOnRow { missingSource = it }
    val continueLabel = stringResource(MR.strings.media_continue_watching)
    val featuredLabel = stringResource(MR.strings.discover_row_featured)
    val trendingLabel = stringResource(MR.strings.discover_row_trending)
    val continuing = library.continuing(null, rememberContinueHidden()).filter {
        (animeOn || it.media.kind !in MediaMode.ANIME.kinds) &&
            (moviesOn || it.media.kind !in MediaMode.MOVIES_TV.kinds)
    }

    val hero = continuing.filter { it.media.backgroundUrl != null }.take(2).map { items.library(it, continueLabel) } +
        interleave(
            movies?.featured?.readyOrEmpty().orEmpty().take(3).map { items.stremio(it, featuredLabel) },
            anime?.featured?.readyOrEmpty().orEmpty().take(3).map { items.catalog(it, trendingLabel) },
        )
    val rows = listOfNotNull(
        continueOn,
        TvRowData("continue", continueLabel, continuing.map(items::continuing), wide = true),
        TvRowData("reading", stringResource(MR.strings.library_section_continue), reading),
        fromFriends,
        if (animeOn) {
            TvRowData(
                "anime",
                stringResource(MR.strings.tvui_your_anime),
                recent(library.ofMode(MediaMode.ANIME)).map {
                    items.library(it)
                },
            )
        } else {
            null
        },
        if (moviesOn) {
            TvRowData(
                "shows",
                stringResource(MR.strings.tvui_your_shows),
                recent(library.ofMode(MediaMode.MOVIES_TV)).map {
                    items.library(it)
                },
            )
        } else {
            null
        },
        animeModel?.let { model ->
            val title = anilist.getValue(DiscoverRow.TRENDING)
            anime?.rows?.get(DiscoverRow.TRENDING)?.row(
                "trending",
                title,
                retry = { model.loadRow(DiscoverRow.TRENDING) },
                onSeeAll = seeAll.anime(model, DiscoverRow.TRENDING, title),
            ) { items.catalog(it) }
        },
        movies?.let { state ->
            val id = TvRow.POPULAR_MOVIES.id
            state.items[id]?.row(
                id,
                popularMoviesLabel,
                retry = { moviesModel.retry(id) },
                onSeeAll = seeAll.catalog(state, id, popularMoviesLabel),
            ) { items.stremio(it) }
        },
        movies?.let { state ->
            val id = TvRow.POPULAR_SERIES.id
            state.items[id]?.row(
                id,
                popularSeriesLabel,
                retry = { moviesModel.retry(id) },
                onSeeAll = seeAll.catalog(state, id, popularSeriesLabel),
            ) { items.stremio(it) }
        },
        TvRowData(
            "recommended",
            recommendedLabel,
            recs.map(items::recommendation),
            onSeeAll = seeAll.recommended(recommendedLabel),
        ),
        animeModel?.let { model ->
            val title = anilist.getValue(DiscoverRow.SEASON)
            anime?.rows?.get(DiscoverRow.SEASON)?.row(
                "season",
                title,
                retry = { model.loadRow(DiscoverRow.SEASON) },
                onSeeAll = seeAll.anime(model, DiscoverRow.SEASON, title),
            ) { items.catalog(it) }
        },
        movies?.let { state ->
            val id = TvRow.TOP_MOVIES.id
            state.items[id]?.row(
                id,
                topMoviesLabel,
                retry = { moviesModel.retry(id) },
                onSeeAll = seeAll.catalog(state, id, topMoviesLabel),
            ) { items.stremio(it) }
        },
    )
    TvBrowse(
        hero = hero,
        rows = rows,
        // The add-ons' rows are listed once the add-ons are read: until then, an empty page is still loading.
        empty = if (movies?.loaded == false) {
            null
        } else {
            { TvEmpty(stringResource(MR.strings.tvui_nothing_yet)) }
        },
    )
    missingSource?.let { TvMissingSourcePanel(it) { missingSource = null } }
}

/** One row per library category (Watching, Plan to watch, …), most recently watched first. */
@Composable
private fun libraryRows(library: MediaLibraryViewModel.State, mode: MediaMode, items: TvItems): List<TvRowData> {
    val allLabel = stringResource(MR.strings.label_library)
    return MediaLibraryGrouping.tabs(
        entries = library.ofMode(mode),
        categories = library.categories,
        statusCategories = library.statusCategories,
        allLabel = allLabel,
        sort = MediaLibrarySort.LAST_WATCHED,
    ).map { tab -> TvRowData("category:${tab.category.id}", tab.category.name, tab.entries.map { items.library(it) }) }
}

@Composable
fun TvModeHomePage(mode: MediaMode) {
    when (mode) {
        MediaMode.ANIME -> TvAnimePage()
        MediaMode.MOVIES_TV -> TvMoviesPage()
        MediaMode.MANGA -> TvMangaPage()
        MediaMode.NOVELS -> TvBooksPage()
    }
}

@Composable
fun TvAnimePage() {
    val items = rememberTvItems()
    val library = libraryState()
    val viewModel = metroViewModel<DiscoverViewModel>()
    val anime by viewModel.state.collectAsStateWithLifecycle()
    val seeAll = rememberTvSeeAll()
    val titles = anilistTitles()
    val continueMode = stringResource(MR.strings.tvui_home_continue_mode, stringResource(MR.strings.media_mode_anime))
    val trending = stringResource(MR.strings.discover_row_trending)
    val continuing = library.continuing(MediaMode.ANIME, rememberContinueHidden())
    val hero = continuing.filter { it.media.backgroundUrl != null || it.media.thumbnailUrl != null }
        .take(2)
        .map { items.library(it, continueMode) } +
        anime.featured.readyOrEmpty().take(5).map { items.catalog(it, trending) }
    val rows = listOf(
        TvRowData(
            "continue",
            stringResource(MR.strings.media_continue_watching),
            continuing.map(items::continuing),
            wide = true,
        ),
    ) + libraryRows(library, MediaMode.ANIME, items) +
        listOf(DiscoverRow.TRENDING, DiscoverRow.SEASON, DiscoverRow.POPULAR, DiscoverRow.TOP_RATED).map { row ->
            val title = titles.getValue(row)
            anime.rows[row].row(row.id, title, { viewModel.loadRow(row) }, seeAll.anime(viewModel, row, title)) {
                items.catalog(it)
            }
        }
    TvBrowse(
        hero = hero,
        rows = rows,
        empty = {
            TvEmptyState(
                title = stringResource(MR.strings.tvui_nothing_yet),
                accent = TvModeAccents.Anime,
            )
        },
    )
}

@Composable
fun TvMoviesPage() {
    val items = rememberTvItems()
    val library = libraryState()
    val viewModel = metroViewModel<TvDiscoverViewModel>()
    val movies by viewModel.state.collectAsStateWithLifecycle()
    LifecycleResumeEffect(viewModel) {
        viewModel.loadContinueWatching()
        onPauseOrDispose {}
    }
    val titles = tvRowTitles(movies)
    val continueMode = stringResource(
        MR.strings.tvui_home_continue_mode,
        stringResource(MR.strings.media_mode_movies_tv),
    )
    val featured = stringResource(MR.strings.discover_row_featured)
    val seeAll = rememberTvSeeAll()
    val recommendedLabel = stringResource(MR.strings.tv_recommended_for_you)
    val fixed =
        setOf(TvDiscoverRows.FEATURED, TvDiscoverRows.CONTINUE, TvDiscoverRows.GENRES, TvDiscoverRows.RECOMMENDED)
    val continuing = library.continuing(MediaMode.MOVIES_TV, rememberContinueHidden())
    val hero = continuing.filter { it.media.backgroundUrl != null || it.media.thumbnailUrl != null }
        .take(2)
        .map { items.library(it, continueMode) } +
        movies.featured.readyOrEmpty().take(5).map { items.stremio(it, featured) }
    val rows = listOf(
        TvRowData(
            "continue",
            stringResource(MR.strings.media_continue_watching),
            continuing.map(items::continuing),
            wide = true,
        ),
    ) + libraryRows(library, MediaMode.MOVIES_TV, items) +
        TvRowData(
            "recommended",
            recommendedLabel,
            recommendations().map(items::recommendation),
            onSeeAll = seeAll.recommended(recommendedLabel),
        ) +
        movies.order.filter { it !in fixed }.mapNotNull { id ->
            val title = titles[id].orEmpty()
            movies.items[id]?.row(id, title, { viewModel.retry(id) }, seeAll.catalog(movies, id, title)) {
                items.stremio(it)
            }
        }
    TvBrowse(
        hero = hero,
        rows = rows,
        empty = if (movies.loaded) {
            {
                TvEmptyState(
                    title = stringResource(MR.strings.tvui_nothing_yet),
                    accent = TvModeAccents.Movies,
                )
            }
        } else {
            null
        },
    )
}

@Composable
fun TvBooksPage() {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val novels by produceState(emptyList<shiori.domain.novel.model.LibraryNovel>()) {
        value = runCatching { context.appGraph.novelRepository.getLibrary() }.getOrDefault(emptyList())
    }
    val files = remember(context) { context.appGraph.novelFiles }
    val bookItems = remember(novels) {
        novels.map { entry ->
            val novel = entry.novel
            TvItem(
                key = "novel:${novel.id}",
                title = novel.title,
                image = files.cover(novel),
                meta = novel.author,
                accent = TvModeAccents.Books,
                progress = entry.progress.toFloat().takeIf { it > 0f && it < 1f },
                unreadCount = entry.unread.toInt().takeIf { it > 0 },
                onClick = {
                    navigator.push(
                        yorin.shell.tv.TvUtilityHostScreen(
                            mihon.feature.novels.ui.NovelDetailScreen(novel.id),
                        ),
                    )
                },
            )
        }
    }
    val booksEyebrow = stringResource(MR.strings.media_mode_novels)
    val hero = bookItems.take(3).map { item ->
        TvItem(
            key = "hero:${item.key}",
            title = item.title,
            image = item.image,
            meta = item.meta,
            eyebrow = booksEyebrow,
            accent = TvModeAccents.Books,
            onClick = item.onClick,
        )
    }
    val rows = if (bookItems.isNotEmpty()) {
        listOf(TvRowData("books-library", stringResource(MR.strings.label_library), bookItems))
    } else {
        emptyList()
    }
    TvBrowse(
        hero = hero,
        rows = rows,
        empty = {
            TvEmptyState(
                title = stringResource(MR.strings.tvui_library_empty),
                accent = TvModeAccents.Books,
            )
        },
    )
}

@Composable
fun TvMangaPage() {
    val navigator = LocalNavigator.currentOrThrow
    val library = rememberTvMangaLibrary()
    val reading = rememberTvContinueReading()
    val updates = rememberTvMangaUpdates()
    val hero = rememberTvMangaHero(library, reading, updates)
    val filtered = library.state.hasActiveFilters
    val rows = buildList {
        // History and updates ignore library filters; they must not hide the empty state's filter controls.
        if (hero.isEmpty() && filtered) return@buildList
        if (reading.isNotEmpty()) {
            add(TvRowData("reading", stringResource(MR.strings.library_section_continue), reading))
        }
        if (updates.isNotEmpty()) {
            add(TvRowData("updates", stringResource(MR.strings.label_recent_updates), updates))
        }
        addAll(library.categoryRows())
    }
    val browse = { navigator.push(TvMangaBrowseScreen()) }
    val more = @Composable {
        TvButton(
            stringResource(MR.strings.label_more),
            MaterialSymbols.Rounded.MoreHoriz,
            onClick = library::openOptions,
            accent = TvAccents.Manga.takeIf { filtered },
        )
    }
    val actions: @Composable RowScope.() -> Unit = {
        TvButton(
            stringResource(MR.strings.tvui_browse_sources),
            MaterialSymbols.Rounded.Explore,
            onClick = browse,
        )
        more()
    }
    val showActions = hero.isEmpty() && rows.isNotEmpty()
    val status = library.updateStatus
    TvBrowse(
        hero = hero,
        rows = rows,
        header = if (showActions || status != null) {
            @Composable {
                Column(
                    Modifier.padding(
                        start = LocalTvContentStart.current,
                        top = if (hero.isEmpty()) 0.dp else YorinFocusTokens.SafeVertical,
                    ),
                    verticalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    if (status != null) {
                        Text(
                            status,
                            style = MaterialTheme.typography.titleMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    if (showActions) {
                        Row(horizontalArrangement = Arrangement.spacedBy(16.dp), content = actions)
                    }
                }
            }
        } else {
            null
        },
        heroExtraActions = actions,
        empty = {
            if (!library.loading) {
                val focus = remember { FocusRequester() }
                LaunchedEffect(Unit) { focus.requestFocus() }
                Column(
                    Modifier.fillMaxWidth().padding(
                        start = LocalTvContentStart.current,
                        end = YorinFocusTokens.SafeHorizontal,
                    ),
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(24.dp),
                ) {
                    TvEmpty(
                        stringResource(
                            if (filtered) MR.strings.information_no_entries_found else MR.strings.tvui_nothing_yet,
                        ),
                    )
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        TvButton(
                            stringResource(MR.strings.tvui_browse_sources),
                            MaterialSymbols.Rounded.Explore,
                            onClick = browse,
                            modifier = Modifier.focusRequester(focus),
                            accent = TvAccents.Manga,
                        )
                        if (filtered) more()
                    }
                }
            }
        },
    )
}
