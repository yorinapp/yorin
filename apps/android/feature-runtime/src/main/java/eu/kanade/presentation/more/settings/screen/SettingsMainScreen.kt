package eu.kanade.presentation.more.settings.screen

import androidx.compose.foundation.background
import androidx.compose.foundation.isSystemInDarkTheme
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.material3.rememberTopAppBarState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.remember
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.toArgb
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.core.graphics.ColorUtils
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.more.settings.screen.about.AboutScreen
import eu.kanade.presentation.util.LocalBackPress
import eu.kanade.presentation.util.Screen
import mihon.app.AppBuildConfig
import mihon.app.di.appGraph
import mihon.feature.account.AccountSettingsCard
import mihon.feature.account.AccountSettingsScreen
import mihon.feature.discord.DiscordSettingsScreen
import mihon.feature.habits.SettingsHabitsScreen
import mihon.feature.sources.SourcesScreen
import mihon.feature.transfer.ReceiveFromPhoneScreen
import mihon.feature.transfer.SendToTvScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.ChromeReaderMode
import mihon.icons.materialsymbols.rounded.Code
import mihon.icons.materialsymbols.rounded.CollectionsBookmark
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.LocalFireDepartment
import mihon.icons.materialsymbols.rounded.Palette
import mihon.icons.materialsymbols.rounded.Security
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.rounded.Storage
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.rounded.Translate
import mihon.icons.materialsymbols.roundedfilled.Extension
import mihon.icons.simpleicons.Discord
import mihon.icons.simpleicons.SimpleIcons
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.navigation.Route
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

object SettingsMainScreen : Screen() {

    @Composable
    override fun Content() {
        Content(twoPane = false)
    }

    @Composable
    private fun getPalerSurface(): Color {
        val surface = MaterialTheme.colorScheme.surface
        val dark = isSystemInDarkTheme()
        return remember(surface, dark) {
            val arr = FloatArray(3)
            ColorUtils.colorToHSL(surface.toArgb(), arr)
            arr[2] = if (dark) {
                arr[2] - 0.05f
            } else {
                arr[2] + 0.02f
            }.coerceIn(0f, 1f)
            Color.hsl(arr[0], arr[1], arr[2])
        }
    }

    @Composable
    fun Content(twoPane: Boolean) {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val backPress = LocalBackPress.currentOrThrow
        val containerColor = if (twoPane) getPalerSurface() else MaterialTheme.colorScheme.surface
        val context = LocalContext.current
        val mediaEnabled by context.appGraph.mediaPreferences.enabled.collectAsState()
        val dpad = LocalDeviceCapabilities.current.isDpad
        val groups = remember(mediaEnabled, dpad) {
            val otherSide = if (dpad) SendToTvScreen else ReceiveFromPhoneScreen
            allGroups
                .map { group ->
                    group.filter {
                        (mediaEnabled || it.screen != SettingsWatchingScreen) &&
                            it.screen != otherSide &&
                            // Presence is phone only, and only in a build with the Discord SDK.
                            (it.screen != DiscordSettingsScreen || (AppBuildConfig.discordSdk && !dpad))
                    }
                }
                .filter { it.isNotEmpty() }
                // A TV is set up from the phone: that comes first in its settings, not under Advanced.
                .sortedByDescending { group -> dpad && group.any { it.screen == ReceiveFromPhoneScreen } }
        }
        val topBarState = rememberTopAppBarState()
        // On TV, Settings is the root of its page's own back stack: an Up arrow there would do nothing, and as the
        // page's first item it would take the focus the menu hands over instead of the list.
        val navigateUp = backPress::invoke.takeUnless { dpad && navigator.parent?.canPop == false }

        Scaffold(
            topBarScrollBehavior = TopAppBarDefaults.pinnedScrollBehavior(topBarState),
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.label_settings),
                    navigateUp = navigateUp,
                    scrollBehavior = scrollBehavior,
                )
            },
            containerColor = containerColor,
            content = { contentPadding ->
                val state = rememberLazyListState()
                LazyColumn(
                    state = state,
                    contentPadding = contentPadding,
                ) {
                    item(key = "search") {
                        IosSearchField(
                            query = "",
                            onQueryChange = {},
                            placeholder = stringResource(MR.strings.search_settings_hint),
                            onClick = { navigator.navigate(SettingsSearchScreen(), twoPane) },
                        )
                    }
                    item(key = "account") {
                        val accountSelected = twoPane && navigator.items.first() == AccountSettingsScreen
                        Box(
                            Modifier
                                .padding(top = 8.dp)
                                .groupedRow(0, 1)
                                .then(
                                    if (accountSelected) {
                                        Modifier.background(MaterialTheme.colorScheme.surfaceVariant)
                                    } else {
                                        Modifier
                                    },
                                ),
                        ) {
                            AccountSettingsCard(onClick = { navigator.navigate(AccountSettingsScreen, twoPane) })
                        }
                    }
                    // One place for repos, add-ons and servers, highlighted near the top as on iOS.
                    item(key = "sources") {
                        Spacer(Modifier.height(24.dp))
                        Column(
                            Modifier
                                .groupedRow(0, 1)
                                .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
                        ) {
                            GroupedRow(
                                title = stringResource(MR.strings.src_title),
                                subtitle = stringResource(MR.strings.settings_sources_row_subtitle),
                                icon = MaterialSymbols.RoundedFilled.Extension,
                                iconColor = IosColors.Purple,
                                onClick = {
                                    if (twoPane) {
                                        navigator.replaceAll(SourcesScreen())
                                    } else {
                                        appNavigator.push(Route.Sources())
                                    }
                                },
                            )
                        }
                    }
                    // Sections as in iOS Settings, one rounded card per group of rows.
                    groups.forEachIndexed { groupIndex, group ->
                        item(key = "gap$groupIndex") { Spacer(Modifier.height(24.dp)) }
                        itemsIndexed(
                            items = group,
                            key = { index, _ -> "settings-$groupIndex-$index" },
                        ) { index, item ->
                            val selected = twoPane && navigator.items.first()::class == item.screen::class
                            // Grey on grey is too faint to read from a couch.
                            val titleColor = if (selected && !dpad) {
                                MaterialTheme.colorScheme.onSurfaceVariant
                            } else {
                                MaterialTheme.colorScheme.onSurface
                            }
                            Column(modifier = Modifier.groupedRow(index, group.size)) {
                                if (index > 0) GroupedDivider()
                                GroupedRow(
                                    title = stringResource(item.titleRes),
                                    icon = item.icon,
                                    iconColor = item.color,
                                    value = item.formatValue?.invoke(),
                                    titleColor = titleColor,
                                    modifier = if (selected) {
                                        Modifier.background(MaterialTheme.colorScheme.surfaceVariant)
                                    } else {
                                        Modifier
                                    },
                                    onClick = { navigator.navigate(item.screen, twoPane) },
                                )
                            }
                        }
                    }
                    item { Spacer(Modifier.height(24.dp)) }
                }
            },
        )
    }

    private fun Navigator.navigate(screen: VoyagerScreen, twoPane: Boolean) {
        if (twoPane) replaceAll(screen) else push(screen)
    }

    private data class Item(
        val titleRes: StringResource,
        val icon: ImageVector,
        val color: Color,
        val screen: VoyagerScreen,
        val formatValue: (@Composable () -> String?)? = null,
    )

    private val allGroups = listOf(
        listOf(
            Item(
                MR.strings.pref_category_appearance,
                MaterialSymbols.Rounded.Palette,
                IosColors.Blue,
                SettingsAppearanceScreen,
            ),
        ),
        listOf(
            Item(
                MR.strings.pref_category_library,
                MaterialSymbols.Rounded.CollectionsBookmark,
                IosColors.Red,
                SettingsLibraryScreen,
            ),
            Item(
                MR.strings.pref_category_reader,
                MaterialSymbols.AutoMirroredRounded.ChromeReaderMode,
                IosColors.Green,
                SettingsReaderScreen,
            ),
            Item(
                MR.strings.habits_pref_group,
                MaterialSymbols.Rounded.LocalFireDepartment,
                IosColors.Orange,
                SettingsHabitsScreen,
                formatValue = {
                    val goalOn by LocalContext.current.appGraph.habitsPreferences.dailyGoalEnabled.collectAsState()
                    if (goalOn) null else stringResource(MR.strings.off)
                },
            ),
            Item(
                MR.strings.pref_category_watching,
                MaterialSymbols.Rounded.SmartDisplay,
                IosColors.Pink,
                SettingsWatchingScreen,
            ),
            Item(
                MR.strings.translation_title,
                MaterialSymbols.Rounded.Translate,
                IosColors.Blue,
                SettingsTranslationScreen,
            ),
            Item(
                MR.strings.pref_category_downloads,
                MaterialSymbols.Rounded.Download,
                IosColors.Teal,
                SettingsDownloadScreen,
            ),
            Item(
                MR.strings.browse,
                MaterialSymbols.Rounded.Explore,
                IosColors.Cyan,
                SettingsBrowseScreen,
            ),
        ),
        listOf(
            Item(
                MR.strings.pref_category_tracking,
                MaterialSymbols.Rounded.Sync,
                IosColors.Orange,
                SettingsTrackingScreen,
            ),
            Item(
                MR.strings.discord_pref_group,
                SimpleIcons.Discord,
                IosColors.Indigo,
                DiscordSettingsScreen,
            ),
            Item(
                MR.strings.label_data_storage,
                MaterialSymbols.Rounded.Storage,
                IosColors.Purple,
                SettingsDataScreen,
            ),
        ),
        listOf(
            Item(
                MR.strings.pref_category_security,
                MaterialSymbols.Rounded.Security,
                IosColors.Indigo,
                SettingsSecurityScreen,
            ),
            Item(
                MR.strings.pref_category_advanced,
                MaterialSymbols.Rounded.Code,
                IosColors.DarkGray,
                SettingsAdvancedScreen,
            ),
        ),
        listOf(
            Item(
                MR.strings.transfer_send_title,
                MaterialSymbols.Rounded.SmartDisplay,
                IosColors.Indigo,
                SendToTvScreen,
            ),
            Item(
                MR.strings.transfer_receive_title,
                MaterialSymbols.Rounded.Sync,
                IosColors.Blue,
                ReceiveFromPhoneScreen,
            ),
        ),
        listOf(
            Item(
                MR.strings.pref_category_about,
                MaterialSymbols.Rounded.Info,
                IosColors.Gray,
                AboutScreen,
                formatValue = { AboutScreen.getVersionName(buildTime = null) },
            ),
        ),
    )
}
