package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.scrollBy
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.RoundedCornerShape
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
import androidx.compose.ui.draw.drawBehind
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.lerp
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.tv.material3.Icon
import androidx.tv.material3.ListItem
import androidx.tv.material3.ListItemDefaults
import androidx.tv.material3.LocalContentColor
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import eu.kanade.tachiyomi.ui.player.SourceChoice
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.feature.media.core.LaneState
import mihon.feature.media.core.MediaStream
import mihon.feature.media.core.StreamKind
import mihon.feature.media.core.StreamLane
import mihon.feature.media.core.StreamOffer
import mihon.feature.media.switcher.SourceLabel
import mihon.feature.media.switcher.WatchChoice
import mihon.feature.media.torrent.TorrentGate
import mihon.feature.media.torrent.TorrentPickerRows
import mihon.feature.media.ui.detail.PickerSource
import mihon.feature.media.ui.detail.StreamFilterChips
import mihon.feature.media.ui.detail.StreamGroups
import mihon.feature.media.ui.detail.StreamPicker
import mihon.feature.media.ui.detail.StreamRowText
import mihon.feature.media.ui.detail.bestOf
import mihon.feature.media.ui.detail.hiddenTorrentsText
import mihon.feature.media.ui.detail.rememberAddonLogos
import mihon.feature.media.ui.detail.rememberLiveLookup
import mihon.feature.media.ui.detail.rememberStreamPickerState
import mihon.feature.media.ui.detail.stillSearchingText
import mihon.feature.media.ui.detail.streamPickerItems
import mihon.feature.media.ui.detail.unanswered
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.OpenInNew
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.CheckBoxOutlineBlank
import mihon.icons.materialsymbols.rounded.SmartDisplay
import mihon.icons.materialsymbols.roundedfilled.CheckBox
import mihon.icons.materialsymbols.roundedfilled.DisabledByDefault
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFreshPress
import yorin.designsystem.theme.YorinFocusTokens

private val PanelContentPadding = PaddingValues(
    start = 14.dp,
    end = 14.dp,
    top = 16.dp,
    bottom = YorinFocusTokens.SafeVertical + 16.dp,
)

/**
 * The source picker on TV: a full-height panel on the right listing every stream, add-on by add-on (logo, name,
 * qualities) in the order the phone sheet ranks them, each row with its chips, facts and release name, big enough
 * to read from the couch; outside links follow.
 */
@Composable
fun TvSourcesPicker(
    episodeTitle: String,
    lanes: suspend () -> List<StreamLane>,
    torrentGate: TorrentGate,
    onDismissRequest: () -> Unit,
    onPick: (MediaStream) -> Unit,
    anime: Boolean = false,
    kind: StreamKind? = null,
    /** Play asks where to watch: "Continue with [continueSource]" and "Play best match" lead, focus on the latter. */
    onPlayBest: (() -> Unit)? = null,
    continueSource: String? = null,
    /** Why Play opened it instead of playing from the last source (`PlayPress.Note`). */
    note: String? = null,
    /** The title's switchable sources, to name a group's source and kind. */
    choices: List<WatchChoice> = emptyList(),
) {
    val context = LocalContext.current
    val picker = rememberStreamPickerState()
    val lookup = rememberLiveLookup(lanes)
    val live = lookup.live
    val offer = live?.offer
    val error = lookup.error
    val first = remember { FocusRequester() }
    val torrents = TorrentPickerRows.of(offer ?: StreamOffer.EMPTY, torrentGate)
    // Listed torrents join their add-on's group, after its web and TorBox streams (as on the phone and iOS).
    val list = remember(offer, torrents.listed) {
        offer?.let { o ->
            StreamGroups.group(o.streams + torrents.listed) { context.stringResource(MR.strings.media_server_n, it) }
        }
    }
    val links = offer?.links.orEmpty()
    val logos = rememberAddonLogos()
    val facets = remember(list) { StreamPicker.facets(list.orEmpty().flatMap { it.streams }, anime) }
    val best = list?.let { bestOf(it, picker, kind) }
    val hiddenTorrents = hiddenTorrentsText(torrents)
    val stillSearching = stillSearchingText(live)
    // Focus goes to the first stream once: later answers must not pull it back while the viewer moves.
    var focused by remember { mutableStateOf(false) }
    LaunchedEffect(list, links) {
        if (focused || (onPlayBest == null && list.isNullOrEmpty() && links.isEmpty())) return@LaunchedEffect
        withFrameNanos {}
        focused = runCatching { first.requestFocus() }.getOrDefault(false)
    }

    TvPickerPanelFrame(onDismissRequest) {
        Text(
            stringResource(MR.strings.media_where_to_watch, episodeTitle),
            style = MaterialTheme.typography.headlineSmall,
            maxLines = 2,
        )
        if (note != null) {
            Text(
                note,
                style = MaterialTheme.typography.bodyLarge,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 8.dp),
            )
        }
        if (onPlayBest != null) {
            val resume = list?.let { groups ->
                StreamPicker.continueWith(groups.flatMap { it.streams }, continueSource, kind)
            }
            Column(
                Modifier.focusGroup().padding(start = 14.dp, end = 14.dp, top = 16.dp),
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                if (resume != null && continueSource != null) {
                    SourceRow(
                        title = stringResource(MR.strings.stream_picker_continue_with, continueSource),
                        subtitle = StreamGroups.describe(resume),
                        play = true,
                        onClick = { onPick(resume) },
                    )
                }
                SourceRow(
                    title = stringResource(MR.strings.stream_picker_play_best),
                    subtitle = null,
                    play = true,
                    onClick = onPlayBest,
                    modifier = Modifier.focusRequester(first),
                )
            }
        }
        when {
            error != null -> Message(error, MaterialTheme.colorScheme.error)
            live == null || list == null -> Message(stringResource(MR.strings.loading))
            live.complete && list.isEmpty() && links.isEmpty() && live.unanswered().isEmpty() -> Column {
                Message(stringResource(MR.strings.media_no_streams))
                hiddenTorrents?.let { Message(it) }
            }
            else -> LazyColumn(
                modifier = Modifier.focusGroup(),
                contentPadding = PanelContentPadding,
                verticalArrangement = Arrangement.spacedBy(8.dp),
            ) {
                item(key = "chips") {
                    StreamFilterChips(
                        facets,
                        picker,
                        Modifier.padding(top = 4.dp),
                        contentPadding = PaddingValues(horizontal = 12.dp),
                    )
                }
                streamPickerItems(
                    groups = list,
                    state = picker,
                    best = best?.first,
                    bestProvider = best?.second,
                    sidePadding = 12.dp,
                    bestRow = { stream, provider ->
                        Column {
                            Text(
                                stringResource(MR.strings.stream_picker_best_match, provider),
                                style = MaterialTheme.typography.titleSmall,
                                color = MaterialTheme.colorScheme.primary,
                                modifier = Modifier.padding(start = 12.dp, top = 8.dp, bottom = 2.dp),
                            )
                            StreamRow(
                                stream = stream,
                                onClick = { onPick(stream) },
                                modifier = if (onPlayBest == null) {
                                    Modifier.focusRequester(first)
                                } else {
                                    Modifier
                                },
                            )
                        }
                    },
                    header = { server ->
                        ServerHeader(server, PickerSource.of(server.name, choices, logos))
                    },
                    row = { _, stream -> StreamRow(stream = stream, onClick = { onPick(stream) }) },
                    toggle = { label, onClick -> ToggleRow(label, onClick) },
                    note = { text -> Message(text) },
                )
                if (links.isNotEmpty()) {
                    item(key = "links") {
                        Text(
                            stringResource(MR.strings.stremio_links),
                            style = MaterialTheme.typography.titleSmall,
                            color = MaterialTheme.colorScheme.primary,
                            modifier = Modifier.padding(start = 12.dp, top = 14.dp, bottom = 2.dp),
                        )
                    }
                    items(links, key = { "link:${it.url}" }) { link ->
                        val uriHandler = LocalUriHandler.current
                        SourceRow(
                            title = link.title,
                            subtitle = if (link.trailer) {
                                stringResource(MR.strings.stremio_trailer_youtube, link.source)
                            } else {
                                stringResource(MR.strings.stremio_opens_outside, link.source)
                            },
                            play = false,
                            trailer = link.trailer,
                            onClick = { runCatching { uriHandler.openUri(link.url) } },
                            modifier = if (onPlayBest == null && best == null && link === links.first()) {
                                Modifier.focusRequester(first)
                            } else {
                                Modifier
                            },
                        )
                    }
                }
                items(live.unanswered(), key = { "lane:${it.first.key}" }) { (lane, state) ->
                    SourceRow(
                        title = lane.name,
                        subtitle = (state as? LaneState.Failed)?.message
                            ?: stringResource(MR.strings.media_lane_searching),
                        play = false,
                        trailer = false,
                        onClick = { if (state is LaneState.Failed) lookup.retry(lane.key) },
                    )
                }
                stillSearching?.let { text ->
                    item(key = "searching") {
                        Text(
                            text,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(12.dp),
                        )
                    }
                }
                hiddenTorrents?.let { hidden ->
                    item(key = "torrents") {
                        Text(
                            hidden,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(12.dp),
                        )
                    }
                }
            }
        }
    }
}

@Composable
private fun Message(text: String, color: Color = MaterialTheme.colorScheme.onSurfaceVariant) {
    Text(text, style = MaterialTheme.typography.bodyLarge, color = color, modifier = Modifier.padding(top = 24.dp))
}

/** A server's or add-on's header: its logo, name, qualities and stream count. */
@Composable
private fun ServerHeader(server: StreamGroups.Server, source: SourceChoice?) {
    Column(
        Modifier.padding(start = 12.dp, top = 16.dp, bottom = 4.dp),
        verticalArrangement = Arrangement.spacedBy(2.dp),
    ) {
        SourceLabel(
            server.name,
            source?.kind,
            source?.icon,
            textStyle = MaterialTheme.typography.titleMedium,
            color = MaterialTheme.colorScheme.primary,
        )
        Text(
            listOfNotNull(
                server.qualities,
                pluralStringResource(MR.plurals.media_stream_count, server.streams.size, server.streams.size),
            ).joinToString(" · "),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
        )
    }
}

@Composable
private fun StreamRow(stream: MediaStream, onClick: () -> Unit, modifier: Modifier = Modifier) {
    ListItem(
        selected = false,
        onClick = onClick,
        modifier = modifier,
        headlineContent = {
            val color = LocalContentColor.current
            StreamRowText(stream, primary = color, secondary = color.copy(alpha = 0.7f), large = true)
        },
        leadingContent = {
            Icon(MaterialSymbols.RoundedFilled.PlayArrow, contentDescription = null, modifier = Modifier.size(26.dp))
        },
        shape = ListItemDefaults.shape(RoundedCornerShape(12.dp)),
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        colors = ListItemDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    )
}

/** "Show all N" / "Show fewer": a focusable row under a group. */
@Composable
private fun ToggleRow(label: String, onClick: () -> Unit) {
    ListItem(
        selected = false,
        onClick = onClick,
        headlineContent = {
            Text(label, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.primary)
        },
        shape = ListItemDefaults.shape(RoundedCornerShape(12.dp)),
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        colors = ListItemDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    )
}

@Composable
private fun SourceRow(
    title: String,
    subtitle: String?,
    play: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    trailer: Boolean = false,
) {
    ListItem(
        selected = false,
        onClick = onClick,
        modifier = modifier,
        headlineContent = { Text(title, style = MaterialTheme.typography.titleLarge, maxLines = 1) },
        supportingContent = subtitle?.let {
            { Text(it, style = MaterialTheme.typography.bodyLarge, maxLines = 3) }
        },
        leadingContent = {
            Icon(
                when {
                    play -> MaterialSymbols.RoundedFilled.PlayArrow
                    trailer -> MaterialSymbols.Rounded.SmartDisplay
                    else -> MaterialSymbols.AutoMirroredRounded.OpenInNew
                },
                contentDescription = null,
                modifier = Modifier.size(26.dp),
            )
        },
        shape = ListItemDefaults.shape(RoundedCornerShape(12.dp)),
        scale = ListItemDefaults.scale(focusedScale = 1.02f),
        colors = ListItemDefaults.colors(
            focusedContainerColor = MaterialTheme.colorScheme.onSurface,
            focusedContentColor = MaterialTheme.colorScheme.inverseOnSurface,
        ),
    )
}

/** A side panel of choices (where to watch from), the current one ticked; focus starts on it. */
@Composable
fun TvChoicePanel(
    title: String,
    choices: List<Pair<String, String>>,
    current: String?,
    onDismissRequest: () -> Unit,
    sources: Map<String, WatchChoice> = emptyMap(),
    eyebrow: String? = null,
    onPick: (String) -> Unit,
) {
    val focusIndex = choices.indexOfFirst { it.first == current }.coerceAtLeast(0)
    TvSidePanel(
        title = title,
        onDismissRequest = onDismissRequest,
        eyebrow = eyebrow,
        initialFirstVisibleItemIndex = (focusIndex - 3).coerceAtLeast(0),
    ) { first ->
        itemsIndexed(choices, key = { _, choice -> choice.first }) { index, (key, label) ->
            val source = sources[key]
            TvPanelRow(
                label = label,
                selected = key == current,
                onClick = { onPick(key) },
                modifier = if (index == focusIndex) Modifier.focusRequester(first) else Modifier,
                trailing = if (key == current) MaterialSymbols.Rounded.Check else null,
                headline = if (sources.isNotEmpty()) {
                    {
                        SourceLabel(
                            label,
                            source?.kind,
                            source?.icon,
                            textStyle = MaterialTheme.typography.titleLarge,
                            color = LocalContentColor.current,
                        )
                    }
                } else {
                    null
                },
            )
        }
    }
}

/** How a [TvToggle] reads: off, on (included) or, for tri-state filters, excluded. */
enum class TvToggleState { Off, On, Excluded }

internal val TvToggleState.icon: ImageVector
    get() = when (this) {
        TvToggleState.Off -> MaterialSymbols.Rounded.CheckBoxOutlineBlank
        TvToggleState.On -> MaterialSymbols.RoundedFilled.CheckBox
        TvToggleState.Excluded -> MaterialSymbols.RoundedFilled.DisabledByDefault
    }

/** One row of a [TvTogglePanel]; [onClick] advances its state, so the caller decides two- or three-state cycling. */
class TvToggle(
    val key: String,
    val label: String,
    val state: TvToggleState,
    val enabled: Boolean = true,
    val onClick: () -> Unit,
)

/**
 * A side panel of toggles that stays open while they change (filters, categories), with optional [actions] rows
 * below them (apply, reset, sub-panels). Focus starts on the first enabled row.
 */
@Composable
fun TvTogglePanel(
    title: String,
    toggles: List<TvToggle>,
    onDismissRequest: () -> Unit,
    actions: List<Pair<String, () -> Unit>> = emptyList(),
) {
    val firstEnabled = toggles.indexOfFirst { it.enabled }
    TvSidePanel(title = title, onDismissRequest = onDismissRequest) { first ->
        itemsIndexed(toggles, key = { _, it -> it.key }) { index, toggle ->
            TvPanelRow(
                label = toggle.label,
                selected = toggle.state != TvToggleState.Off,
                onClick = toggle.onClick,
                enabled = toggle.enabled,
                modifier = if (index == firstEnabled) Modifier.focusRequester(first) else Modifier,
                trailing = toggle.state.icon,
            )
        }
        itemsIndexed(actions, key = { index, _ -> "action-$index" }) { index, (label, onClick) ->
            TvPanelRow(
                label = label,
                selected = false,
                onClick = onClick,
                modifier = if (firstEnabled == -1 && index == 0) Modifier.focusRequester(first) else Modifier,
            )
        }
    }
}

/** A row of a [TvSidePanel]: dark rounded surface at rest, solid white with dark text when focused. */
@Composable
fun TvPanelRow(
    label: String,
    selected: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    supporting: String? = null,
    leadingIcon: ImageVector? = null,
    trailing: ImageVector? = null,
    trailingText: String? = null,
    badge: String? = null,
    destructive: Boolean = false,
    enabled: Boolean = true,
    compact: Boolean = false,
    headline: (@Composable () -> Unit)? = null,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val accent = LocalTvAccent.current
    val shape = RoundedCornerShape(12.dp)
    val bg = when {
        !enabled -> TvPalette.CardSurface.copy(alpha = 0.45f)
        focused -> TvPalette.FocusWhite
        selected -> TvPalette.CardElevated
        else -> TvPalette.CardSurface
    }
    val fg = when {
        !enabled -> TvPalette.TextMuted
        focused -> TvPalette.FocusDarkText
        destructive -> TvPalette.Danger
        else -> TvPalette.TextPrimary
    }
    val subFg = when {
        !enabled -> TvPalette.TextMuted
        focused -> TvPalette.FocusDarkSecondary
        else -> TvPalette.TextSecondary
    }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = if (compact) 50.dp else 58.dp)
            .focusProperties { canFocus = enabled }
            .clip(shape)
            .background(bg, shape)
            .clickable(
                interactionSource = interaction,
                indication = null,
                enabled = enabled,
                role = Role.Button,
                onClick = onClick,
            )
            .padding(horizontal = 16.dp, vertical = if (compact) 6.dp else 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (leadingIcon != null) {
            Icon(leadingIcon, contentDescription = null, tint = fg, modifier = Modifier.size(22.dp))
        }
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            CompositionLocalProvider(LocalContentColor provides fg) {
                if (headline != null) {
                    headline()
                } else {
                    Text(label, style = TvType.Label, color = fg, maxLines = 1, overflow = TextOverflow.Ellipsis)
                }
            }
            if (supporting != null) {
                Text(
                    text = supporting,
                    style = TvType.Caption,
                    color = subFg,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (badge != null) {
            Text(
                text = badge,
                style = TvType.Caption,
                color = if (focused) TvPalette.FocusWhite else TvPalette.TextPrimary,
                maxLines = 1,
                modifier = Modifier
                    .clip(RoundedCornerShape(8.dp))
                    .background(if (focused) TvPalette.Ground else TvPalette.CardElevated)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        if (trailingText != null) {
            Text(
                text = trailingText,
                style = TvType.Label,
                color = if (focused) TvPalette.FocusDarkText else lerp(accent, TvPalette.FocusWhite, 0.32f),
                maxLines = 1,
            )
        }
        if (trailing != null) {
            Icon(
                imageVector = trailing,
                contentDescription = null,
                tint = if (focused) {
                    TvPalette.FocusDarkText
                } else if (selected) {
                    accent
                } else {
                    TvPalette.TextSecondary
                },
                modifier = Modifier.size(22.dp),
            )
        }
    }
}

/**
 * The TV side panel every picker, filter, episode menu and tracking sheet opens in: slides over the right edge over a
 * dimmed screen, with eyebrow, bold title, optional header chips and pinned footer hint.
 */
@Composable
fun TvSidePanel(
    title: String,
    onDismissRequest: () -> Unit,
    pageWithDpad: Boolean = false,
    eyebrow: String? = null,
    headerExtra: (@Composable () -> Unit)? = null,
    footerContent: (@Composable () -> Unit)? = null,
    footerHint: String? = null,
    initialFirstVisibleItemIndex: Int = 0,
    initialFocusKey: Any? = null,
    content: LazyListScope.(first: FocusRequester) -> Unit,
) {
    TvPickerPanelFrame(onDismissRequest, footerContent = footerContent, footerHint = footerHint) {
        val first = remember(initialFocusKey) { FocusRequester() }
        LaunchedEffect(first) {
            repeat(20) {
                withFrameNanos {}
                if (runCatching { first.requestFocus() }.getOrDefault(false)) return@LaunchedEffect
                delay(50)
            }
        }
        if (eyebrow != null) {
            Text(
                eyebrow,
                style = TvType.Caption,
                color = TvPalette.TextSecondary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Text(
            title,
            style = TvType.PanelTitle,
            color = TvPalette.TextPrimary,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = if (eyebrow != null) 4.dp else 0.dp),
        )
        if (headerExtra != null) {
            Box(Modifier.padding(top = 14.dp)) { headerExtra() }
        }
        val list = rememberLazyListState(initialFirstVisibleItemIndex)
        val navigation = if (pageWithDpad) {
            val scope = rememberCoroutineScope()
            Modifier
                .weight(1f)
                .focusRequester(first)
                .onPreviewKeyEvent { event ->
                    val direction = when (event.key) {
                        Key.DirectionDown -> 1
                        Key.DirectionUp -> -1
                        else -> return@onPreviewKeyEvent false
                    }
                    if (event.type == KeyEventType.KeyDown) {
                        val step = list.layoutInfo.viewportSize.height * 0.75f
                        scope.launch { list.scrollBy(direction * step) }
                    }
                    true
                }
                .focusable()
        } else {
            Modifier.weight(1f).focusGroup()
        }
        LazyColumn(
            state = list,
            modifier = navigation,
            contentPadding = PanelContentPadding,
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            content(first)
        }
    }
}

@Composable
private fun TvPickerPanelFrame(
    onDismissRequest: () -> Unit,
    footerContent: (@Composable () -> Unit)? = null,
    footerHint: String? = null,
    content: @Composable ColumnScope.() -> Unit,
) {
    Dialog(
        onDismissRequest = onDismissRequest,
        properties = DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false),
    ) {
        TvTheme {
            Box(
                Modifier
                    .fillMaxSize()
                    .tvFreshPress()
                    .background(TvPalette.Scrim.copy(alpha = 0.56f)),
                contentAlignment = Alignment.CenterEnd,
            ) {
                Column(
                    Modifier
                        .width(520.dp)
                        .fillMaxHeight()
                        .background(TvPalette.SidePanel)
                        .drawBehind {
                            drawRect(TvPalette.Divider, size = Size(1.dp.toPx(), size.height))
                        }
                        .padding(
                            top = YorinFocusTokens.SafeVertical + 8.dp,
                            bottom = YorinFocusTokens.SafeVertical,
                            start = 28.dp,
                            end = 28.dp,
                        ),
                ) {
                    TvFocusPadding(12.dp) {
                        Column(Modifier.weight(1f).fillMaxWidth()) { content() }
                    }
                    if (footerContent != null) {
                        Box(Modifier.padding(start = 14.dp, end = 14.dp, top = 8.dp).fillMaxWidth()) {
                            footerContent()
                        }
                    }
                    if (footerHint != null) {
                        Text(
                            text = footerHint,
                            style = TvType.Caption,
                            color = TvPalette.TextMuted,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 12.dp),
                        )
                    }
                }
            }
        }
    }
}
