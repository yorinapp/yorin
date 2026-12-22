package eu.kanade.tachiyomi.ui.main

import android.app.SearchManager
import android.content.Intent
import android.os.Bundle
import androidx.activity.enableEdgeToEdge
import androidx.compose.foundation.layout.Box
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.core.splashscreen.SplashScreen.Companion.installSplashScreen
import androidx.lifecycle.lifecycleScope
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.Navigator
import dev.zacsweers.metro.Inject
import eu.kanade.presentation.util.DefaultNavigatorScreenTransition
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.ui.more.NewUpdateScreen
import eu.kanade.tachiyomi.util.system.isBenchmarkBuildType
import kotlinx.coroutines.launch
import mihon.app.di.AppGraph
import mihon.app.di.appGraph
import mihon.core.metro.metroGraph
import mihon.domain.database.repository.DatabaseRepository
import mihon.feature.account.continueon.ContinueOnOpener
import mihon.feature.account.continueon.MissingSource
import mihon.feature.account.continueon.TvMissingSourcePanel
import mihon.feature.account.setup.SetupSheetHost
import mihon.feature.account.setup.SetupSnackbarHost
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.tv.TvDownloadQueueScreen
import mihon.feature.tv.TvMangaDetailScreen
import mihon.feature.tv.TvMangaHistoryScreen
import mihon.feature.tv.TvMediaDetailScreen
import mihon.feature.tv.TvRootScreen
import mihon.feature.tv.TvSection
import tachiyomi.core.common.Constants
import yorin.account.Keys
import yorin.account.NowPlayingRecord
import yorin.shell.tv.TvNavigationRoot
import yorin.shell.tv.TvUtilityHostScreen

class TvMainActivity : BaseActivity() {

    @Inject private lateinit var databaseRepository: DatabaseRepository

    private val launchState = LaunchState()
    private lateinit var navigator: Navigator
    private var watchNextMissingSource by mutableStateOf<MissingSource?>(null)

    init {
        registerSecureActivity(this)
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        metroGraph<AppGraph>().inject(this)
        val isLaunch = savedInstanceState == null
        val splashScreen = if (isLaunch) installSplashScreen() else null
        super.onCreate(savedInstanceState)
        enableEdgeToEdge()

        setLaunchContent(launchState, splashScreen, databaseRepository) {
            TvNavigationRoot(
                rootScreen = TvRootScreen,
                registry = tvRouteRegistry,
                onNavigatorReady = { navigator, _ ->
                    LaunchedEffect(navigator) {
                        this@TvMainActivity.navigator = navigator
                        launchState.ready = true
                        launchState.collectIntents(navigator, ::handleIntentAction)
                    }
                },
            ) { navigator ->
                Box {
                    DefaultNavigatorScreenTransition(navigator = navigator)
                    if (remember { appGraph.yorinAccount.available }) {
                        Box(Modifier.align(Alignment.BottomCenter)) {
                            SetupSnackbarHost(appGraph.yorinAccount)
                        }
                        SetupSheetHost(
                            onOpen = {
                                appGraph.yorinAccount.closeSetupSheet()
                                openTvSection(TvSection.SOURCES)
                            },
                        )
                    }
                    watchNextMissingSource?.let { source ->
                        TvMissingSourcePanel(source) { watchNextMissingSource = null }
                    }
                }
                if (isLaunch && !isBenchmarkBuildType) {
                    CheckForUpdates(
                        isUpdateScreen = { it is TvUtilityHostScreen && it.root is NewUpdateScreen },
                        open = { navigator.push(TvUtilityHostScreen(it)) },
                    )
                }
            }
        }
    }

    private fun openTvSection(section: TvSection, screen: Screen? = null) {
        navigator.popUntilRoot()
        lifecycleScope.launch {
            TvRootScreen.open(section)
            screen?.let(navigator::push)
        }
    }

    private fun handleIntentAction(intent: Intent, navigator: Navigator) {
        dismissNotification(intent)
        when (intent.action) {
            Constants.SHORTCUT_LIBRARY, Constants.SHORTCUT_UPDATES -> openTvSection(TvSection.MANGA)
            Constants.SHORTCUT_HISTORY -> openTvSection(TvSection.MANGA, TvMangaHistoryScreen())
            Constants.SHORTCUT_DOWNLOADS -> openTvSection(TvSection.MANGA, TvDownloadQueueScreen())
            Constants.SHORTCUT_SOURCES, Constants.SHORTCUT_EXTENSIONS -> openTvSection(TvSection.SOURCES)
            Constants.SHORTCUT_MANGA -> {
                val id = intent.extras?.getLong(Constants.MANGA_EXTRA) ?: return
                if ((navigator.lastItem as? TvMangaDetailScreen)?.mangaId != id) {
                    navigator.push(TvMangaDetailScreen(id))
                }
            }
            Intent.ACTION_APPLICATION_PREFERENCES -> openTvSection(TvSection.SETTINGS)
            Intent.ACTION_SEARCH, Intent.ACTION_SEND, "com.google.android.gms.actions.SEARCH_ACTION" -> {
                val query = intent.getStringExtra(SearchManager.QUERY) ?: intent.getStringExtra(Intent.EXTRA_TEXT)
                search(query, null)
            }
            AppIntents.INTENT_SEARCH -> {
                search(intent.getStringExtra(AppIntents.INTENT_SEARCH_QUERY), SearchScope.MANGA)
            }
            AppIntents.INTENT_OPEN_MEDIA -> {
                val url = intent.getStringExtra(AppIntents.INTENT_MEDIA_URL) ?: return
                val sourceId = intent.getLongExtra(AppIntents.INTENT_MEDIA_SOURCE, -1)
                val current = navigator.lastItem as? TvMediaDetailScreen
                if (sourceId == -1L || (current?.sourceId == sourceId && current.url == url)) return
                navigator.push(
                    TvMediaDetailScreen(
                        sourceId,
                        url,
                        intent.getStringExtra(AppIntents.INTENT_MEDIA_TITLE).orEmpty(),
                        intent.getStringExtra(AppIntents.INTENT_MEDIA_COVER),
                    ),
                )
            }
            AppIntents.INTENT_WATCH_NEXT -> openWatchNext(intent)
            Intent.ACTION_VIEW -> handleViewIntent(intent, navigator) { navigator.push(TvUtilityHostScreen(it)) }
        }
    }

    private fun search(query: String?, scope: SearchScope?) {
        if (query.isNullOrEmpty()) return
        navigator.popUntilRoot()
        lifecycleScope.launch { TvRootScreen.search(query, scope) }
    }

    private fun openWatchNext(intent: Intent) {
        val itemKey = intent.getStringExtra(AppIntents.INTENT_WN_ITEM_KEY) ?: return
        val unitKey = intent.getStringExtra(AppIntents.INTENT_WN_UNIT_KEY) ?: return
        val kindName = intent.getStringExtra(AppIntents.INTENT_WN_KIND)
        val kind = NowPlayingRecord.Kind.entries.firstOrNull { it.name == kindName } ?: return
        val item = Keys.parseItem(itemKey) ?: return
        val record = NowPlayingRecord(
            deviceId = "",
            deviceName = "",
            kind = kind,
            itemKey = itemKey,
            unitKey = unitKey,
            position = intent.getLongExtra(AppIntents.INTENT_WN_POSITION, 0L),
            length = intent.getLongExtra(AppIntents.INTENT_WN_LENGTH, 0L),
            state = NowPlayingRecord.State.PAUSED,
            at = System.currentTimeMillis(),
            title = intent.getStringExtra(AppIntents.INTENT_WN_TITLE),
            cover = intent.getStringExtra(AppIntents.INTENT_WN_COVER),
            unitLabel = intent.getStringExtra(AppIntents.INTENT_WN_UNIT_LABEL),
            source = intent.getStringExtra(AppIntents.INTENT_WN_SOURCE_NAME)?.let {
                NowPlayingRecord.Origin(item.sourceId.toString(), it)
            },
        )
        lifecycleScope.launch {
            watchNextMissingSource = ContinueOnOpener.openRecord(this@TvMainActivity, navigator, record)
        }
    }
}
