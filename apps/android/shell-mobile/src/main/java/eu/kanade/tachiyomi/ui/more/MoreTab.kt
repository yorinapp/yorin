package eu.kanade.tachiyomi.ui.more

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.graphics.vector.rememberVectorPainter
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import cafe.adriel.voyager.navigator.tab.TabOptions
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.more.MoreScreen
import eu.kanade.presentation.util.Tab
import eu.kanade.tachiyomi.ui.download.DownloadQueueScreen
import eu.kanade.tachiyomi.ui.setting.SettingsScreen
import eu.kanade.tachiyomi.ui.stats.StatsScreen
import eu.kanade.tachiyomi.util.system.friendsConfigured
import mihon.feature.account.AccountSettingsScreen
import mihon.feature.account.FriendsScreen
import mihon.feature.friends.ui.ArenaScreen
import mihon.feature.media.download.ui.MediaDownloadsScreen
import mihon.feature.media.ui.library.categoriesScreenFor
import mihon.feature.media.ui.rememberMediaMode
import mihon.feature.transfer.SendToTvScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Settings
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

data object MoreTab : Tab {

    override val options: TabOptions
        @Composable
        get() {
            return TabOptions(
                index = 4u,
                title = stringResource(MR.strings.label_settings),
                icon = rememberVectorPainter(MaterialSymbols.RoundedFilled.Settings),
            )
        }

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<MoreViewModel>()
        val mode = rememberMediaMode()
        val downloadQueueState by viewModel.downloadQueueState.collectAsState()
        MoreScreen(
            downloadQueueStateProvider = { downloadQueueState },
            downloadedOnly = viewModel.downloadedOnly,
            onDownloadedOnlyChange = { viewModel.downloadedOnly = it },
            incognitoMode = viewModel.incognitoMode,
            onIncognitoModeChange = { viewModel.incognitoMode = it },
            onClickDownloadQueue = { navigator.push(DownloadQueueScreen) },
            onClickMediaDownloads = { navigator.push(MediaDownloadsScreen()) },
            onClickCategories = { navigator.push(categoriesScreenFor(mode)) },
            onClickStats = { navigator.push(StatsScreen()) },
            onClickLeague = { navigator.push(ArenaScreen()) }.takeIf { friendsConfigured },
            onClickSettings = { navigator.push(SettingsScreen(it)) },
            onClickAccount = { navigator.push(AccountSettingsScreen) },
            onClickFriends = { navigator.push(FriendsScreen) },
            onClickSendToTv = { navigator.push(SendToTvScreen) },
            onClickSources = { navigator.push(mihon.feature.sources.SourcesScreen()) },
            onClickHabits = { navigator.push(mihon.feature.habits.SettingsHabitsScreen) },
        )
    }
}
