package eu.kanade.presentation.more.settings.screen

import androidx.compose.runtime.Composable
import androidx.compose.runtime.ReadOnlyComposable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.more.settings.Preference
import mihon.app.di.appGraph
import mihon.feature.media.discover.DiscoverLayout
import mihon.feature.media.discover.DiscoverViewModel
import mihon.feature.media.discover.ui.EditDiscoverSheet
import mihon.feature.media.discover.ui.rowTitles
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.icon
import mihon.feature.media.ui.label
import mihon.feature.media.ui.rememberModeCounts
import mihon.feature.media.ui.tint
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourcesScreen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.isTabletUi
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/** Settings › Modes: one switch per mode, then the settings of the modes that are on. */
object SettingsMediaScreen : SearchableSettings {

    @ReadOnlyComposable
    @Composable
    override fun getTitleRes() = MR.strings.media_manage_modes_title

    @Composable
    override fun getPreferences(): List<Preference> {
        val context = LocalContext.current
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val twoPane = isTabletUi()

        fun openSources(kind: SourceKind) {
            if (twoPane) {
                navigator.push(SourcesScreen(initialKind = kind))
            } else {
                appNavigator.push(Route.Sources(kind = kind.name))
            }
        }

        val preferences = remember { context.appGraph.mediaPreferences }
        val enabled by preferences.enabled.collectAsState()
        val hidden by preferences.hiddenModes.collectAsState()
        val novelsOn by preferences.novelsEnabled.collectAsState()
        val flags = MediaModes.Flags(hidden, enabled, novelsOn)
        val modesOn = MediaModes.on(flags)
        val showMedia = MediaMode.ANIME in modesOn || MediaMode.MOVIES_TV in modesOn
        val torrentsOn by remember { context.appGraph.torrentPreferences.enabled }.collectAsState()
        val torBoxOn by remember { context.appGraph.torBox.connected }.collectAsState()
        val discoverPreferences = remember { context.appGraph.discoverPreferences }
        var editDiscover by remember { mutableStateOf(false) }
        if (editDiscover) {
            val installed by context.appGraph.mediaSourceManager.installed.collectAsState()
            val sources = installed.orEmpty().values.filter { source ->
                source.entry.type.isEmpty() || source.entry.type.any { it.equals("anime", true) }
            }
            val order by discoverPreferences.order.collectAsState()
            val available = DiscoverLayout.ordered(
                DiscoverLayout.decode(order),
                DiscoverLayout.defaultOrder + sources.map { DiscoverLayout.sourceRowId(it.id) },
            )
            val titles = rowTitles(DiscoverViewModel.State(sourceNames = sources.associate { it.id to it.entry.name }))
            EditDiscoverSheet(available, titles, onDismissRequest = { editDiscover = false })
        }
        return listOfNotNull(
            Preference.PreferenceItem.CustomPreference(
                title = stringResource(MR.strings.media_manage_modes_title),
                searchTitles = MediaMode.entries.map { it.label() },
            ) {
                val counts = rememberModeCounts(true)
                GroupedSection(footer = stringResource(MR.strings.media_manage_modes_footer)) {
                    MediaMode.entries.forEachIndexed { index, mode ->
                        if (index > 0) GroupedDivider()
                        val on = mode in modesOn
                        GroupedSwitchRow(
                            title = mode.label(),
                            subtitle = if (on) {
                                counts[mode]?.let { stringResource(MR.strings.media_mode_count, it) }
                            } else {
                                stringResource(MR.strings.off)
                            },
                            checked = on,
                            enabled = MediaModes.canTurnOff(flags, mode) || !on,
                            onCheckedChange = { value ->
                                val next = MediaModes.setOn(flags, mode, value)
                                preferences.apply(next)
                            },
                            icon = mode.icon,
                            iconColor = mode.tint,
                        )
                    }
                }
            },
            Preference.PreferenceGroup(
                title = stringResource(MR.strings.pref_media_hub_group),
                preferenceItems = listOf(
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.pref_category_watching),
                        subtitle = stringResource(MR.strings.pref_watching_summary),
                        onClick = { navigator.push(SettingsWatchingScreen) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.pref_media_downloads_storage),
                        subtitle = stringResource(MR.strings.pref_media_downloads_storage_summary),
                        onClick = { navigator.push(SettingsMediaDownloadsScreen) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.torrent_streaming),
                        subtitle = stringResource(if (torrentsOn) MR.strings.on else MR.strings.off),
                        onClick = { navigator.push(SettingsTorrentScreen) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.torbox_debrid),
                        subtitle = if (torBoxOn) {
                            stringResource(MR.strings.torbox_title)
                        } else {
                            stringResource(MR.strings.torbox_summary)
                        },
                        onClick = { navigator.push(SettingsTorBoxScreen) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.manage_sources),
                        subtitle = stringResource(MR.strings.manage_sources_summary),
                        onClick = { openSources(SourceKind.ANIME) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.pref_media_sources),
                        onClick = { openSources(SourceKind.MOVIES_TV) },
                    ),
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.pref_category_tracking),
                        onClick = { navigator.push(SettingsTrackingScreen) },
                    ),
                ),
            ).takeIf { showMedia },
            Preference.PreferenceGroup(
                title = stringResource(MR.strings.pref_novels_enabled),
                preferenceItems = listOf(
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.src_menu_novel_sources),
                        onClick = { openSources(SourceKind.NOVELS) },
                    ),
                ),
            ).takeIf { novelsOn },
            Preference.PreferenceGroup(
                title = stringResource(MR.strings.discover_title),
                preferenceItems = listOf(
                    Preference.PreferenceItem.TextPreference(
                        title = stringResource(MR.strings.discover_edit),
                        subtitle = stringResource(MR.strings.discover_edit_summary),
                        onClick = { editDiscover = true },
                    ),
                    Preference.PreferenceItem.SwitchPreference(
                        preference = discoverPreferences.adult,
                        title = stringResource(MR.strings.discover_adult),
                        subtitle = stringResource(MR.strings.discover_adult_summary),
                    ),
                ),
            ).takeIf { showMedia },
        )
    }
}
