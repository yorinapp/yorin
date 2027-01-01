package mihon.feature.tv

import androidx.compose.animation.Crossfade
import androidx.compose.animation.core.animateFloatAsState
import androidx.compose.animation.core.tween
import androidx.compose.foundation.BorderStroke
import androidx.compose.foundation.background
import androidx.compose.foundation.basicMarquee
import androidx.compose.foundation.clickable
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
import androidx.compose.runtime.compositionLocalOf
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
import androidx.compose.ui.graphics.graphicsLayer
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
import androidx.compose.ui.semantics.Role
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
    val unreadCount: Int? = null,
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

internal val LocalTvSectionHeading = compositionLocalOf<String?> { null }

/** A titled horizontal row; focus comes back to the card it left. */
@Composable
fun TvRow(
    row: TvRowData,
    onFocus: (TvItem) -> Unit,
    modifier: Modifier = Modifier,
    /** The key of the card that takes [restoreFocus]. */
    restore: String? = null,
    restoreFocus: FocusRequester? = null,
    cardWidth: Dp = if (row.wide) TvDimens.StillWidth else TvDimens.PosterWidth,
    cardGap: Dp = TvDimens.CardGap,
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
        if (row.title != LocalTvSectionHeading.current) {
            Row(Modifier.padding(start = start), verticalAlignment = Alignment.Bottom) {
                Text(
                    text = row.title,
                    style = TvType.RowHeader,
                    color = TvPalette.TextPrimary,
                )
                if (row.subtitle != null) {
                    Text(
                        text = row.subtitle,
                        style = TvType.Caption,
                        color = TvPalette.TextSecondary,
                        modifier = Modifier.padding(start = 14.dp, bottom = 2.dp),
                    )
                }
            }
        }
        TvFocusPadding(48.dp) {
            LazyRow(
                modifier = Modifier.tvRow().focusRestorer(),
                // Room for the focused card's outset gap-ring and gentle scale lift.
                contentPadding = PaddingValues(
                    start = start,
                    end = YorinFocusTokens.SafeHorizontal + 16.dp,
                    top = 20.dp,
                    bottom = 24.dp,
                ),
                horizontalArrangement = Arrangement.spacedBy(cardGap),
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
                    items(6) { TvPlaceholderCard(cardWidth, row.wide) }
                } else {
                    items(row.items, key = { it.key }) { item ->
                        TvCard(
                            item,
                            width = cardWidth,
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
                            width = cardWidth,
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

/** A poster (or a 16:9 still when [wide]) framed by Makogai's white outer gap-ring on focus. */
@Composable
fun TvCard(
    item: TvItem,
    width: Dp,
    wide: Boolean,
    onFocus: () -> Unit,
    modifier: Modifier = Modifier,
    showCaption: Boolean = true,
) {
    val interaction = remember { MutableInteractionSource() }
    val focused by interaction.collectIsFocusedAsState()
    val reduceMotion = LocalTvReduceMotion.current
    val scale by animateFloatAsState(
        targetValue = if (focused && !reduceMotion) 1.04f else 1f,
        animationSpec = tween(140),
        label = "tvCardScale",
    )
    val accent = item.accent ?: LocalTvAccent.current
    val a11yLabel = remember(item.title, item.meta, item.badge, item.unreadCount) {
        listOfNotNull(item.title, item.meta, item.badge, item.unreadCount?.let { "$it" }).joinToString(", ")
    }
    val shape = RoundedCornerShape(12.dp)
    Column(modifier.width(width)) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .tvFocusGapRing(focused = focused, cornerRadius = 12.dp)
                .clip(shape)
                .background(TvPalette.Panel, shape)
                .semantics { contentDescription = a11yLabel }
                .onFocusChanged { if (it.isFocused) onFocus() }
                .tvMenuKey(item.onLongClick)
                .clickable(
                    interactionSource = interaction,
                    indication = null,
                    role = Role.Button,
                    onClick = item.onClick,
                ),
        ) {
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
                    style = TvType.CardTitle,
                    color = TvPalette.TextPrimary,
                    modifier = Modifier.align(Alignment.Center).padding(12.dp),
                    maxLines = 4,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (wide && (item.meta != null || (item.progress ?: 0f) > 0f)) {
                Box(
                    Modifier
                        .align(Alignment.BottomCenter)
                        .fillMaxWidth()
                        .height(54.dp)
                        .background(
                            Brush.verticalGradient(
                                0f to Color.Transparent,
                                1f to TvPalette.Ground.copy(alpha = 0.88f),
                            ),
                        ),
                )
                item.meta?.let { caption ->
                    Text(
                        text = caption,
                        style = TvType.Caption,
                        color = TvPalette.TextPrimary,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier
                            .align(Alignment.BottomStart)
                            .padding(start = 10.dp, end = 10.dp, bottom = 10.dp),
                    )
                }
            }
            item.progress?.takeIf { it > 0f }?.let { TvProgressBar(it, accent) }
            val unread = item.unreadCount?.takeIf { it > 0 }
            if (unread != null) {
                TvUnreadBadge(unread, Modifier.align(Alignment.TopStart), accent = accent)
            } else {
                item.badge?.let { TvBadge(it, item.badgePlaying, accent, Modifier.align(Alignment.TopStart)) }
            }
        }
        if (showCaption) {
            Text(
                text = item.title,
                style = TvType.CardTitle,
                color = if (focused) TvPalette.FocusWhite else TvPalette.TextPrimary.copy(alpha = 0.85f),
                maxLines = 1,
                overflow = if (focused) TextOverflow.Clip else TextOverflow.Ellipsis,
                modifier = Modifier
                    .padding(top = 12.dp)
                    .clearAndSetSemantics {}
                    .then(if (focused) Modifier.basicMarquee(initialDelayMillis = 800) else Modifier),
            )
        }
    }
}

/** The card's pill: translucent dark surface with crisp white text and, while playing, a pulsing dot. */
@Composable
private fun TvBadge(text: String, playing: Boolean, accent: Color, modifier: Modifier = Modifier) {
    Row(
        modifier
            .padding(start = 8.dp, top = 8.dp)
            .background(TvPalette.Ground.copy(alpha = 0.78f), RoundedCornerShape(999.dp))
            .padding(horizontal = 10.dp, vertical = 4.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        if (playing) PulsingDot(accent, size = 8.dp)
        Text(text, style = TvType.Caption, color = TvPalette.FocusWhite, maxLines = 1)
    }
}

@Composable
fun tvFocusBorder() = CardDefaults.border(
    focusedBorder = Border(
        border = BorderStroke(2.5.dp, TvPalette.FocusWhite),
        shape = RoundedCornerShape(12.dp),
    ),
)

/** Soft minimal elevation replacement for legacy Card call sites; primary cards use [tvFocusGapRing]. */
@Composable
fun tvFocusGlow(accent: Color) = CardDefaults.glow(focusedGlow = Glow(Color.Transparent, 0.dp))

@Composable
fun BoxScope.TvProgressBar(progress: Float, accent: Color = LocalTvAccent.current) {
    Box(
        Modifier
            .align(Alignment.BottomCenter)
            .fillMaxWidth()
            .height(4.dp)
            .background(TvPalette.FocusWhite.copy(alpha = 0.20f)),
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
    val reduceMotion = LocalTvReduceMotion.current
    val scale by animateFloatAsState(
        targetValue = if (focused && !reduceMotion) 1.04f else 1f,
        animationSpec = tween(140),
        label = "tvSeeAllScale",
    )
    val shape = RoundedCornerShape(12.dp)
    Column(Modifier.width(width)) {
        Box(
            modifier = modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f)
                .graphicsLayer {
                    scaleX = scale
                    scaleY = scale
                }
                .tvFocusGapRing(focused = focused, cornerRadius = 12.dp)
                .clip(shape)
                .background(if (focused) TvPalette.FocusWhite else TvPalette.Panel, shape)
                .onFocusChanged { if (it.isFocused) onFocus() }
                .clickable(interactionSource = interaction, indication = null, role = Role.Button, onClick = onClick),
            contentAlignment = Alignment.Center,
        ) {
            val fg = if (focused) TvPalette.FocusDarkText else TvPalette.TextPrimary
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.Center,
            ) {
                Box(
                    Modifier
                        .size(44.dp)
                        .background(
                            if (focused) TvPalette.FocusDarkText.copy(alpha = 0.10f) else TvPalette.CardSurface,
                            CircleShape,
                        ),
                    contentAlignment = Alignment.Center,
                ) {
                    Icon(MaterialSymbols.AutoMirroredRounded.ArrowForward, contentDescription = null, tint = fg)
                }
                Spacer(Modifier.height(12.dp))
                Text(stringResource(MR.strings.media_see_all), style = TvType.Label, color = fg)
            }
        }
        Text(
            text = rowTitle,
            style = TvType.CardTitle,
            color = if (focused) TvPalette.FocusWhite else TvPalette.TextSecondary,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.padding(top = 12.dp),
        )
    }
}

@Composable
internal fun TvPlaceholderCard(width: Dp, wide: Boolean) {
    Column(Modifier.width(width)) {
        TvSkeletonBox(
            Modifier
                .fillMaxWidth()
                .aspectRatio(if (wide) 16f / 9f else 2f / 3f),
            cornerRadius = 12.dp,
        )
        TvSkeletonBox(
            Modifier
                .padding(top = 12.dp)
                .size(width * 0.7f, 14.dp),
            cornerRadius = 6.dp,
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
    val reduceMotion = LocalTvReduceMotion.current
    val autoRotate = LocalTvHeroAutoRotate.current
    Carousel(
        itemCount = items.size,
        carouselState = state,
        autoScrollDurationMillis = if (reduceMotion || !autoRotate) Long.MAX_VALUE else 10_000,
        modifier = modifier.fillMaxWidth().height(TvDimens.HeroHeight),
        carouselIndicator = {
            if (items.size > 1) {
                Row(
                    modifier = Modifier
                        .align(Alignment.BottomStart)
                        .padding(start = start, bottom = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    repeat(items.size) { dot ->
                        val active = dot == state.activeItemIndex
                        Box(
                            Modifier
                                .size(width = if (active) 26.dp else 8.dp, height = 8.dp)
                                .clip(CircleShape)
                                .background(
                                    if (active) TvPalette.FocusWhite else TvPalette.FocusWhite.copy(alpha = 0.28f),
                                ),
                        )
                    }
                }
            }
        },
    ) { index ->
        val item = items[index]
        val accent = item.accent ?: LocalTvAccent.current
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
                    .padding(start = start, bottom = if (items.size > 1) 48.dp else 26.dp),
            ) {
                Column(Modifier.widthIn(max = TvDimens.HeroTextWidth)) {
                    item.eyebrow?.let {
                        Text(it, style = TvEyebrow, color = accent)
                        Spacer(Modifier.height(6.dp))
                    }
                    Text(
                        text = item.title,
                        style = TvType.Display,
                        color = TvPalette.TextPrimary,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                    item.meta?.let {
                        Text(
                            text = it,
                            style = TvType.Body,
                            color = TvPalette.TextSecondary,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 8.dp),
                        )
                    }
                    item.description?.let {
                        Text(
                            text = it,
                            style = TvType.Body,
                            color = TvPalette.TextSecondary,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.padding(top = 8.dp),
                        )
                    }
                }
                Row(
                    Modifier.padding(top = 20.dp).tvRow(),
                    horizontalArrangement = Arrangement.spacedBy(14.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    item.onPlay?.let {
                        TvPillButton(
                            label = item.playLabel ?: stringResource(MR.strings.media_play),
                            icon = MaterialSymbols.RoundedFilled.PlayArrow,
                            onClick = it,
                            primary = true,
                            modifier = leadingAction,
                        )
                    }
                    TvPillButton(
                        label = stringResource(MR.strings.tvui_details),
                        icon = MaterialSymbols.Rounded.Info,
                        onClick = item.onClick,
                        primary = item.onPlay == null,
                        modifier = if (item.onPlay == null) leadingAction else Modifier,
                    )
                    extraActions?.invoke(this)
                }
            }
        }
    }
}

/** A pill button: translucent at rest, solid white with dark text and crisp outer gap-ring on focus. */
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
    TvPillButton(
        label = label,
        onClick = onClick,
        modifier = modifier,
        icon = icon,
        trailingIcon = trailingIcon,
        onLongClick = onLongClick,
        enabled = enabled,
        primary = accent != null,
        accent = accent,
    )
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
