package eu.kanade.tachiyomi.ui.main

import android.app.SearchManager
import android.app.assist.AssistContent
import android.content.Intent
import android.graphics.Color
import android.os.Bundle
import androidx.activity.SystemBarStyle
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.WindowInsets
import androidx.compose.foundation.layout.WindowInsetsSides
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.navigationBars
import androidx.compose.foundation.layout.only
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.windowInsetsBottomHeight
import androidx.compose.foundation.layout.windowInsetsPadding
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.graphics.luminance
import androidx.core.net.toUri
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.lifecycleScope
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metro.Inject
import eu.kanade.domain.base.BasePreferences
import eu.kanade.domain.source.interactor.GetIncognitoState
import eu.kanade.presentation.components.AppStateBanners
import eu.kanade.presentation.components.DownloadedOnlyBannerBackgroundColor
import eu.kanade.presentation.components.IncognitoModeBannerBackgroundColor
import eu.kanade.presentation.components.IndexingBannerBackgroundColor
import eu.kanade.presentation.util.AssistContentScreen
import eu.kanade.presentation.util.DefaultNavigatorScreenTransition
import eu.kanade.tachiyomi.BuildConfig
import eu.kanade.tachiyomi.data.download.DownloadCache
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceScreen
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.GlobalSearchScreen
import eu.kanade.tachiyomi.ui.deeplink.DeepLinkScreen
import eu.kanade.tachiyomi.ui.home.HomeScreen
import eu.kanade.tachiyomi.ui.home.HomeTabBus
import eu.kanade.tachiyomi.ui.home.HomeTabRequest
import eu.kanade.tachiyomi.ui.manga.MangaScreen
import eu.kanade.tachiyomi.ui.more.OnboardingScreen
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import eu.kanade.tachiyomi.ui.setting.SettingsScreen
import eu.kanade.tachiyomi.util.system.isBenchmarkBuildType
import eu.kanade.tachiyomi.util.system.isNavigationBarNeedsScrim
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.flow.collectLatest
import kotlinx.coroutines.flow.drop
import kotlinx.coroutines.flow.filter
import kotlinx.coroutines.flow.launchIn
import kotlinx.coroutines.flow.onEach
import kotlinx.coroutines.launch
import logcat.LogPriority
import mihon.app.di.AppGraph
import mihon.app.di.appGraph
import mihon.core.metro.metroGraph
import mihon.domain.database.repository.DatabaseRepository
import mihon.feature.account.setup.SetupSheetHost
import mihon.feature.account.setup.SetupSnackbarHost
import mihon.feature.friends.cards.CardsHubScreen
import mihon.feature.friends.ui.ArenaAlerts
import mihon.feature.friends.ui.ArenaScreen
import mihon.feature.habits.HabitsShortcuts
import mihon.feature.habits.TodayScreen
import mihon.feature.media.ui.detail.MediaDetailScreen
import mihon.feature.sourcehealth.SourceHealthMonitor
import mihon.feature.sourcehealth.SourceHealthScreen
import mihon.feature.sources.BigRepoScreen
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import mihon.feature.updateerrors.UpdateErrorsScreen
import mihon.feature.whatsnew.WhatsNewSheet
import mihon.feature.whatsnew.shouldShowWhatsNew
import tachiyomi.core.common.Constants
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.history.interactor.GetNextChapters
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.util.collectAsState
import yorin.shell.mobile.MobileNavigationRoot

class MainActivity : BaseActivity(), LaunchReadyHost {

    @Inject private lateinit var preferences: BasePreferences

    @Inject private lateinit var downloadCache: DownloadCache

    @Inject private lateinit var databaseRepository: DatabaseRepository

    @Inject private lateinit var getIncognitoState: GetIncognitoState

    @Inject private lateinit var getNextChapters: GetNextChapters

    private val launchState = LaunchState()
    override var ready by launchState::ready

    private var navigator: Navigator? = null

    init {
        registerSecureActivity(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        metroGraph<AppGraph>().inject(this)
        val isLaunch = savedInstanceState == null

        // Prevent splash screen showing up on configuration changes
        val splashScreen = if (isLaunch) installSplashScreen() else null

        super.onCreate(savedInstanceState)

        setLaunchContent(launchState, splashScreen, databaseRepository) {
            var incognito by remember { mutableStateOf(false) }
            val downloadOnly by preferences.downloadedOnly.collectAsState()
            val indexing by downloadCache.isInitializing.collectAsState()

            val isSystemInDarkTheme = isSystemInDarkTheme()
            val statusBarBackgroundColor = when {
                indexing -> IndexingBannerBackgroundColor
                downloadOnly -> DownloadedOnlyBannerBackgroundColor
                incognito -> IncognitoModeBannerBackgroundColor
                else -> MaterialTheme.colorScheme.surface
            }
            LaunchedEffect(isSystemInDarkTheme, statusBarBackgroundColor) {
                val lightStyle = SystemBarStyle.light(Color.TRANSPARENT, Color.BLACK)
                val darkStyle = SystemBarStyle.dark(Color.TRANSPARENT)
                enableEdgeToEdge(
                    statusBarStyle = if (statusBarBackgroundColor.luminance() > 0.5) lightStyle else darkStyle,
                    navigationBarStyle = if (isSystemInDarkTheme) darkStyle else lightStyle,
                )
            }

            MobileNavigationRoot(
                rootScreen = HomeScreen,
                registry = mobileRouteRegistry,
                onNavigatorReady = { navigator, _ ->
                    LaunchedEffect(navigator) {
                        this@MainActivity.navigator = navigator
                        launchState.collectIntents(navigator, ::handleIntentAction)
                    }
                },
            ) { navigator ->
                LaunchedEffect(navigator.lastItem) {
                    (navigator.lastItem as? BrowseSourceScreen)?.sourceId
                        .let(getIncognitoState::subscribe)
                        .collectLatest { incognito = it }
                }

                val scaffoldInsets = WindowInsets.navigationBars.only(WindowInsetsSides.Horizontal)
                Scaffold(
                    topBar = {
                        AppStateBanners(
                            downloadedOnlyMode = downloadOnly,
                            incognitoMode = incognito,
                            indexing = indexing,
                            modifier = Modifier.windowInsetsPadding(scaffoldInsets),
                        )
                    },
                    snackbarHost = {
                        if (remember { appGraph.yorinAccount.available }) SetupSnackbarHost(appGraph.yorinAccount)
                    },
                    contentWindowInsets = scaffoldInsets,
                ) { contentPadding ->
                    // Consume insets already used by app state banners
                    Box {
                        DefaultNavigatorScreenTransition(
                            navigator = navigator,
                            modifier = Modifier
                                .padding(contentPadding)
                                .consumeWindowInsets(contentPadding),
                        )

                        if (remember { isNavigationBarNeedsScrim() }) {
                            Spacer(
                                modifier = Modifier
                                    .align(Alignment.BottomCenter)
                                    .fillMaxWidth()
                                    .windowInsetsBottomHeight(WindowInsets.navigationBars)
                                    .alpha(0.8f)
                                    .background(MaterialTheme.colorScheme.surfaceContainer),
                            )
                        }
                    }
                }

                if (remember { appGraph.yorinAccount.available }) {
                    SetupSheetHost(
                        onOpen = {
                            appGraph.yorinAccount.closeSetupSheet()
                            lifecycleScope.launch { HomeTabBus.openTab(HomeTabRequest.Browse(true)) }
                        },
                    )
                }

                LaunchedEffect(Unit) {
                    preferences.incognitoMode.changes()
                        .drop(1)
                        .filter { !it }
                        .onEach {
                            val currentScreen = navigator.lastItem
                            if (currentScreen is BrowseSourceScreen ||
                                (currentScreen is MangaScreen && currentScreen.fromSource)
                            ) {
                                navigator.popUntilRoot()
                            }
                        }
                        .launchIn(this)
                }

                if (!isBenchmarkBuildType) {
                    if (isLaunch) CheckForUpdates()
                    ShowOnboarding()
                    ShowWhatsNew()
                }
            }
        }
    }

    override fun onProvideAssistContent(outContent: AssistContent) {
        super.onProvideAssistContent(outContent)
        when (val screen = navigator?.lastItem) {
            is AssistContentScreen -> {
                screen.onProvideAssistUrl()?.let { outContent.webUri = it.toUri() }
            }
        }
    }

    override fun reportFullyDrawn() {
        try {
            super.reportFullyDrawn()
        } catch (e: SecurityException) {
            // Some Samsung Android 9 to 11 builds deny the platform's fully drawn broadcast
            // and the report only feeds startup metrics, so it shouldn't crash the app
            logcat(LogPriority.WARN, e)
        }
    }

    @Composable
    private fun ShowOnboarding() {
        val navigator = LocalNavigator.currentOrThrow

        LaunchedEffect(Unit) {
            if (!preferences.shownOnboardingFlow.get() && navigator.lastItem !is OnboardingScreen) {
                navigator.push(OnboardingScreen())
            }
        }
    }

    @Composable
    private fun ShowWhatsNew() {
        val seen = preferences.whatsNewSeenVersion
        val since = remember { seen.get() }
        var show by remember {
            mutableStateOf(
                shouldShowWhatsNew(seen.get(), BuildConfig.VERSION_CODE, preferences.shownOnboardingFlow.get()),
            )
        }
        LaunchedEffect(Unit) { if (!show) seen.set(BuildConfig.VERSION_CODE) }
        val navigator = LocalNavigator.current
        if (show) {
            WhatsNewSheet(
                sinceVersion = since,
                onSetUpAccount = { navigator?.push(mihon.feature.account.AccountSettingsScreen) },
                onDismissRequest = {
                    seen.set(BuildConfig.VERSION_CODE)
                    show = false
                },
            )
        }
    }

    private fun handleIntentAction(intent: Intent, navigator: Navigator) {
        dismissNotification(intent)

        // Debug builds only: opens the Sources page for screenshots and tests (`--es kind MOVIES_TV --es link <url>`)
        if (BuildConfig.DEBUG && intent.action == "app.yorin.debug.SOURCES") {
            val kind = intent.getStringExtra("kind")?.let { runCatching { SourceKind.valueOf(it) }.getOrNull() }
            val big = intent.getStringExtra("big")
            navigator.push(
                if (big != null) {
                    BigRepoScreen(big, kind ?: SourceKind.ALL)
                } else {
                    SourcesScreen(
                        kind ?: SourceKind.ALL,
                        intent.getStringExtra("link"),
                        debugAddOnly = intent.getBooleanExtra("addOnly", false),
                    )
                },
            )
            return
        }

        val tabToOpen = when (intent.action) {
            Constants.SHORTCUT_LIBRARY -> HomeTabRequest.Library()
            Constants.SHORTCUT_MANGA -> {
                val idToOpen = intent.extras?.getLong(Constants.MANGA_EXTRA) ?: return
                navigator.popUntilRoot()
                HomeTabRequest.Library(idToOpen)
            }
            Constants.SHORTCUT_UPDATES -> HomeTabRequest.Updates
            Constants.SHORTCUT_HISTORY -> HomeTabRequest.History
            Constants.SHORTCUT_UPDATE_ERRORS -> {
                navigator.popUntilRoot()
                navigator.push(UpdateErrorsScreen())
                null
            }
            Constants.SHORTCUT_SOURCES -> HomeTabRequest.Browse(false)
            Constants.SHORTCUT_EXTENSIONS -> HomeTabRequest.Browse(true)
            Constants.SHORTCUT_DOWNLOADS -> {
                navigator.popUntilRoot()
                HomeTabRequest.More(toDownloads = true)
            }
            Intent.ACTION_APPLICATION_PREFERENCES -> {
                navigator.popUntilRoot()
                navigator.push(SettingsScreen())
                null
            }
            HabitsShortcuts.ACTION_CONTINUE_READING -> {
                lifecycleScope.launch {
                    val chapter = getNextChapters.await(onlyUnread = false).firstOrNull()
                    if (chapter != null) {
                        startActivity(ReaderActivity.newIntent(this@MainActivity, chapter.mangaId, chapter.id))
                    } else {
                        toast(MR.strings.no_next_chapter)
                    }
                }
                HomeTabRequest.History
            }
            HabitsShortcuts.ACTION_TODAY -> {
                navigator.popUntilRoot()
                navigator.push(TodayScreen())
                null
            }
            HabitsShortcuts.ACTION_CARDS -> {
                navigator.popUntilRoot()
                navigator.push(CardsHubScreen())
                null
            }
            ArenaAlerts.ACTION_OPEN_ARENA -> {
                navigator.popUntilRoot()
                navigator.push(ArenaScreen())
                null
            }
            SourceHealthMonitor.ACTION_OPEN_SOURCE_HEALTH -> {
                navigator.popUntilRoot()
                navigator.push(SourceHealthScreen())
                null
            }
            Intent.ACTION_SEARCH, Intent.ACTION_SEND, "com.google.android.gms.actions.SEARCH_ACTION" -> {
                val query = intent.getStringExtra(SearchManager.QUERY) ?: intent.getStringExtra(Intent.EXTRA_TEXT)
                if (!query.isNullOrEmpty()) {
                    navigator.popUntilRoot()
                    navigator.push(DeepLinkScreen(query))
                }
                null
            }
            INTENT_OPEN_MEDIA -> {
                val url = intent.getStringExtra(INTENT_MEDIA_URL)
                val sourceId = intent.getLongExtra(INTENT_MEDIA_SOURCE, -1)
                // Already on that page (the player left for its Where to watch): it stays, no second copy.
                val onPage = url != null && (navigator.lastItem as? MediaDetailScreen)?.shows(sourceId, url) == true
                if (url != null && sourceId != -1L && !onPage) {
                    navigator.push(
                        MediaDetailScreen(
                            sourceId,
                            url,
                            intent.getStringExtra(INTENT_MEDIA_TITLE),
                            intent.getStringExtra(INTENT_MEDIA_COVER),
                        ),
                    )
                }
                null
            }
            INTENT_SEARCH -> {
                val query = intent.getStringExtra(INTENT_SEARCH_QUERY)
                if (!query.isNullOrEmpty()) {
                    val filter = intent.getStringExtra(INTENT_SEARCH_FILTER)
                    navigator.popUntilRoot()
                    navigator.push(GlobalSearchScreen(query, filter))
                }
                null
            }
            Intent.ACTION_VIEW -> {
                handleViewIntent(intent, navigator) { navigator.push(it) }
                null
            }
            else -> return
        }

        if (tabToOpen != null) {
            lifecycleScope.launch { HomeTabBus.openTab(tabToOpen) }
        }

        ready = true
    }

    companion object {
        const val INTENT_SEARCH = AppIntents.INTENT_SEARCH
        const val INTENT_SEARCH_QUERY = AppIntents.INTENT_SEARCH_QUERY
        const val INTENT_SEARCH_FILTER = AppIntents.INTENT_SEARCH_FILTER

        /** Opens a media title's page. */
        const val INTENT_OPEN_MEDIA = AppIntents.INTENT_OPEN_MEDIA
        const val INTENT_MEDIA_SOURCE = AppIntents.INTENT_MEDIA_SOURCE
        const val INTENT_MEDIA_URL = AppIntents.INTENT_MEDIA_URL
        const val INTENT_MEDIA_TITLE = AppIntents.INTENT_MEDIA_TITLE
        const val INTENT_MEDIA_COVER = AppIntents.INTENT_MEDIA_COVER

        /** Resumes an episode or chapter launched from the Play Next row. */
        const val INTENT_WATCH_NEXT = AppIntents.INTENT_WATCH_NEXT
        const val INTENT_WN_KIND = AppIntents.INTENT_WN_KIND
        const val INTENT_WN_ITEM_KEY = AppIntents.INTENT_WN_ITEM_KEY
        const val INTENT_WN_UNIT_KEY = AppIntents.INTENT_WN_UNIT_KEY
        const val INTENT_WN_POSITION = AppIntents.INTENT_WN_POSITION
        const val INTENT_WN_LENGTH = AppIntents.INTENT_WN_LENGTH
        const val INTENT_WN_TITLE = AppIntents.INTENT_WN_TITLE
        const val INTENT_WN_COVER = AppIntents.INTENT_WN_COVER
        const val INTENT_WN_UNIT_LABEL = AppIntents.INTENT_WN_UNIT_LABEL
        const val INTENT_WN_SOURCE_NAME = AppIntents.INTENT_WN_SOURCE_NAME
    }
}
