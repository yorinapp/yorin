package mihon.feature.tv

import androidx.activity.compose.BackHandler
import androidx.compose.animation.animateColorAsState
import androidx.compose.animation.core.animateDpAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.saveable.rememberSaveableStateHolder
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusDirection
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.focus.focusRestorer
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalFocusManager
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.tv.material3.Icon
import androidx.tv.material3.Text
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.channels.ReceiveChannel
import mihon.app.di.appGraph
import mihon.feature.account.AccountSettingsScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.search.SearchScope
import mihon.feature.media.ui.search.SearchScopes
import mihon.feature.transfer.TransferFirstRunPrompt
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.CollectionsBookmark
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Explore
import mihon.icons.materialsymbols.rounded.History
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.Movie
import mihon.icons.materialsymbols.rounded.Person
import mihon.icons.materialsymbols.rounded.Search
import mihon.icons.materialsymbols.rounded.Settings
import mihon.icons.materialsymbols.rounded.SmartDisplay
import tachiyomi.core.common.preference.AndroidPreferenceStore
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.collectAsState
import yorin.designsystem.theme.YorinFocusTokens
import yorin.shell.tv.TvRailContentStart
import yorin.shell.tv.TvUtilityHostScreen

/** The app on a TV: a slim floating icon rail that expands on Left beside full-bleed 10-foot screens. */
object TvRootScreen : Screen() {

    private val linkEvent = Channel<TvLink>()

    /** Shows [section], for a link into the app (a notification, a shortcut). */
    suspend fun open(section: TvSection) {
        linkEvent.send(TvLink(section))
    }

    /** Opens Search on [query] in [scope], or in the app's mode's scope when it is null. */
    suspend fun search(query: String, scope: SearchScope?) {
        linkEvent.send(TvLink(TvSection.SEARCH, query, scope))
    }

    @Composable
    override fun Content() {
        val context = LocalContext.current
        val graph = context.appGraph
        val mediaPrefs = graph.mediaPreferences
        val basePrefs = graph.basePreferences
        val onboarded by basePrefs.shownOnboardingFlow.collectAsState()
        val hidden by mediaPrefs.hiddenModes.collectAsState()
        val mediaEnabled by mediaPrefs.enabled.collectAsState()
        val novelsEnabled by mediaPrefs.novelsEnabled.collectAsState()
        val storedMode by mediaPrefs.mode.collectAsState()
        val activeMode = MediaModes.effective(mediaEnabled, storedMode, hidden, novelsEnabled)

        val prefStore = remember(context) { AndroidPreferenceStore(context) }
        val followMode by remember(prefStore) {
            prefStore.getBoolean("tv_accent_follows_mode", true)
        }.collectAsState()
        val reduceMotion by remember(prefStore) {
            prefStore.getBoolean("tv_reduce_motion", false)
        }.collectAsState()
        val accent = if (followMode) TvModeAccents.forMode(activeMode) else TvModeAccents.Anime

        TvTheme(accent = accent, reduceMotion = reduceMotion) {
            if (!onboarded) {
                TvOnboardingScreen(
                    onComplete = { basePrefs.shownOnboardingFlow.set(true) },
                )
            } else {
                TvShell(
                    links = linkEvent,
                    activeMode = activeMode,
                    enabledModes = MediaModes.on(MediaModes.Flags(hidden, mediaEnabled, novelsEnabled)).toList(),
                    onModeChange = { next -> mediaPrefs.mode.set(next) },
                )
                TransferFirstRunPrompt()
            }
        }
    }
}

private class TvLink(val section: TvSection, val query: String? = null, val scope: SearchScope? = null)

enum class TvSection(
    val label: StringResource,
    val icon: ImageVector,
    val mode: MediaMode? = null,
    val accent: Color? = null,
    val inRail: Boolean = true,
) {
    SEARCH(MR.strings.action_search, MaterialSymbols.Rounded.Search),
    HOME(MR.strings.tvui_home, MaterialSymbols.Rounded.SmartDisplay),
    LIBRARY(MR.strings.label_library, MaterialSymbols.Rounded.CollectionsBookmark),
    BROWSE(MR.strings.tvui_rail_browse, MaterialSymbols.Rounded.Explore),
    HISTORY(MR.strings.tvui_rail_history, MaterialSymbols.Rounded.History),
    DOWNLOADS(MR.strings.tvui_rail_downloads, MaterialSymbols.Rounded.Download),
    SETTINGS(MR.strings.label_settings, MaterialSymbols.Rounded.Settings),

    // Deep-link aliases kept for launcher/shortcut compatibility; route into active mode + Home/Browse.
    ANIME(MR.strings.media_mode_anime, MaterialSymbols.Rounded.SmartDisplay, MediaMode.ANIME, TvAccents.Anime, false),
    MOVIES(MR.strings.media_mode_movies_tv, MaterialSymbols.Rounded.Movie, MediaMode.MOVIES_TV, TvAccents.Shows, false),
    MANGA(MR.strings.media_mode_manga, MaterialSymbols.Rounded.Book, MediaMode.MANGA, TvAccents.Manga, false),
    SOURCES(MR.strings.pref_media_sources, MaterialSymbols.Rounded.Hub, inRail = false),
}

internal val TvRailSections = TvSection.entries.filter { it.inRail }

@Composable
private fun TvShell(
    links: ReceiveChannel<TvLink>,
    activeMode: MediaMode,
    enabledModes: List<MediaMode>,
    onModeChange: (MediaMode) -> Unit,
) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val account = context.appGraph.yorinAccount
    val accountState by account.state.collectAsStateWithLifecycle()

    var section by rememberSaveable { mutableStateOf(TvSection.HOME) }
    var reselected by remember { mutableIntStateOf(0) }
    var searchScope by rememberSaveable { mutableStateOf(SearchScopes.default(activeMode)) }
    var searchQuery by rememberSaveable { mutableStateOf<String?>(null) }
    var searchLinks by rememberSaveable { mutableIntStateOf(0) }
    val pages = rememberSaveableStateHolder()

    val requesters = remember { TvRailSections.associateWith { FocusRequester() } }
    val content = remember { FocusRequester() }
    val focusManager = LocalFocusManager.current
    var menuFocused by remember { mutableStateOf(false) }

    // A held Left stops at the page's edge; a fresh Left press expands the rail, matching Apple TV / Google TV.
    var held by remember { mutableStateOf(false) }
    val toMenu: () -> Unit = {
        if (!held) {
            runCatching { requesters.getValue(section).requestFocus() }
        }
    }

    // Back walks out cleanly: from content to the rail, from the rail to Home, from Home's rail out of the app.
    BackHandler(enabled = !menuFocused) { toMenu() }
    BackHandler(enabled = menuFocused && section != TvSection.HOME) { section = TvSection.HOME }

    LaunchedEffect(section, reselected, activeMode) {
        if (reselected == 0 && section == TvSection.HOME && !menuFocused) return@LaunchedEffect
        withFrameNanos {}
        if (!menuFocused) runCatching { content.requestFocus() }
    }

    val currentMode by rememberUpdatedState(activeMode)
    val availableModes by rememberUpdatedState(enabledModes)
    LaunchedEffect(links) {
        for (link in links) {
            val mappedSection = when (link.section) {
                TvSection.ANIME -> {
                    if (MediaMode.ANIME in availableModes) onModeChange(MediaMode.ANIME)
                    TvSection.HOME
                }
                TvSection.MOVIES -> {
                    if (MediaMode.MOVIES_TV in availableModes) onModeChange(MediaMode.MOVIES_TV)
                    TvSection.HOME
                }
                TvSection.MANGA -> {
                    if (MediaMode.MANGA in availableModes) onModeChange(MediaMode.MANGA)
                    TvSection.HOME
                }
                TvSection.SOURCES -> TvSection.BROWSE
                else -> link.section
            }
            if (link.query != null) {
                searchScope = link.scope ?: SearchScopes.default(currentMode)
                searchQuery = link.query
                searchLinks++
            }
            if (section == mappedSection) reselected++ else section = mappedSection
        }
    }

    val showProfile = account.available
    val profileSubtitle = if (accountState.signedIn) {
        stringResource(MR.strings.tvui_rail_synced)
    } else {
        stringResource(MR.strings.tvui_rail_not_signed_in)
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(TvPalette.Ground)
            .tvKeepFocus(content, requesters.getValue(section))
            .onPreviewKeyEvent {
                held = it.nativeKeyEvent.repeatCount > 0
                false
            },
    ) {
        CompositionLocalProvider(LocalTvContentStart provides TvRailContentStart, LocalTvToMenu provides toMenu) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(TvPalette.Ground)
                    .onKeyEvent { event ->
                        if (event.key != Key.DirectionLeft || event.type != KeyEventType.KeyDown) {
                            return@onKeyEvent false
                        }
                        if (!focusManager.moveFocus(FocusDirection.Left) || menuFocused) toMenu()
                        true
                    }
                    .focusRequester(content)
                    .focusRestorer()
                    .focusGroup(),
            ) {
                pages.SaveableStateProvider("${section.name}:${activeMode.name}") {
                    when (section) {
                        TvSection.HOME -> TvModeHomePage(activeMode)
                        TvSection.SEARCH -> key(searchLinks) { TvSearchPage(searchScope, searchQuery) }
                        TvSection.LIBRARY -> TvLibraryPage(activeMode)
                        TvSection.BROWSE -> TvBrowsePage(activeMode)
                        TvSection.HISTORY -> TvHistoryPage(activeMode)
                        TvSection.DOWNLOADS -> TvDownloadsPage()
                        TvSection.SETTINGS -> TvSettingsPage()
                        else -> TvModeHomePage(activeMode)
                    }
                }
            }
        }

        if (menuFocused) {
            Box(
                Modifier
                    .fillMaxSize()
                    .background(
                        Brush.horizontalGradient(
                            0f to TvPalette.Ground.copy(alpha = 0.96f),
                            0.38f to TvPalette.Ground.copy(alpha = 0.88f),
                            1f to TvPalette.Ground.copy(alpha = 0.68f),
                        ),
                    ),
            ) {
                Text(
                    text = stringResource(MR.strings.tvui_rail_hint),
                    style = TvType.Caption,
                    color = TvPalette.TextSecondary,
                    modifier = Modifier
                        .align(Alignment.BottomEnd)
                        .padding(end = YorinFocusTokens.SafeHorizontal, bottom = YorinFocusTokens.SafeVertical),
                )
            }
        }

        TvNavigationRail(
            expanded = menuFocused,
            activeMode = activeMode,
            enabledModes = enabledModes,
            selectedSection = section,
            newLibraryCount = 0,
            showProfile = showProfile,
            profileSubtitle = profileSubtitle,
            requesters = requesters,
            onModeChange = { next ->
                onModeChange(next)
                searchScope = SearchScopes.default(next)
            },
            onSelectSection = { target ->
                if (target == TvSection.SEARCH && section != target) {
                    searchScope = SearchScopes.default(activeMode)
                }
                if (section == target) reselected++ else section = target
                runCatching { content.requestFocus() }
            },
            onOpenProfile = {
                navigator.push(TvUtilityHostScreen(AccountSettingsScreen))
            },
            onFocusChanged = { menuFocused = it },
            onCloseToContent = { runCatching { content.requestFocus() } },
            held = { held },
        )
    }
}

@Composable
private fun TvNavigationRail(
    expanded: Boolean,
    activeMode: MediaMode,
    enabledModes: List<MediaMode>,
    selectedSection: TvSection,
    newLibraryCount: Int,
    showProfile: Boolean,
    profileSubtitle: String,
    requesters: Map<TvSection, FocusRequester>,
    onModeChange: (MediaMode) -> Unit,
    onSelectSection: (TvSection) -> Unit,
    onOpenProfile: () -> Unit,
    onFocusChanged: (Boolean) -> Unit,
    onCloseToContent: () -> Unit,
    held: () -> Boolean,
) {
    val accent = LocalTvAccent.current
    val railWidth by animateDpAsState(
        targetValue = if (expanded) 308.dp else 76.dp,
        animationSpec = tween(160),
        label = "tvRailWidth",
    )
    Column(
        modifier = Modifier
            .width(railWidth)
            .fillMaxHeight()
            .background(
                if (expanded) {
                    Brush.horizontalGradient(
                        0f to TvPalette.Ground.copy(alpha = 0.98f),
                        0.88f to TvPalette.SidePanel.copy(alpha = 0.96f),
                        1f to TvPalette.SidePanel.copy(alpha = 0.85f),
                    )
                } else {
                    Brush.horizontalGradient(
                        0f to TvPalette.Ground.copy(alpha = 0.92f),
                        0.72f to TvPalette.Ground.copy(alpha = 0.70f),
                        1f to Color.Transparent,
                    )
                },
            )
            .padding(
                start = if (expanded) 24.dp else 18.dp,
                end = if (expanded) 20.dp else 12.dp,
                top = YorinFocusTokens.SafeVertical,
                bottom = YorinFocusTokens.SafeVertical,
            )
            .onFocusChanged { onFocusChanged(it.hasFocus) }
            .onPreviewKeyEvent { event ->
                if (event.key != Key.DirectionRight) return@onPreviewKeyEvent false
                if (event.type == KeyEventType.KeyDown) onCloseToContent()
                true
            }
            .focusProperties {
                onEnter = { if (held() && requestedFocusDirection != FocusDirection.Enter) cancelFocusChange() }
            }
            .focusGroup()
            .focusRestorer(requesters.getValue(selectedSection)),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
            modifier = Modifier.padding(bottom = if (expanded) 14.dp else 20.dp),
        ) {
            TvYorinBadge(accent = accent, size = 40.dp)
            if (expanded) {
                Text(
                    text = stringResource(MR.strings.tvui_brand_yorin),
                    style = TvType.RowHeader.copy(fontSize = 22.sp, fontWeight = FontWeight.ExtraBold),
                    color = TvPalette.TextPrimary,
                    maxLines = 1,
                )
            }
        }

        if (expanded && enabledModes.size > 1) {
            Text(
                text = stringResource(MR.strings.tvui_rail_watching),
                style = TvType.Caption,
                color = TvPalette.TextMuted,
                modifier = Modifier.padding(start = 6.dp, bottom = 4.dp),
            )
            Row(
                horizontalArrangement = Arrangement.spacedBy(8.dp),
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(bottom = 12.dp)
                    .focusGroup(),
            ) {
                enabledModes.take(3).forEach { mode ->
                    TvRailModeChip(
                        mode = mode,
                        selected = mode == activeMode,
                        onClick = { onModeChange(mode) },
                    )
                }
            }
        }

        Column(
            modifier = Modifier.weight(1f),
            verticalArrangement = Arrangement.spacedBy(if (expanded) 6.dp else 10.dp),
        ) {
            TvRailSections.forEach { item ->
                val badge = if (item == TvSection.LIBRARY && newLibraryCount > 0) {
                    stringResource(MR.strings.tvui_rail_new_count, newLibraryCount)
                } else {
                    null
                }
                TvRailItem(
                    section = item,
                    expanded = expanded,
                    selected = item == selectedSection,
                    badge = badge,
                    accent = accent,
                    modifier = Modifier.focusRequester(requesters.getValue(item)),
                    onClick = { onSelectSection(item) },
                )
            }
        }

        if (expanded && showProfile) {
            TvRailProfileCard(subtitle = profileSubtitle, onClick = onOpenProfile)
        }
    }
}

@Composable
private fun TvRailModeChip(
    mode: MediaMode,
    selected: Boolean,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val modeAccent = TvModeAccents.forMode(mode)
    val bg = when {
        selected -> modeAccent
        focused -> TvPalette.FocusWhite
        else -> TvPalette.Panel
    }
    val fg = when {
        selected -> if (modeAccent.luminance() > 0.58f) TvPalette.FocusDarkText else TvPalette.FocusWhite
        focused -> TvPalette.FocusDarkText
        else -> TvPalette.TextSecondary
    }
    val label = stringResource(mode.tvRailLabel)
    Box(
        modifier = Modifier
            .tvFocusGapRing(focused = focused, cornerRadius = 999.dp, gap = 2.5.dp, ringWidth = 2.dp)
            .clip(RoundedCornerShape(999.dp))
            .background(bg)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp),
    ) {
        Text(
            text = label,
            style = TvType.Caption.copy(fontWeight = FontWeight.Bold),
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun TvRailItem(
    section: TvSection,
    expanded: Boolean,
    selected: Boolean,
    badge: String?,
    accent: Color,
    modifier: Modifier = Modifier,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val bg by animateColorAsState(
        targetValue = when {
            focused -> TvPalette.FocusWhite
            selected -> TvPalette.CardElevated
            else -> Color.Transparent
        },
        animationSpec = tween(120),
        label = "railItemBg",
    )
    val fg by animateColorAsState(
        targetValue = when {
            focused -> TvPalette.FocusDarkText
            selected -> TvPalette.TextPrimary
            else -> TvPalette.TextSecondary
        },
        animationSpec = tween(120),
        label = "railItemFg",
    )
    if (!expanded) {
        Box(
            modifier = modifier
                .size(42.dp)
                .clip(CircleShape)
                .background(bg, CircleShape)
                .clickable(interactionSource = interaction, indication = null, role = Role.Tab, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                imageVector = section.icon,
                contentDescription = stringResource(section.label),
                tint = fg,
                modifier = Modifier.size(22.dp),
            )
        }
        return
    }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .height(46.dp)
            .clip(RoundedCornerShape(999.dp))
            .background(bg, RoundedCornerShape(999.dp))
            .clickable(interactionSource = interaction, indication = null, role = Role.Tab, onClick = onClick)
            .padding(horizontal = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(imageVector = section.icon, contentDescription = null, tint = fg, modifier = Modifier.size(21.dp))
        Text(
            text = stringResource(section.label),
            style = TvType.Label,
            color = fg,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f),
        )
        if (badge != null) {
            Text(
                text = badge,
                style = TvType.Caption.copy(fontSize = 12.sp, fontWeight = FontWeight.Bold),
                color = if (focused) TvPalette.FocusWhite else accent,
                maxLines = 1,
                modifier = Modifier
                    .clip(RoundedCornerShape(999.dp))
                    .background(if (focused) TvPalette.Ground else accent.copy(alpha = 0.16f))
                    .padding(horizontal = 8.dp, vertical = 3.dp),
            )
        }
    }
}

@Composable
private fun TvRailProfileCard(
    subtitle: String,
    onClick: () -> Unit,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val shape = RoundedCornerShape(14.dp)
    val bg = if (focused) TvPalette.FocusWhite else TvPalette.Panel
    val fg = if (focused) TvPalette.FocusDarkText else TvPalette.TextPrimary
    val sub = if (focused) TvPalette.FocusDarkSecondary else TvPalette.TextSecondary
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .clip(shape)
            .background(bg, shape)
            .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Box(
            Modifier
                .size(36.dp)
                .clip(CircleShape)
                .background(if (focused) TvPalette.Ground.copy(alpha = 0.12f) else TvPalette.CardElevated),
            contentAlignment = Alignment.Center,
        ) {
            Icon(MaterialSymbols.Rounded.Person, contentDescription = null, tint = fg, modifier = Modifier.size(20.dp))
        }
        Column(Modifier.weight(1f)) {
            Text(
                text = stringResource(MR.strings.tvui_rail_profile),
                style = TvType.Label,
                color = fg,
                maxLines = 1,
            )
            Text(
                text = subtitle,
                style = TvType.Caption.copy(fontSize = 12.5.sp),
                color = sub,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
    }
}

@Composable
internal fun TvYorinBadge(
    accent: Color,
    size: androidx.compose.ui.unit.Dp = 40.dp,
    modifier: Modifier = Modifier,
) {
    Box(
        modifier = modifier
            .size(size)
            .clip(CircleShape)
            .background(accent),
        contentAlignment = Alignment.Center,
    ) {
        val glyphColor = if (accent.luminance() > 0.6f) TvPalette.FocusDarkText else TvPalette.FocusWhite
        Canvas(Modifier.size(size * 0.52f)) {
            val stroke = Stroke(width = size.toPx() * 0.065f, cap = StrokeCap.Round)
            drawCircle(color = glyphColor, radius = this.size.minDimension * 0.42f, style = stroke)
            val cx = this.size.width * 0.5f
            val cy = this.size.height * 0.5f
            drawLine(
                color = glyphColor,
                start = Offset(cx - this.size.width * 0.14f, cy - this.size.height * 0.16f),
                end = Offset(cx + this.size.width * 0.18f, cy),
                strokeWidth = stroke.width,
                cap = StrokeCap.Round,
            )
            drawLine(
                color = glyphColor,
                start = Offset(cx + this.size.width * 0.18f, cy),
                end = Offset(cx - this.size.width * 0.14f, cy + this.size.height * 0.16f),
                strokeWidth = stroke.width,
                cap = StrokeCap.Round,
            )
        }
    }
}

private val MediaMode.tvRailLabel: StringResource
    get() = when (this) {
        MediaMode.ANIME -> MR.strings.media_mode_anime
        MediaMode.MOVIES_TV -> MR.strings.media_mode_movies_tv
        MediaMode.MANGA -> MR.strings.media_mode_manga
        MediaMode.NOVELS -> MR.strings.media_mode_novels
    }

/** Stateless TV shell rail showcase used by Roborazzi goldens for Home, Menu open, Movies & TV, and Manga Home. */
@Composable
internal fun TvNavigationRailShowcase(
    expanded: Boolean,
    activeMode: MediaMode,
    selectedSection: TvSection,
    newLibraryCount: Int = 3,
    profileSubtitle: String = "",
    content: @Composable () -> Unit,
) {
    val requesters = remember { TvRailSections.associateWith { FocusRequester() } }
    val accent = TvModeAccents.forMode(activeMode)
    TvTheme(accent = accent) {
        Box(Modifier.fillMaxSize().background(TvPalette.Ground)) {
            CompositionLocalProvider(LocalTvContentStart provides TvRailContentStart) {
                content()
            }
            if (expanded) {
                Box(
                    Modifier
                        .fillMaxSize()
                        .background(
                            Brush.horizontalGradient(
                                0f to TvPalette.Ground.copy(alpha = 0.95f),
                                0.38f to TvPalette.Ground.copy(alpha = 0.86f),
                                1f to TvPalette.Ground.copy(alpha = 0.65f),
                            ),
                        ),
                ) {
                    Text(
                        text = stringResource(MR.strings.tvui_rail_hint),
                        style = TvType.Caption,
                        color = TvPalette.TextSecondary,
                        modifier = Modifier
                            .align(Alignment.BottomEnd)
                            .padding(end = YorinFocusTokens.SafeHorizontal, bottom = YorinFocusTokens.SafeVertical),
                    )
                }
            }
            TvNavigationRail(
                expanded = expanded,
                activeMode = activeMode,
                enabledModes = listOf(MediaMode.ANIME, MediaMode.MOVIES_TV, MediaMode.MANGA),
                selectedSection = selectedSection,
                newLibraryCount = newLibraryCount,
                showProfile = true,
                profileSubtitle = profileSubtitle.ifBlank { stringResource(MR.strings.tvui_rail_synced) },
                requesters = requesters,
                onModeChange = {},
                onSelectSection = {},
                onOpenProfile = {},
                onFocusChanged = {},
                onCloseToContent = {},
                held = { false },
            )
            if (expanded) {
                LaunchedEffect(selectedSection) {
                    withFrameNanos {}
                    runCatching { requesters.getValue(selectedSection).requestFocus() }
                }
            }
        }
    }
}
