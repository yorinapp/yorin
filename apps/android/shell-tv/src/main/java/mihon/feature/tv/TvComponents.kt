package mihon.feature.tv

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.interaction.collectIsFocusedAsState
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxHeight
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.Immutable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.snapshotFlow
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
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onPreviewKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalWindowInfo
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.tv.material3.Border
import androidx.tv.material3.Button
import androidx.tv.material3.ButtonDefaults
import androidx.tv.material3.Card
import androidx.tv.material3.CardDefaults
import androidx.tv.material3.Carousel
import androidx.tv.material3.CarouselDefaults
import androidx.tv.material3.ExperimentalTvMaterial3Api
import androidx.tv.material3.Glow
import androidx.tv.material3.Icon
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import androidx.tv.material3.rememberCarouselState
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.allowRgb565
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.first
import mihon.feature.account.continueon.PulsingDot
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.automirroredrounded.ArrowForward
import mihon.icons.materialsymbols.rounded.CloudOff
import mihon.icons.materialsymbols.rounded.Info
import mihon.icons.materialsymbols.rounded.Refresh
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvMenuKey
import tachiyomi.presentation.core.util.tvRow
import yorin.designsystem.theme.YorinFocusTokens

/** A title on a TV row: what its card, the hero and the backdrop show, and what selecting it does. */
@Immutable
class TvItem(
    val key: String,
    val title: String,
    /** The card's picture: a 2:3 poster, or a 16:9 still on wide rows. */
    val image: Any?,
    val backdrop: Any? = null,
    val meta: String? = null,
    val description: String? = null,
    val progress: Float? = null,
    /** The mode's accent (anime pink, shows purple, movies gold) for the focus glow and progress; else the app's. */
    val accent: Color? = null,
    /** The hero's line above the title ("Continue watching"). */
    val eyebrow: String? = null,
    val onPlay: (() -> Unit)? = null,
    val onLongClick: (() -> Unit)? = null,
    /** A pill over the card's top-left corner ("iPhone · paused"), with a pulsing dot while [badgePlaying]. */
    val badge: String? = null,
    val badgePlaying: Boolean = false,
    val playLabel: String? = null,
    val onClick: () -> Unit,
)

@Immutable
class TvRowData(
    val key: String,
    val title: String,
    val items: List<TvItem>,
    /** 16:9 cards (Continue watching) instead of posters. */
    val wide: Boolean = false,
    val loading: Boolean = false,
    /** Beside the title, in the muted colour ("From your other devices"). */
    val subtitle: String? = null,
    /** In place of the cards when the row couldn't load. */
    val error: TvRowError? = null,
    /** Ends the row with a "See all" tile. */
    val onSeeAll: (() -> Unit)? = null,
)

/** Why a row couldn't load and, when it can be tried again, what OK on its card does. */
@Immutable
class TvRowError(val message: String, val onRetry: (() -> Unit)? = null)

/**
 * A TV browse page: the hero carousel, then horizontal rows, over a backdrop that follows the focused title. Moves
 * focus into the page once it has something to focus, unless [requestFocus] is off. Once nothing is loading and there
 * is nothing to show, [empty] shows instead; when rows failed, their message and one Retry for them all.
 */
@Composable
fun TvBrowse(
    hero: List<TvItem>,
    rows: List<TvRowData>,
    modifier: Modifier = Modifier,
    requestFocus: Boolean = true,
    header: (@Composable () -> Unit)? = null,
    heroExtraActions: (@Composable RowScope.() -> Unit)? = null,
    empty: (@Composable () -> Unit)? = null,
) {
    var focused by remember { mutableStateOf<TvItem?>(null) }
    var heroItem by remember { mutableStateOf<TvItem?>(null) }
    var heroFocused by remember { mutableStateOf(true) }
    val visibleRows = remember(rows) { rows.filter { it.loading || it.items.isNotEmpty() || it.error != null } }
    val shown = if (heroFocused && heroItem != null) heroItem else focused ?: heroItem
    val requester = remember { FocusRequester() }
    var focusedOnce by rememberSaveable { mutableStateOf(!requestFocus) }
    var entered by rememberSaveable { mutableStateOf(false) }
    // The card last focused ("row/item"): back from its title, focus returns to it rather than to the hero or menu.
    var lastCard by rememberSaveable { mutableStateOf<String?>(null) }
    val cardFocus = remember { FocusRequester() }
    val ready = hero.isNotEmpty() || visibleRows.any { it.items.isNotEmpty() }
    val loading = visibleRows.any { it.loading }
    // Retried from the page's message, the failures keep it (and its focused Retry) on screen while the rows reload.
    var retried by remember { mutableStateOf(emptyList<TvRowError>()) }
    LaunchedEffect(loading) {
        if (!loading) retried = emptyList()
    }
    val failed = remember(visibleRows) { visibleRows.mapNotNull { it.error } }
    val failures = when {
        empty == null || ready -> emptyList()
        loading -> retried
        else -> failed
    }
    val canRetry = failures.any { it.onRetry != null }
    val windowInfo = LocalWindowInfo.current
    // Read only in the effect below: rows reloading under the user (a search scope picked) leave focus where it is.
    var inList by remember { mutableStateOf(false) }
    LaunchedEffect(ready, canRetry) {
        if ((ready || canRetry) && (!focusedOnce || entered) && !inList) {
            // Asked before the window has focus (a failure comes back at once), the request is lost to the menu.
            snapshotFlow { windowInfo.isWindowFocused }.first { it }
            withFrameNanos {}
            val back = lastCard != null && runCatching { cardFocus.requestFocus() }.getOrDefault(false)
            if (!back) lastCard = null
            focusedOnce = back || runCatching { requester.requestFocus() }.getOrDefault(false)
        }
    }
    val listState = rememberLazyListState()
    // The hero often arrives after the rows: the list keeps its first row in place and would leave the hero above the
    // screen, out of the remote's reach. Until the user is in the page, the top stays in view.
    LaunchedEffect(hero.isNotEmpty()) {
        if (hero.isNotEmpty() && !entered) listState.scrollToItem(0)
    }
    Box(modifier.fillMaxSize().background(TvBackground)) {
        TvBackdrop(if (hero.isEmpty() && visibleRows.isEmpty()) null else shown)
        TvFocusPadding(72.dp) {
            LazyColumn(
                state = listState,
                modifier = Modifier
                    .fillMaxSize()
                    .onFocusChanged {
                        inList = it.hasFocus
                        if (it.hasFocus) entered = true
                    }
                    .focusRequester(requester)
                    .focusRestorer()
                    .focusGroup(),
                contentPadding = PaddingValues(
                    top = if (hero.isEmpty()) YorinFocusTokens.SafeVertical else 0.dp,
                    bottom = 64.dp,
                ),
            ) {
                if (header != null) item(key = "header") { header() }
                if (hero.isNotEmpty()) {
                    item(key = "hero") {
                        TvHero(
                            items = hero,
                            onActive = { heroItem = it },
                            extraActions = heroExtraActions,
                            modifier = Modifier
                                // With accessibility on, the carousel takes the focus for each title it shows: not off a
                                // card. The remote comes in with a direction, not Enter.
                                .focusProperties {
                                    onEnter = {
                                        if (requestedFocusDirection == FocusDirection.Enter && lastCard != null) {
                                            cancelFocusChange()
                                        }
                                    }
                                }
                                .focusGroup()
                                .onFocusChanged {
                                    heroFocused = it.hasFocus
                                    if (it.hasFocus) lastCard = null
                                },
                        )
                    }
                }
                if (failures.isNotEmpty()) {
                    item(key = "failed") {
                        Column(
                            Modifier.fillMaxWidth().padding(
                                start = LocalTvContentStart.current,
                                end = YorinFocusTokens.SafeHorizontal,
                            ),
                            horizontalAlignment = Alignment.CenterHorizontally,
                        ) {
                            TvEmpty(failures.first().message)
                            if (canRetry) {
                                TvButton(
                                    label = stringResource(MR.strings.action_retry),
                                    icon = MaterialSymbols.Rounded.Refresh,
                                    onClick = {
                                        retried = failures
                                        failures.forEach { it.onRetry?.invoke() }
                                    },
                                    modifier = Modifier.padding(top = 24.dp),
                                )
                            }
                        }
                    }
                } else {
                    items(visibleRows, key = { it.key }) { row ->
                        TvRow(
                            row,
                            onFocus = {
                                focused = it
                                lastCard = "${row.key}/${it.key}"
                            },
                            onSeeAllFocus = { lastCard = "${row.key}/$SEE_ALL_KEY" },
                            restore = lastCard?.takeIf { it.startsWith("${row.key}/") }?.removePrefix("${row.key}/"),
                            restoreFocus = cardFocus,
                        )
                    }
                    if (!ready && visibleRows.isEmpty() && empty != null) item(key = "empty") { empty() }
                }
            }
        }
    }
}

private const val BACKDROP_SETTLE_MILLIS = 250L
private const val SEE_ALL_KEY = "see-all"

/** A titled horizontal row; focus comes back to the card it left. */
@Composable
fun TvRow(
    row: TvRowData,
    onFocus: (TvItem) -> Unit,
    modifier: Modifier = Modifier,
    /** The key of the card that takes [restoreFocus]. */
    restore: String? = null,
    restoreFocus: FocusRequester? = null,
    onSeeAllFocus: () -> Unit = {},
) {
    val start = LocalTvContentStart.current
    // After Retry the failed card stays, keeping the focus, while the row reloads; then its first title takes it.
    var retried by remember { mutableStateOf<TvRowError?>(null) }
    var errorFocused by remember { mutableStateOf(false) }
    val error = row.error ?: retried?.takeIf { row.loading }
    val firstCard = remember { FocusRequester() }
    // Read here: by the time the effect runs, the card is gone and has given up the focus.
    val handOff = errorFocused
    LaunchedEffect(row.loading) {
        if (row.loading || retried == null) return@LaunchedEffect
        retried = null
        if (handOff && row.items.isNotEmpty()) {
            errorFocused = false
            withFrameNanos {}
            runCatching { firstCard.requestFocus() }
        }
    }
    Column(modifier.padding(top = 2.dp)) {
        Row(Modifier.padding(start = start), verticalAlignment = Alignment.Bottom) {
            Text(
                text = row.title,
                style = MaterialTheme.typography.titleMedium,
                color = MaterialTheme.colorScheme.onSurface,
            )
            if (row.subtitle != null) {
                Text(
                    text = row.subtitle,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(start = 16.dp),
                )
            }
        }
        val width = if (row.wide) TvDimens.StillWidth else TvDimens.PosterWidth
        TvFocusPadding(48.dp) {
            LazyRow(
                modifier = Modifier.tvRow().focusRestorer(),
                // Room for the focused card's growth and glow, which the row would clip.
                contentPadding = PaddingValues(
                    start = start,
                    end = YorinFocusTokens.SafeHorizontal + 16.dp,
                    top = 34.dp,
                    bottom = 36.dp,
                ),
                horizontalArrangement = Arrangement.spacedBy(TvDimens.CardGap),
            ) {
                if (error != null) {
                    item(key = "error") {
                        TvRowFailed(
                            error.message,
                            onRetry = error.onRetry?.let { retry ->
                                {
                                    retried = error
                                    retry()
                                }
                            },
                            modifier = Modifier.onFocusChanged { errorFocused = it.isFocused },
                        )
                    }
                } else if (row.items.isEmpty()) {
                    items(6) { TvPlaceholderCard(width, row.wide) }
                } else {
                    items(row.items, key = { it.key }) { item ->
                        TvCard(
                            item,
                            width = width,
                            wide = row.wide,
                            onFocus = { onFocus(item) },
                            modifier = Modifier
                                .then(
                                    if (item.key == restore && restoreFocus != null) {
                                        Modifier.focusRequester(restoreFocus)
                                    } else {
                                        Modifier
                                    },
                                )
                                .then(if (item === row.items.first()) Modifier.focusRequester(firstCard) else Modifier),
                        )
                    }
                }
                row.onSeeAll?.let { onSeeAll ->
                    item(key = SEE_ALL_KEY) {
                        TvSeeAllTile(
                            rowTitle = row.title,
                            width = width,
                            wide = row.wide,
                            onClick = onSeeAll,
                            onFocus = onSeeAllFocus,
                            modifier = if (restore == SEE_ALL_KEY && restoreFocus != null) {
                                Modifier.focusRequester(restoreFocus)
                            } else {
                                Modifier
                            },
                        )
                    }
                }
            }
        }
    }
}

/** A failed row's one card: why and, when OK tries again, Retry; else only the message, which takes no focus. */
@Composable
private fun TvRowFailed(message: String, onRetry: (() -> Unit)?, modifier: Modifier) {
    val size = Modifier.width(TvDimens.StillWidth * 2 + TvDimens.CardGap).height(TvDimens.StillWidth * 9 / 16)
    val content = @Composable {
        Row(
            Modifier.fillMaxSize().padding(horizontal = 24.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(18.dp),
        ) {
            Icon(MaterialSymbols.Rounded.CloudOff, contentDescription = null, modifier = Modifier.size(32.dp))
            Column(Modifier.weight(1f)) {
                Text(
                    message,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 3,
                    overflow = TextOverflow.Ellipsis,
                )
                if (onRetry != null) {
                    Row(
                        Modifier.padding(top = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(6.dp),
                    ) {
                        Icon(
                            MaterialSymbols.Rounded.Refresh,
                            contentDescription = null,
                            modifier = Modifier.size(18.dp),
                        )
                        Text(stringResource(MR.strings.action_retry), style = MaterialTheme.typography.labelLarge)
                    }
                }
            }
        }
    }
    if (onRetry == null) {
        Box(
            modifier
                .then(size)
                .clip(RoundedCornerShape(10.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant),
        ) { content() }
    } else {
        Card(
            onClick = onRetry,
            modifier = modifier.then(size),
            shape = CardDefaults.shape(RoundedCornerShape(10.dp)),
            colors = CardDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
            scale = CardDefaults.scale(focusedScale = YorinFocusTokens.RowFocusScale),
            border = tvFocusBorder(),
            glow = tvFocusGlow(MaterialTheme.colorScheme.primary),
        ) { content() }
    }
}

/** A poster (or a 16:9 still when [wide]) that grows and glows in the accent while focused, its title beneath. */
@Composable
fun TvCard(item: TvItem, width: Dp, wide: Boolean, onFocus: () -> Unit, modifier: Modifier = Modifier) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val accent = item.accent ?: MaterialTheme.colorScheme.primary
    val a11yLabel = remember(item.title, item.meta, item.badge) {
        listOfNotNull(item.title, item.meta, item.badge).joinToString(", ")
    }
    Column(modifier.width(width)) {
        Card(
            onClick = item.onClick,
            onLongClick = item.onLongClick,
            interactionSource = interaction,
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .semantics { contentDescription = a11yLabel }
                .onFocusChanged { if (it.isFocused) onFocus() }
                .tvMenuKey(item.onLongClick),
            shape = CardDefaults.shape(RoundedCornerShape(10.dp)),
            colors = CardDefaults.colors(containerColor = MaterialTheme.colorScheme.surfaceVariant),
            scale = CardDefaults.scale(focusedScale = YorinFocusTokens.CardFocusScale),
            border = tvFocusBorder(),
            glow = tvFocusGlow(accent),
        ) {
            Box(Modifier.fillMaxSize()) {
                if (item.image != null) {
                    AsyncImage(
                        model = item.image,
                        contentDescription = null,
                        contentScale = ContentScale.Crop,
                        modifier = Modifier.fillMaxSize(),
                    )
                } else {
                    Text(
                        text = item.title,
                        style = MaterialTheme.typography.titleSmall,
                        modifier = Modifier.align(Alignment.Center).padding(12.dp),
                        maxLines = 4,
                    )
                }
                item.progress?.takeIf { it > 0f }?.let { TvProgressBar(it, accent) }
                item.badge?.let { TvBadge(it, item.badgePlaying, accent, Modifier.align(Alignment.TopStart)) }
            }
        }
        Text(
            text = item.title,
            style = MaterialTheme.typography.bodyMedium,
            color = if (focused) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = if (focused) TextOverflow.Clip else TextOverflow.Ellipsis,
            modifier = Modifier
                .padding(top = 18.dp)
                .clearAndSetSemantics {}
                .then(if (focused) Modifier.basicMarquee(initialDelayMillis = 800) else Modifier),
        )
        if (wide && item.meta != null) {
            Text(
                text = item.meta,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.clearAndSetSemantics {},
            )
        }
    }
}

/** The card's pill: translucent black with white text and, while something plays, a pulsing dot. */
@Composable
private fun TvBadge(text: String, playing: Boolean, accent: Color, modifier: Modifier = Modifier) {
    Row(
        modifier
            .padding(start = 12.dp, top = 10.dp)
            .background(Color.Black.copy(alpha = 0.6f), RoundedCornerShape(16.dp))
            .padding(horizontal = 12.dp, vertical = 5.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        if (playing) PulsingDot(accent, size = 9.dp)
        Text(text, style = MaterialTheme.typography.labelMedium, color = Color.White, maxLines = 1)
    }
}

@Composable
fun tvFocusBorder() = CardDefaults.border(
    focusedBorder = Border(
        border = BorderStroke(3.dp, MaterialTheme.colorScheme.onSurface),
        shape = RoundedCornerShape(10.dp),
    ),
)

/** The focused card's soft glow in [accent]. */
@Composable
fun tvFocusGlow(accent: Color) = CardDefaults.glow(focusedGlow = Glow(accent.copy(alpha = 0.50f), 18.dp))

@Composable
fun BoxScope.TvProgressBar(progress: Float, accent: Color = MaterialTheme.colorScheme.primary) {
    Box(
        Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth()
            .height(5.dp)
            .background(Color.Black.copy(alpha = 0.55f)),
    ) {
        Box(
            Modifier
                .fillMaxHeight()
                .fillMaxWidth(progress.coerceIn(0f, 1f))
                .background(accent),
        )
    }
}

/** The tile after a row's last title that opens the whole list, named after its row. */
@Composable
private fun TvSeeAllTile(
    rowTitle: String,
    width: Dp,
    wide: Boolean,
    onClick: () -> Unit,
    onFocus: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    Column(Modifier.width(width)) {
        Card(
            onClick = onClick,
            interactionSource = interaction,
            modifier = modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .onFocusChanged { if (it.isFocused) onFocus() },
            shape = CardDefaults.shape(RoundedCornerShape(10.dp)),
            colors = CardDefaults.colors(
                containerColor = MaterialTheme.colorScheme.surfaceVariant,
                contentColor = MaterialTheme.colorScheme.onSurface,
                focusedContentColor = MaterialTheme.colorScheme.onSurface,
            ),
            scale = CardDefaults.scale(focusedScale = 1.1f),
            border = tvFocusBorder(),
            glow = tvFocusGlow(MaterialTheme.colorScheme.primary),
        ) {
            Column(
                Modifier.fillMaxSize(),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Box(
                    Modifier
                        .size(44.dp)
                        .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.12f), CircleShape),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(MaterialSymbols.AutoMirroredRounded.ArrowForward, contentDescription = null)
                }
                Spacer(Modifier.height(14.dp))
                Text(stringResource(MR.strings.media_see_all), style = MaterialTheme.typography.titleMedium)
            }
        }
        Text(
            text = rowTitle,
            style = MaterialTheme.typography.bodyMedium,
            color = if (focused) MaterialTheme.colorScheme.onSurface else MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 14.dp),
        )
    }
}

@Composable
internal fun TvPlaceholderCard(width: Dp, wide: Boolean) {
    Column(Modifier.width(width)) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .clip(RoundedCornerShape(10.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)),
        )
        Box(
            Modifier
                .padding(top = 16.dp)
                .size(width * 0.7f, 12.dp)
                .clip(RoundedCornerShape(6.dp))
                .background(MaterialTheme.colorScheme.surfaceVariant.copy(alpha = 0.5f)),
        )
    }
}

/**
 * The page's backdrop: [item]'s backdrop at TV size, else its poster decoded tiny and stretched, which reads as a
 * soft blur without blurring live. Fades between titles and under the gradients that keep text readable.
 */
@Composable
fun TvBackdrop(item: TvItem?, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    // Follows focus only once it rests: skimming a row would otherwise decode a full-screen picture per card, which
    // makes the remote lag on a TV box. The first one shows at once.
    var settled by remember { mutableStateOf(item) }
    LaunchedEffect(item) {
        if (settled != null && item != null) delay(BACKDROP_SETTLE_MILLIS)
        settled = item
    }
    val target = settled?.backdrop?.let { it to false } ?: settled?.image?.let { it to true }
    Box(modifier.fillMaxSize()) {
        // Full-bleed: the whole screen, edge to edge, behind the menu and the overscan margins. (The Crossfade's own
        // box sizes to its content, so the picture fills it explicitly rather than aligning in the page.)
        Crossfade(
            targetState = target,
            animationSpec = tween(500),
            label = "tvBackdrop",
            modifier = Modifier.fillMaxSize(),
        ) { current ->
            if (current == null) return@Crossfade
            val (data, tiny) = current
            val request = remember(data, tiny) {
                ImageRequest.Builder(context)
                    .data(data)
                    // Full screen under gradients, 16-bit colour bands; the app allows it below 3 GB, as on a Shield.
                    .allowRgb565(false)
                    .apply {
                        if (tiny) {
                            size(36, 54)
                            memoryCacheKey("tv-backdrop-tiny:$data")
                        } else {
                            size(1920, 1080)
                        }
                    }
                    .build()
            }
            AsyncImage(
                model = request,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                alignment = Alignment.TopCenter,
                alpha = if (tiny) 0.55f else 1f,
                modifier = Modifier.fillMaxSize(),
            )
        }
        Box(
            Modifier.fillMaxSize().background(
                Brush.horizontalGradient(
                    0f to TvBackground.copy(alpha = 0.97f),
                    0.35f to TvBackground.copy(alpha = 0.88f),
                    0.68f to TvBackground.copy(alpha = 0.35f),
                    1f to TvBackground.copy(alpha = 0.05f),
                ),
            ),
        )
        Box(
            Modifier.fillMaxSize().background(
                Brush.verticalGradient(
                    0f to Color.Transparent,
                    0.45f to Color.Transparent,
                    0.78f to TvBackground.copy(alpha = 0.9f),
                    1f to TvBackground,
                ),
            ),
        )
    }
}

/** The featured titles: one at a time with Play and Details, cycling until focused (Compose for TV's Carousel). */
@OptIn(ExperimentalTvMaterial3Api::class)
@Composable
fun TvHero(
    items: List<TvItem>,
    onActive: (TvItem) -> Unit,
    modifier: Modifier = Modifier,
    extraActions: (@Composable RowScope.() -> Unit)? = null,
) {
    val state = rememberCarouselState()
    val start = LocalTvContentStart.current
    val toMenu = LocalTvToMenu.current
    Carousel(
        itemCount = items.size,
        carouselState = state,
        autoScrollDurationMillis = 9_000,
        modifier = modifier.fillMaxWidth().height(TvDimens.HeroHeight),
        carouselIndicator = {
            CarouselDefaults.IndicatorRow(
                itemCount = items.size,
                activeItemIndex = state.activeItemIndex,
                modifier = Modifier
                    .align(Alignment.BottomEnd)
                    .padding(end = YorinFocusTokens.SafeHorizontal, bottom = 32.dp),
            )
        },
    ) { index ->
        val item = items[index]
        val accent = item.accent ?: MaterialTheme.colorScheme.primary
        val leadingAction = if (index == 0 && toMenu != null) {
            Modifier.onPreviewKeyEvent { event ->
                if (event.key != Key.DirectionLeft || state.activeItemIndex != 0) return@onPreviewKeyEvent false
                if (event.type == KeyEventType.KeyDown) toMenu()
                true
            }
        } else {
            Modifier
        }
        LaunchedEffect(item.key) { onActive(item) }
        Box(Modifier.fillMaxSize()) {
            Column(
                Modifier
                    .align(Alignment.BottomStart)
                    .padding(start = start, bottom = 28.dp),
            ) {
                Column(Modifier.widthIn(max = TvDimens.HeroTextWidth)) {
                    item.eyebrow?.let {
                        Text(it.uppercase(), style = TvEyebrow, color = accent)
                        Spacer(Modifier.height(6.dp))
                    }
                    Text(
                        text = item.title,
                        style = MaterialTheme.typography.displaySmall,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    item.meta?.let {
                        Text(
                            text = it,
                            style = MaterialTheme.typography.bodyLarge,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 1,
                            modifier = Modifier.padding(top = 6.dp),
                        )
                    }
                    item.description?.let {
                        Text(
                            text = it,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 8.dp),
                        )
                    }
                }
                Row(
                    Modifier.padding(top = 18.dp).tvRow(),
                    horizontalArrangement = Arrangement.spacedBy(16.dp),
                ) {
                    item.onPlay?.let {
                        TvButton(
                            label = item.playLabel ?: stringResource(MR.strings.media_play),
                            icon = MaterialSymbols.RoundedFilled.PlayArrow,
                            onClick = it,
                            modifier = leadingAction,
                            accent = accent,
                        )
                    }
                    TvButton(
                        stringResource(MR.strings.tvui_details),
                        MaterialSymbols.Rounded.Info,
                        item.onClick,
                        modifier = if (item.onPlay == null) leadingAction else Modifier,
                    )
                    extraActions?.invoke(this)
                }
            }
        }
    }
}

/** A pill button: translucent at rest, white with dark text while focused. */
@Composable
fun TvButton(
    label: String,
    icon: ImageVector?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    enabled: Boolean = true,
    /** Fills the button with this colour at rest, for the main action. */
    accent: Color? = null,
    /** After the label: a ▾ for buttons that open a choice. */
    trailingIcon: ImageVector? = null,
) {
    Button(
        onClick = onClick,
        onLongClick = onLongClick,
        enabled = enabled,
        modifier = modifier,
        colors = if (accent != null) {
            ButtonDefaults.colors(
                containerColor = accent,
                contentColor = if (accent.luminance() >
                    0.5f
                ) {
                    Color.Black
                } else {
                    Color.White
                },
            )
        } else {
            ButtonDefaults.colors(containerColor = Color.White.copy(alpha = 0.14f), contentColor = Color.White)
        },
        scale = ButtonDefaults.scale(focusedScale = 1.06f),
        glow = ButtonDefaults.glow(focusedGlow = Glow((accent ?: Color.White).copy(alpha = 0.36f), 16.dp)),
        contentPadding = PaddingValues(horizontal = 26.dp, vertical = 13.dp),
    ) {
        if (icon != null) {
            Icon(icon, contentDescription = null, modifier = Modifier.size(24.dp))
            Spacer(Modifier.width(8.dp))
        }
        Text(label, style = MaterialTheme.typography.labelLarge)
        if (trailingIcon != null) {
            Spacer(Modifier.width(4.dp))
            Icon(trailingIcon, contentDescription = null, modifier = Modifier.size(22.dp))
        }
    }
}

/**
 * Never leaves the remote with nothing focused: when focus has left this container (its item was removed, a dialog
 * closed without giving it back), moves it to the first of [fallbacks] that takes it.
 */
@Composable
fun Modifier.tvKeepFocus(vararg fallbacks: FocusRequester): Modifier {
    var has by remember { mutableStateOf(true) }
    LaunchedEffect(has) {
        if (has) return@LaunchedEffect
        // Long enough for a page's own first request or a dialog's hand-back to land first.
        delay(400)
        for (fallback in fallbacks) {
            runCatching { fallback.requestFocus() }
            withFrameNanos {}
            if (has) break
        }
    }
    return onFocusChanged { has = it.hasFocus }
}

/** A centred hint for a page with nothing to show. */
@Composable
fun TvEmpty(message: String, modifier: Modifier = Modifier) {
    Box(modifier.fillMaxWidth().padding(top = TvDimens.EmptyTop), contentAlignment = Alignment.Center) {
        Text(message, style = MaterialTheme.typography.titleMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}
