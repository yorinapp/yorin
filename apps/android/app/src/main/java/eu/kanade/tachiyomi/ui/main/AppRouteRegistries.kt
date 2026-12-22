package eu.kanade.tachiyomi.ui.main

import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.core.screen.Screen
import eu.kanade.presentation.more.settings.screen.SettingsTorBoxScreen
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen
import eu.kanade.tachiyomi.ui.category.CategoryScreen
import eu.kanade.tachiyomi.ui.download.DownloadQueueScreen
import eu.kanade.tachiyomi.ui.history.HistoryTab
import eu.kanade.tachiyomi.ui.home.HomeScreen
import eu.kanade.tachiyomi.ui.manga.MangaScreen
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import eu.kanade.tachiyomi.ui.setting.SettingsScreen
import eu.kanade.tachiyomi.ui.setting.SettingsScreen.Destination
import eu.kanade.tachiyomi.ui.updates.UpdatesTab
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import mihon.app.di.appGraph
import mihon.feature.account.AccountSettingsScreen
import mihon.feature.contributors.ContributorsScreen
import mihon.feature.library.LibrarySectionsScreen
import mihon.feature.managesources.ManageSourcesScreen
import mihon.feature.media.discover.CatalogMedia
import mihon.feature.media.discover.ui.CatalogInfoScreen
import mihon.feature.media.ui.detail.MediaDetailScreen
import mihon.feature.media.ui.detail.MediaSourceMissingException
import mihon.feature.media.ui.search.LocalSearchScope
import mihon.feature.media.ui.search.MediaSearchScreen
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopeState
import mihon.feature.migration.config.MigrationConfigScreen
import mihon.feature.novels.ui.NovelDetailScreen
import mihon.feature.novels.ui.NovelSearchScreen
import mihon.feature.queue.BingeQueueScreen
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import mihon.feature.tv.TvDownloadQueueScreen
import mihon.feature.tv.TvMangaDetailScreen
import mihon.feature.tv.TvMangaHistoryScreen
import mihon.feature.tv.TvMangaPage
import mihon.feature.tv.TvMediaDetailScreen
import mihon.feature.tv.TvRootScreen
import mihon.feature.tv.TvSearchPage
import mihon.feature.tv.TvTheme
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route
import yorin.navigation.SettingsSection
import yorin.shell.mobile.MobileRouteRegistry
import yorin.shell.tv.TvRouteRegistry
import eu.kanade.presentation.util.Screen as AppScreen

internal val mobileRouteRegistry = MobileRouteRegistry { route ->
    when (route) {
        is Route.Home -> HomeScreen
        is Route.MangaDetail -> MangaScreen(route.mangaId, route.fromSource)
        is Route.MediaDetail -> MediaDetailScreen(route.sourceId, route.url, route.title, route.posterUrl)
        is Route.Search -> MobileSearchScreen(route.query, route.searchScope())
        is Route.GlobalSearch -> GlobalSearchScreen(route.query, route.extensionFilter)
        Route.DownloadQueue -> DownloadQueueScreen
        Route.History -> HistoryTab
        Route.Updates -> UpdatesTab
        else -> sharedScreen(route)
    }
}

internal val tvRouteRegistry = TvRouteRegistry { route ->
    when (route) {
        is Route.Home -> TvRootScreen
        is Route.MangaDetail -> TvMangaDetailScreen(route.mangaId, route.fromSource)
        is Route.MediaDetail -> TvMediaDetailScreen(route.sourceId, route.url, route.title, route.posterUrl)
        is Route.Search -> TvSearchScreen(route.query, route.searchScope())
        is Route.GlobalSearch -> TvSearchScreen(route.query, SearchScope.MANGA)
        Route.DownloadQueue -> TvDownloadQueueScreen()
        Route.History -> TvMangaHistoryScreen()
        Route.Updates -> TvUpdatesScreen
        else -> sharedScreen(route)
    }
}

private fun sharedScreen(route: Route): Screen = when (route) {
    is Route.Sources -> SourcesScreen(
        initialKind = route.kind?.let { kind ->
            SourceKind.entries.firstOrNull { it.name.equals(kind, ignoreCase = true) }
        } ?: SourceKind.ALL,
        link = route.link,
        query = route.query.orEmpty(),
    )
    is Route.Settings -> settingsScreen(route.section)
    is Route.CatalogInfo -> CatalogInfoScreen(
        CatalogMedia(id = route.catalogId.toIntOrNull() ?: 0, userPreferred = route.title),
    )
    Route.Categories -> CategoryScreen()
    Route.BingeQueue -> BingeQueueScreen()
    Route.LibrarySections -> LibrarySectionsScreen()
    Route.Account -> AccountSettingsScreen
    Route.MigrationConfig -> MigrationConfigScreen(emptyList())
    Route.ManageSources -> ManageSourcesScreen()
    Route.Contributors -> ContributorsScreen
    is Route.NovelDetail -> NovelDetailScreen(route.novelId)
    is Route.WebView -> WebViewScreen(route.url, route.initialTitle, route.sourceId)
    is Route.Reader, is Route.Player -> ActivityRouteScreen(route)
    else -> error("Expected a shared route, got $route")
}

private fun settingsScreen(section: SettingsSection): Screen = when (section) {
    SettingsSection.MAIN -> SettingsScreen()
    SettingsSection.APPEARANCE -> SettingsScreen(Destination.Appearance)
    SettingsSection.LIBRARY -> SettingsScreen(Destination.Library)
    SettingsSection.READER -> SettingsScreen(Destination.Reader)
    SettingsSection.WATCHING -> SettingsScreen(Destination.Watching)
    SettingsSection.MEDIA -> SettingsScreen(Destination.Media)
    SettingsSection.DOWNLOADS -> SettingsScreen(Destination.Downloads)
    SettingsSection.TRACKING -> SettingsScreen(Destination.Tracking)
    SettingsSection.BROWSE -> SettingsScreen(Destination.Browse)
    SettingsSection.BACKUP, SettingsSection.DATA -> SettingsScreen(Destination.DataAndStorage)
    SettingsSection.SECURITY -> SettingsScreen(Destination.Security)
    SettingsSection.ADVANCED -> SettingsScreen(Destination.Advanced)
    SettingsSection.ABOUT -> SettingsScreen(Destination.About)
    SettingsSection.SEARCH -> SettingsScreen(Destination.Search)
    SettingsSection.TORBOX -> SettingsTorBoxScreen
    SettingsSection.ACCOUNT -> AccountSettingsScreen
}

private fun Route.Search.searchScope(): SearchScope =
    SearchScope.entries.firstOrNull { it.name.equals(scope, ignoreCase = true) } ?: SearchScope.ALL

private class MobileSearchScreen(private val query: String, private val scope: SearchScope) : AppScreen() {
    @Composable
    override fun Content() {
        val state = remember { SearchScopeState(mutableStateOf(scope), mutableStateOf(query)) }
        CompositionLocalProvider(LocalSearchScope provides state) {
            when (state.scope) {
                SearchScope.MANGA -> remember { GlobalSearchScreen(state.query) }.Content()
                SearchScope.NOVELS -> NovelSearchScreen(state)
                else -> MediaSearchScreen(state)
            }
        }
    }
}

private class TvSearchScreen(private val query: String, private val scope: SearchScope) : AppScreen() {
    @Composable
    override fun Content() {
        TvTheme { TvSearchPage(scope, query) }
    }
}

private object TvUpdatesScreen : AppScreen() {
    @Composable
    override fun Content() {
        TvTheme { TvMangaPage() }
    }
}

private class ActivityRouteScreen(private val route: Route) : AppScreen() {
    @Composable
    override fun Content() {
        val context = LocalContext.current
        val navigator = requireNotNull(LocalAppNavigator.current)
        LaunchedEffect(route) {
            when (route) {
                is Route.Reader -> context.startActivity(
                    ReaderActivity.newIntent(context, route.mangaId, route.chapterId, route.initialPage),
                )
                is Route.Player -> {
                    val graph = context.appGraph
                    val media = graph.mediaRepository.getByUrlAndSourceId(route.mediaUrl, route.sourceId)
                    val episode = if (media != null && route.episodeUrl != null) {
                        graph.mediaEpisodeRepository.getByMediaId(media.id).firstOrNull { it.url == route.episodeUrl }
                    } else {
                        null
                    }
                    val detail = Route.MediaDetail(route.sourceId, route.mediaUrl)
                    if (media == null || (route.episodeUrl != null && episode == null)) {
                        return@LaunchedEffect navigator.replace(detail)
                    }
                    try {
                        graph.mediaPlaybackLauncher.pressPlay(context, media, episode?.id)
                    } catch (_: MediaSourceMissingException) {
                        return@LaunchedEffect navigator.replace(detail)
                    }
                }
                else -> error("Expected an activity route, got $route")
            }
            if (!navigator.pop()) navigator.replace(Route.Home())
        }
    }
}
