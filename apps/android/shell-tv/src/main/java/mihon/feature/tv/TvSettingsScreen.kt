package mihon.feature.tv

import android.content.ActivityNotFoundException
import android.content.Intent
import android.text.format.DateUtils
import androidx.activity.compose.rememberLauncherForActivityResult
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.selected
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.toggleableState
import androidx.compose.ui.state.ToggleableState
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import cafe.adriel.voyager.core.screen.Screen
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.domain.track.model.AutoTrackState
import eu.kanade.domain.ui.model.AppTheme
import eu.kanade.presentation.more.settings.screen.SettingsAppearanceScreen
import eu.kanade.presentation.more.settings.screen.SettingsDataScreen
import eu.kanade.presentation.more.settings.screen.SettingsLibraryScreen
import eu.kanade.presentation.more.settings.screen.SettingsTrackingScreen
import eu.kanade.presentation.more.settings.screen.SettingsWatchingScreen
import eu.kanade.presentation.more.settings.screen.about.AboutScreen
import eu.kanade.presentation.more.settings.screen.data.RestoreBackupScreen
import eu.kanade.tachiyomi.data.backup.restore.BackupRestoreWorker
import eu.kanade.tachiyomi.util.system.toast
import eu.kanade.tachiyomi.util.system.workManager
import kotlinx.coroutines.launch
import mihon.app.AppBuildConfig
import mihon.app.di.appGraph
import mihon.feature.account.AccountSettingsScreen
import mihon.feature.managesources.ManageSourcesScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.label
import mihon.feature.sources.SourcesScreen
import mihon.feature.transfer.ReceiveFromPhoneScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.CollectionsBookmark
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.LocalLibrary
import mihon.icons.materialsymbols.rounded.Movie
import mihon.icons.materialsymbols.rounded.Palette
import mihon.icons.materialsymbols.rounded.QueryStats
import mihon.icons.materialsymbols.rounded.Replay
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.roundedfilled.Extension
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import mihon.icons.materialsymbols.roundedfilled.VisibilityOff
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.toggle
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.shell.tv.TvUtilityHostScreen

enum class TvSettingsSection(val title: StringResource, val description: StringResource, val icon: ImageVector) {
    MODES(MR.strings.tvui_settings_modes, MR.strings.tvui_settings_modes_desc, MaterialSymbols.Rounded.SmartDisplay),
    APPEARANCE(
        MR.strings.tvui_settings_appearance,
        MR.strings.tvui_settings_appearance_desc,
        MaterialSymbols.Rounded.Palette,
    ),
    PLAYER(
        MR.strings.tvui_settings_player,
        MR.strings.tvui_settings_player_desc,
        MaterialSymbols.RoundedFilled.PlayArrow,
    ),
    SOURCES(
        MR.strings.tvui_settings_sources_addons,
        MR.strings.tvui_settings_sources_addons_desc,
        MaterialSymbols.RoundedFilled.Extension,
    ),
    LIBRARY(
        MR.strings.tvui_settings_library,
        MR.strings.tvui_settings_library_desc,
        MaterialSymbols.Rounded.CollectionsBookmark,
    ),
    TRACKING(
        MR.strings.tvui_settings_tracking,
        MR.strings.tvui_settings_tracking_desc,
        MaterialSymbols.Rounded.QueryStats,
    ),
    BACKUP_SYNC(
        MR.strings.tvui_settings_backup_sync,
        MR.strings.tvui_settings_backup_sync_desc,
        MaterialSymbols.Rounded.Sync,
    ),
    ABOUT(MR.strings.tvui_settings_about, MR.strings.tvui_settings_about_desc, MaterialSymbols.Rounded.Info),
}

internal enum class Swatch(val label: StringResource, val theme: AppTheme, val background: Color, val accent: Color) {
    NIGHT(MR.strings.tvui_palette_night, AppTheme.DEFAULT, TvPalette.Ground, TvModeAccents.Anime),
    MIDNIGHT(MR.strings.tvui_palette_midnight, AppTheme.TOKYONIGHT, Color(0xFF0D152F), Color(0xFF5C79D8)),
    OLED(MR.strings.tvui_palette_oled, AppTheme.MONOCHROME, Color.Black, Color.White),
    FOREST(MR.strings.tvui_palette_forest, AppTheme.GREEN_APPLE, Color(0xFF101A14), Color(0xFF7FC190)),
    EMBER(MR.strings.tvui_palette_ember, AppTheme.YOTSUBA, Color(0xFF1A100C), TvModeAccents.Books),
}

internal fun tvSwatch(theme: AppTheme, oled: Boolean): Swatch? =
    if (oled) Swatch.OLED else Swatch.entries.find { it.theme == theme }

private data class ModeOption(
    val mode: MediaMode,
    val description: StringResource,
    val icon: ImageVector,
)

private val modes = listOf(
    ModeOption(
        MediaMode.ANIME,
        MR.strings.tvui_setup_mode_anime_desc,
        MaterialSymbols.Rounded.SmartDisplay,
    ),
    ModeOption(
        MediaMode.MOVIES_TV,
        MR.strings.tvui_setup_mode_movies_desc,
        MaterialSymbols.Rounded.Movie,
    ),
    ModeOption(
        MediaMode.MANGA,
        MR.strings.tvui_setup_mode_manga_desc,
        MaterialSymbols.Rounded.LocalLibrary,
    ),
    ModeOption(
        MediaMode.NOVELS,
        MR.strings.tvui_setup_mode_books_desc,
        MaterialSymbols.Rounded.Book,
    ),
)

@Composable
internal fun TvSettingsPage() {
    val context = LocalContext.current
    val graph = context.appGraph
    val navigator = LocalNavigator.currentOrThrow
    val open: (Screen) -> Unit = { navigator.push(TvUtilityHostScreen(it)) }
    var section by rememberSaveable { mutableStateOf(TvSettingsSection.MODES) }
    val media = graph.mediaPreferences
    val hidden by media.hiddenModes.collectAsState()
    val enabled by media.enabled.collectAsState()
    val novels by media.novelsEnabled.collectAsState()
    val mode by media.mode.collectAsState()
    val visible = MediaModes.on(MediaModes.Flags(hidden, enabled, novels))
    val current = MediaModes.effective(enabled, mode, hidden, novels)

    val ui = graph.uiPreferences
    val theme by ui.appTheme.collectAsState()
    val oled by ui.themeDarkAmoled.collectAsState()
    val swatch = tvSwatch(theme, oled)
    val store = graph.preferenceStore
    val follow = remember(store) { store.getBoolean("tv_accent_follows_mode", true) }
    val hero = remember(store) { store.getBoolean("tv_hero_auto_rotate", true) }
    val motion = remember(store) { store.getBoolean("tv_reduce_motion", false) }
    val followsMode by follow.collectAsState()
    val heroAutoRotate by hero.collectAsState()
    val reduceMotion by motion.collectAsState()
    val accent = if (followsMode) TvModeAccents.forMode(current) else swatch?.accent ?: TvModeAccents.Anime
    val library = graph.libraryPreferences
    val columns by library.landscapeColumns.collectAsState()

    val scope = rememberCoroutineScope()
    val picker = rememberLauncherForActivityResult(ActivityResultContracts.OpenDocument()) { uri ->
        if (uri == null) return@rememberLauncherForActivityResult
        try {
            context.contentResolver.takePersistableUriPermission(uri, Intent.FLAG_GRANT_READ_URI_PERMISSION)
        } catch (_: SecurityException) {
            context.toast(MR.strings.file_picker_uri_permission_unsupported)
            return@rememberLauncherForActivityResult
        }
        open(RestoreBackupScreen(uri.toString()))
    }
    val active = section
    val sources = if (active == TvSettingsSection.SOURCES) {
        val stores by remember(graph) { graph.extensionStoreRepository.getAllAsFlow() }
            .collectAsStateWithLifecycle(initialValue = emptyList())
        val addons by graph.stremioAddonManager.addons.collectAsStateWithLifecycle()
        val disabled by graph.sourcePreferences.disabledSources.collectAsState()
        SourceSummary(
            repositories = stores.map { it.name },
            addons = addons.orEmpty().map { it.manifest.name },
            hidden = disabled.size,
        )
    } else {
        SourceSummary(emptyList(), emptyList(), 0)
    }
    TvTheme(accent = accent, reduceMotion = reduceMotion) {
        SettingsLayout(
            section = active,
            onSection = { section = it },
            background = swatch?.background ?: TvPalette.Ground,
        ) { back ->
            when (active) {
                TvSettingsSection.MODES -> modeCards(
                    back = back,
                    visible = visible,
                    current = current,
                    onToggle = { target ->
                        val flags = media.flags()
                        val next = MediaModes.setOn(flags, target, target !in MediaModes.on(flags))
                        media.apply(next)
                        val remaining = MediaModes.on(next)
                        if (media.mode.get() !in remaining) media.mode.set(remaining.first())
                    },
                    onCycle = {
                        val choices = modes.map { it.mode }.filter { it in visible }
                        media.mode.set(choices[(choices.indexOf(current) + 1) % choices.size])
                    },
                )
                TvSettingsSection.APPEARANCE -> appearanceCards(
                    back = back,
                    swatch = swatch,
                    followsMode = followsMode,
                    columns = columns,
                    heroAutoRotate = heroAutoRotate,
                    reduceMotion = reduceMotion,
                    onSwatch = {
                        ui.appTheme.set(it.theme)
                        ui.themeDarkAmoled.set(it == Swatch.OLED)
                    },
                    onFollow = { follow.toggle() },
                    onColumns = {
                        library.landscapeColumns.set(
                            when (columns) {
                                8 -> 7
                                7, 0 -> 5
                                else -> 8
                            },
                        )
                    },
                    onHero = { hero.toggle() },
                    onMotion = { motion.toggle() },
                    onFull = { open(SettingsAppearanceScreen) },
                )
                TvSettingsSection.SOURCES -> sourceCards(
                    back = back,
                    sources = sources,
                    onSources = { open(SourcesScreen()) },
                    onHidden = { open(ManageSourcesScreen()) },
                )
                TvSettingsSection.BACKUP_SYNC -> backupCards(
                    back = back,
                    status = {
                        val account by graph.yorinAccount.state.collectAsStateWithLifecycle()
                        when {
                            !account.signedIn -> stringResource(MR.strings.tvui_rail_not_signed_in)
                            account.syncing -> stringResource(MR.strings.account_syncing)
                            account.lastSync > 0 -> stringResource(
                                MR.strings.account_last_sync,
                                DateUtils.getRelativeTimeSpanString(account.lastSync).toString(),
                            )
                            else -> stringResource(MR.strings.account_never_synced)
                        }
                    },
                    onLink = { open(ReceiveFromPhoneScreen) },
                    onSync = { open(AccountSettingsScreen) },
                    onBackup = { open(SettingsDataScreen) },
                    onRestore = {
                        scope.launch {
                            if (BackupRestoreWorker.isRunning(context.workManager)) {
                                context.toast(MR.strings.restore_in_progress)
                            } else {
                                try {
                                    picker.launch(arrayOf("*/*"))
                                } catch (_: ActivityNotFoundException) {
                                    context.toast(MR.strings.tv_no_file_picker)
                                }
                            }
                        }
                    },
                )
                TvSettingsSection.PLAYER -> {
                    val player = graph.playerPreferences
                    switchCard(back, MR.strings.player_autoplay, player.autoplay)
                    switchCard(back, MR.strings.player_skip_filler, player.skipFiller)
                    switchCard(back, MR.strings.player_match_frame_rate, player.matchFrameRate)
                    fullSettings(back) { open(SettingsWatchingScreen) }
                }
                TvSettingsSection.LIBRARY -> {
                    switchCard(back, MR.strings.action_display_unread_badge, library.unreadBadge)
                    switchCard(back, MR.strings.action_display_download_badge, library.downloadBadge)
                    switchCard(back, MR.strings.action_display_show_number_of_items, library.categoryNumberOfItems)
                    fullSettings(back) { open(SettingsLibraryScreen) }
                }
                TvSettingsSection.TRACKING -> {
                    val tracking = graph.trackPreferences
                    switchCard(back, MR.strings.pref_auto_update_manga_sync, tracking.autoUpdateTrack)
                    item {
                        val preference = tracking.autoUpdateTrackOnMarkRead
                        val state by preference.collectAsState()
                        TvSettingCard(
                            title = stringResource(MR.strings.pref_auto_update_manga_on_mark_read),
                            trailingText = stringResource(state.titleRes),
                            modifier = back,
                            onClick = {
                                val options = AutoTrackState.entries
                                preference.set(options[(state.ordinal + 1) % options.size])
                            },
                        )
                    }
                    fullSettings(back) { open(SettingsTrackingScreen) }
                }
                TvSettingsSection.ABOUT -> {
                    item {
                        TvSettingCard(
                            title = stringResource(MR.strings.version),
                            leadingIcon = MaterialSymbols.Rounded.Info,
                            trailingText = AppBuildConfig.versionName,
                            modifier = back,
                            onClick = { open(AboutScreen) },
                        )
                    }
                    fullSettings(back) { open(AboutScreen) }
                }
            }
        }
    }
}

@Composable
private fun SettingsLayout(
    section: TvSettingsSection,
    onSection: (TvSettingsSection) -> Unit,
    background: Color,
    modifier: Modifier = Modifier,
    content: LazyListScope.(Modifier) -> Unit,
) {
    val requesters = remember { TvSettingsSection.entries.associateWith { FocusRequester() } }
    val detail = remember { FocusRequester() }
    val toMenu = LocalTvToMenu.current
    val panel = Color(0xFF131218)
    val back = Modifier.onPreviewKeyEvent {
        if (it.key != Key.DirectionLeft || it.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
        requesters.getValue(section).requestFocus()
        true
    }
    Row(modifier.fillMaxSize().background(background)) {
        Column(
            Modifier
                .fillMaxHeight()
                .background(panel)
                .padding(start = LocalTvContentStart.current, end = 24.dp)
                .width(290.dp)
                .verticalScroll(rememberScrollState())
                .padding(vertical = 44.dp),
            verticalArrangement = Arrangement.spacedBy(6.dp),
        ) {
            Text(
                stringResource(MR.strings.label_settings),
                style = TvType.Title,
                color = TvPalette.TextPrimary,
                modifier = Modifier.padding(start = 12.dp, bottom = 24.dp),
            )
            TvSettingsSection.entries.forEach { entry ->
                val active = entry == section
                val interaction = remember { MutableInteractionSource() }
                val focused by interaction.collectIsFocusedAsState()
                val color = if (active || focused) Color.White else Color(0xFFCAC8D1)
                Row(
                    modifier = Modifier
                        .fillMaxWidth()
                        .height(50.dp)
                        .focusRequester(requesters.getValue(entry))
                        .onFocusChanged { if (it.isFocused) onSection(entry) }
                        .onPreviewKeyEvent {
                            if (it.type != KeyEventType.KeyDown) return@onPreviewKeyEvent false
                            when (it.key) {
                                Key.DirectionLeft -> (toMenu ?: return@onPreviewKeyEvent false)()
                                Key.DirectionRight -> detail.requestFocus()
                                else -> return@onPreviewKeyEvent false
                            }
                            true
                        }
                        .tvFocusGapRing(focused, cornerRadius = 25.dp, gapColor = panel)
                        .background(
                            when {
                                focused -> TvPalette.CardElevated
                                active -> TvPalette.PillSurface
                                else -> Color.Transparent
                            },
                            CircleShape,
                        )
                        .semantics { selected = active }
                        .clickable(interaction, indication = null, role = Role.Tab) {
                            if (active) detail.requestFocus() else onSection(entry)
                        }
                        .padding(horizontal = 16.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Icon(entry.icon, null, Modifier.size(20.dp), tint = color)
                    Text(
                        stringResource(entry.title),
                        modifier = Modifier.weight(1f),
                        style = TvType.Label,
                        fontWeight = if (active) FontWeight.ExtraBold else FontWeight.Medium,
                        color = color,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                    Icon(MaterialSymbols.Rounded.ChevronRight, null, Modifier.size(16.dp), tint = color)
                }
            }
        }
        Box(Modifier.fillMaxHeight().width(1.dp).background(TvPalette.Divider))
        key(section) {
            TvFocusPadding(48.dp) {
                LazyColumn(
                    modifier = Modifier
                        .weight(1f)
                        .fillMaxHeight()
                        .focusRequester(detail)
                        .focusRestorer()
                        .focusGroup(),
                    contentPadding = PaddingValues(start = 48.dp, top = 44.dp, end = 64.dp, bottom = 48.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    item {
                        Column(Modifier.padding(bottom = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
                            Text(stringResource(section.title), style = TvType.Title, color = TvPalette.TextPrimary)
                            Text(
                                stringResource(section.description),
                                style = TvType.Body,
                                color = TvPalette.TextSecondary,
                                maxLines = 1,
                                overflow = TextOverflow.Ellipsis,
                            )
                        }
                    }
                    content(back)
                }
            }
        }
    }
}

private fun Modifier.switchState(checked: Boolean) = semantics { toggleableState = ToggleableState(checked) }

private fun LazyListScope.switchCard(back: Modifier, title: StringResource, preference: Preference<Boolean>) {
    item {
        val checked by preference.collectAsState()
        TvSettingCard(
            title = stringResource(title),
            checked = checked,
            modifier = back.switchState(checked),
            onClick = { preference.toggle() },
        )
    }
}

private fun LazyListScope.fullSettings(back: Modifier, onClick: () -> Unit) {
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_open_full),
            subtitle = stringResource(MR.strings.tvui_settings_open_full_desc),
            leadingIcon = MaterialSymbols.Rounded.Settings,
            modifier = back,
            onClick = onClick,
        )
    }
}

private fun LazyListScope.modeCards(
    back: Modifier,
    visible: Set<MediaMode>,
    current: MediaMode?,
    onToggle: (MediaMode) -> Unit,
    onCycle: () -> Unit,
) {
    items(modes) { option ->
        val checked = option.mode in visible
        TvSettingCard(
            title = option.mode.label(),
            subtitle = stringResource(option.description),
            leadingIcon = option.icon,
            leadingIconContainer = TvModeAccents.forMode(option.mode),
            checked = checked,
            modifier = back.switchState(checked),
            onClick = { onToggle(option.mode) },
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_open_in),
            subtitle = stringResource(MR.strings.tvui_settings_open_in_desc),
            trailingText = current?.label() ?: stringResource(MR.strings.tvui_settings_last_used),
            modifier = back.padding(top = 8.dp),
            onClick = onCycle,
        )
    }
}

private fun LazyListScope.appearanceCards(
    back: Modifier,
    swatch: Swatch?,
    followsMode: Boolean,
    columns: Int,
    heroAutoRotate: Boolean,
    reduceMotion: Boolean,
    onSwatch: (Swatch) -> Unit,
    onFollow: () -> Unit,
    onColumns: () -> Unit,
    onHero: () -> Unit,
    onMotion: () -> Unit,
    onFull: () -> Unit,
    showcase: Boolean = false,
) {
    item {
        Row(
            Modifier.widthIn(max = 534.dp).fillMaxWidth().padding(vertical = 8.dp).focusGroup(),
            horizontalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Swatch.entries.forEach { tile ->
                val interaction = remember { MutableInteractionSource() }
                val focused by interaction.collectIsFocusedAsState()
                val chosen = tile == swatch
                val scale by animateFloatAsState(if (focused && !reduceMotion) 1.04f else 1f, label = "swatch")
                Column(
                    modifier = (if (tile == Swatch.NIGHT) back else Modifier)
                        .weight(1f)
                        .semantics { selected = chosen }
                        .clickable(interaction, indication = null, role = Role.RadioButton) { onSwatch(tile) },
                    horizontalAlignment = Alignment.CenterHorizontally,
                    verticalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Box(
                        Modifier
                            .fillMaxWidth()
                            .height(64.dp)
                            .scale(scale)
                            .tvFocusGapRing(focused, 14.dp)
                            .background(tile.background, RoundedCornerShape(14.dp))
                            .padding(8.dp),
                    ) {
                        Box(Modifier.align(Alignment.BottomStart).size(18.dp).background(tile.accent, CircleShape))
                        if (chosen && !showcase) {
                            Icon(
                                MaterialSymbols.Rounded.Check,
                                null,
                                Modifier.align(Alignment.TopEnd).size(18.dp),
                                tint = Color.White,
                            )
                        }
                    }
                    Text(
                        stringResource(tile.label),
                        style = TvType.Caption,
                        color = if (chosen) TvPalette.TextPrimary else TvPalette.TextSecondary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_accent_mode),
            subtitle = stringResource(MR.strings.tvui_settings_accent_mode_desc),
            checked = followsMode,
            modifier = back.switchState(followsMode),
            onClick = onFollow,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_poster_size),
            subtitle = stringResource(MR.strings.tvui_settings_poster_size_desc),
            trailingText = when (columns) {
                8 -> stringResource(MR.strings.tvui_library_grid_small)
                7, 0 -> stringResource(MR.strings.tvui_library_grid_medium)
                5 -> stringResource(MR.strings.tvui_library_grid_large)
                else -> columns.toString()
            },
            modifier = back,
            onClick = onColumns,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_hero_home),
            subtitle = stringResource(MR.strings.tvui_settings_hero_home_desc),
            trailingText = stringResource(
                if (heroAutoRotate) MR.strings.tvui_settings_hero_rotate else MR.strings.tvui_settings_hero_still,
            ),
            modifier = back,
            onClick = onHero,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_reduce_motion),
            subtitle = stringResource(MR.strings.tvui_settings_reduce_motion_desc),
            checked = reduceMotion,
            modifier = back.switchState(reduceMotion),
            onClick = onMotion,
        )
    }
    fullSettings(back, onFull)
}

private data class SourceSummary(val repositories: List<String>, val addons: List<String>, val hidden: Int)

private fun LazyListScope.sourceCards(
    back: Modifier,
    sources: SourceSummary,
    onSources: () -> Unit,
    onHidden: () -> Unit,
    showcase: Boolean = false,
) {
    items(sources.repositories.size) { index ->
        TvSettingCard(
            title = sources.repositories[index],
            subtitle = stringResource(MR.strings.manage_kind_apk_repo),
            leadingIcon = MaterialSymbols.RoundedFilled.Extension,
            leadingIconContainer = if (index % 2 == 0) TvModeAccents.Anime else TvModeAccents.Movies,
            modifier = back,
            onClick = onSources,
        )
    }
    items(sources.addons) { name ->
        TvSettingCard(
            title = name,
            subtitle = stringResource(MR.strings.manage_kind_addon),
            leadingIcon = MaterialSymbols.RoundedFilled.Extension,
            trailingText = stringResource(MR.strings.ext_installed),
            trailingTextColor = TvPalette.Success,
            modifier = back,
            onClick = onSources,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_add_repo),
            subtitle = stringResource(MR.strings.tvui_settings_add_repo_desc),
            leadingIcon = MaterialSymbols.Rounded.Add,
            modifier = back,
            onClick = onSources,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_hidden_sources),
            subtitle = stringResource(MR.strings.tvui_settings_hidden_sources_count, sources.hidden),
            leadingIcon = MaterialSymbols.RoundedFilled.VisibilityOff,
            trailingText = stringResource(MR.strings.media_display_show),
            modifier = back,
            onClick = onHidden,
        )
    }
}

private fun LazyListScope.backupCards(
    back: Modifier,
    status: @Composable () -> String,
    onLink: () -> Unit,
    onSync: () -> Unit,
    onBackup: () -> Unit,
    onRestore: () -> Unit,
    showcase: Boolean = false,
) {
    item {
        val interaction = remember { MutableInteractionSource() }
        val focused by interaction.collectIsFocusedAsState()
        Row(
            modifier = back
                .fillMaxWidth()
                .tvFocusGapRing(focused, 20.dp)
                .background(
                    Brush.linearGradient(listOf(Color(0xFF2B234F), TvPalette.Panel)),
                    RoundedCornerShape(20.dp),
                )
                .clickable(interaction, indication = null, role = Role.Button, onClick = onLink)
                .padding(24.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(24.dp),
        ) {
            TransferIcon()
            Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    stringResource(MR.strings.tvui_settings_link_phone),
                    style = TvType.RowHeader,
                    color = TvPalette.TextPrimary,
                )
                Text(
                    stringResource(
                        if (showcase) MR.strings.tvui_settings_link_phone_desc else MR.strings.transfer_receive_summary,
                    ),
                    style = TvType.Body,
                    color = Color(0xFFCAC8D1),
                )
            }
        }
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_sync),
            subtitle = stringResource(MR.strings.tvui_settings_sync_desc),
            leadingIcon = MaterialSymbols.Rounded.Sync,
            leadingIconContainer = TvModeAccents.Manga,
            trailingText = status(),
            trailingTextColor = if (showcase) TvPalette.Success else tvSettingValueColor(),
            modifier = back,
            onClick = onSync,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_backup_now),
            subtitle = stringResource(MR.strings.tvui_settings_backup_now_desc),
            leadingIcon = MaterialSymbols.Rounded.Download,
            modifier = back,
            onClick = onBackup,
        )
    }
    item {
        TvSettingCard(
            title = stringResource(MR.strings.tvui_settings_restore),
            subtitle = stringResource(MR.strings.tvui_settings_restore_desc),
            leadingIcon = MaterialSymbols.Rounded.Replay,
            modifier = back,
            onClick = onRestore,
        )
    }
}

// Only ReceiveFromPhoneScreen should start a one-time transfer session and display a scannable code.
@Composable
private fun TransferIcon() {
    Canvas(Modifier.size(120.dp).background(Color.White, RoundedCornerShape(14.dp)).padding(14.dp)) {
        val unit = size.width / 11
        fun square(x: Int, y: Int, side: Int, color: Color = TvPalette.Ground) {
            drawRect(color, Offset(x * unit, y * unit), Size(side * unit, side * unit))
        }
        for ((x, y) in listOf(0 to 0, 6 to 0, 0 to 6)) {
            square(x, y, 5)
            square(x + 1, y + 1, 3, Color.White)
            square(x + 2, y + 2, 1)
        }
        square(6, 6, 2)
        square(9, 6, 2)
        square(8, 8, 1)
        square(6, 9, 2)
        square(9, 9, 2)
    }
}

@Composable
internal fun TvSettingsShowcase(section: TvSettingsSection, modifier: Modifier = Modifier) {
    val repositories = listOf(
        stringResource(MR.strings.manage_group_apk_repos),
        stringResource(MR.strings.manage_group_media_repos),
    )
    val addons = listOf(stringResource(MR.strings.media_source_kind_cloudstream))
    SettingsLayout(section, onSection = {}, background = TvPalette.Ground, modifier = modifier) { back ->
        when (section) {
            TvSettingsSection.MODES -> modeCards(
                back = back,
                visible = setOf(MediaMode.ANIME, MediaMode.MOVIES_TV),
                current = null,
                onToggle = {},
                onCycle = {},
            )
            TvSettingsSection.APPEARANCE -> appearanceCards(
                back = back,
                swatch = Swatch.NIGHT,
                followsMode = true,
                columns = 7,
                heroAutoRotate = true,
                reduceMotion = false,
                onSwatch = {},
                onFollow = {},
                onColumns = {},
                onHero = {},
                onMotion = {},
                onFull = {},
                showcase = true,
            )
            TvSettingsSection.SOURCES -> sourceCards(
                back = back,
                sources = SourceSummary(repositories, addons, hidden = 2),
                onSources = {},
                onHidden = {},
                showcase = true,
            )
            TvSettingsSection.BACKUP_SYNC -> backupCards(
                back = back,
                status = { stringResource(MR.strings.tvui_rail_synced) },
                onLink = {},
                onSync = {},
                onBackup = {},
                onRestore = {},
                showcase = true,
            )
            else -> fullSettings(back) {}
        }
    }
}
