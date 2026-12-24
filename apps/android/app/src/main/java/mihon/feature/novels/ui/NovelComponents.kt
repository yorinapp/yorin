package mihon.feature.novels.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.BoxScope
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.painter.ColorPainter
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.layout
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import eu.kanade.presentation.library.components.PinnedBadge
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import mihon.feature.media.ui.MediaProgressBar
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.details.CatalogCover
import mihon.feature.novels.details.NovelDetailsRules
import mihon.feature.novels.details.NovelDetailsRules.CatalogCoverState
import mihon.feature.novels.runtime.NovelRuntimeException
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Refresh
import shiori.domain.novel.model.NovelKind
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.Badge
import tachiyomi.presentation.core.components.BadgeGroup
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction

@Composable
fun NovelKind.label(): String = stringResource(
    when (this) {
        NovelKind.WEB -> MR.strings.novels_kind_web
        NovelKind.LIGHT -> MR.strings.novels_kind_light
        NovelKind.BOOK -> MR.strings.novels_kind_book
    },
)

@Composable
fun novelStatusLabel(status: Long): String? = when (status) {
    1L -> stringResource(MR.strings.ongoing)
    2L -> stringResource(MR.strings.completed)
    3L -> stringResource(MR.strings.licensed)
    4L -> stringResource(MR.strings.publishing_finished)
    5L -> stringResource(MR.strings.cancelled)
    6L -> stringResource(MR.strings.on_hiatus)
    else -> null
}

/** "6 min left", "about 3 h left", "1 h 20 min left"; null at zero. */
@Composable
fun NovelReadingMath.TimeLeft.text(): String? = when (this) {
    NovelReadingMath.TimeLeft.None -> null
    NovelReadingMath.TimeLeft.UnderMinute -> stringResource(MR.strings.novels_time_under_minute)
    is NovelReadingMath.TimeLeft.Minutes -> stringResource(MR.strings.novels_time_minutes, minutes)
    is NovelReadingMath.TimeLeft.Hours -> when {
        about -> stringResource(MR.strings.novels_time_hours_about, hours)
        else -> stringResource(MR.strings.novels_time_hours_minutes, hours, minutes)
    }
}

/** The accent for Novels actions and indicators: the app theme's primary, so it follows the chosen palette. */
@Composable
fun novelAccentText(): Color = MaterialTheme.colorScheme.primary

private const val SLOW_COVER_MS = 3_000L

/**
 * A cover at 2:3, or one generated from the title (Newsreader on a gradient) when there is none. With a [catalog]
 * cover the one shown follows `NovelDetailsRules.pickCover`; a cover that fails to load gives way to the other.
 */
@Composable
fun NovelCover(model: Any?, title: String, modifier: Modifier = Modifier, catalog: CatalogCover = CatalogCover.Off) {
    if (!catalog.catalogFirst && catalog.url == null) {
        if (model == null) {
            GeneratedNovelCover(title, modifier)
        } else {
            MangaCover.Book(data = model, modifier = modifier, contentDescription = title)
        }
        return
    }
    var entryFailed by remember(model) { mutableStateOf(false) }
    var catalogFailed by remember(catalog.url) { mutableStateOf(false) }
    // The source's cover that has not loaded after a few seconds gives way to a catalog cover, and stays that way.
    var entryLoaded by remember(model) { mutableStateOf(false) }
    var entrySlow by remember(model) { mutableStateOf(false) }
    if (model != null && catalog.url != null && !entryLoaded) {
        LaunchedEffect(model, catalog.url) {
            delay(SLOW_COVER_MS)
            entrySlow = true
        }
    }
    val entry = when {
        model == null -> NovelDetailsRules.EntryCover.MISSING
        entryFailed || (entrySlow && !entryLoaded && !catalogFailed) -> NovelDetailsRules.EntryCover.FAILED
        else -> NovelDetailsRules.EntryCover.OK
    }
    val state = when {
        catalog.url == null -> if (catalog.pending) CatalogCoverState.PENDING else CatalogCoverState.NONE
        catalogFailed -> CatalogCoverState.MATCH_FAILED
        else -> CatalogCoverState.MATCH
    }
    when (NovelDetailsRules.pickCover(catalog.catalogFirst, entry, state)) {
        NovelDetailsRules.CoverShown.ENTRY ->
            CoverImage(model, title, modifier, onSuccess = { entryLoaded = true }) { entryFailed = true }
        NovelDetailsRules.CoverShown.CATALOG -> CoverImage(catalog.url, title, modifier) { catalogFailed = true }
        NovelDetailsRules.CoverShown.PLACEHOLDER -> GeneratedNovelCover(title, modifier)
    }
}

@Composable
private fun CoverImage(
    model: Any?,
    title: String,
    modifier: Modifier,
    onSuccess: () -> Unit = {},
    onError: () -> Unit,
) {
    AsyncImage(
        model = model,
        contentDescription = title,
        placeholder = ColorPainter(MaterialTheme.colorScheme.surfaceContainerHigh),
        onSuccess = { onSuccess() },
        onError = { onError() },
        contentScale = ContentScale.Crop,
        modifier = modifier.aspectRatio(MangaCover.Book.ratio).clip(RoundedCornerShape(8.dp)),
    )
}

/** A library or browse card: 2:3 cover, optional progress bar and badge, two title lines and a caption. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun NovelPosterCell(
    title: String,
    cover: Any?,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    progress: Float = 0f,
    badge: String? = null,
    badgeDescription: String? = null,
    caption: String? = null,
    onLongClick: (() -> Unit)? = null,
    selected: Boolean = false,
    catalog: CatalogCover = CatalogCover.Off,
    pinned: Boolean = false,
) {
    val haptic = LocalHapticFeedback.current
    val shape = RoundedCornerShape(8.dp)
    Column(
        modifier = modifier
            .clip(RoundedCornerShape(10.dp))
            .combinedClickable(
                onClick = onClick,
                onLongClick = onLongClick?.let {
                    {
                        haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                        it()
                    }
                },
            )
            .padding(4.dp),
    ) {
        Box(
            modifier = Modifier
                .fillMaxWidth()
                .aspectRatio(MangaCover.Book.ratio)
                .shadow(3.dp, shape, clip = false)
                .clip(shape)
                .border(
                    if (selected) 2.dp else 0.5.dp,
                    if (selected) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.primary.copy(0.1f),
                    shape,
                ),
        ) {
            NovelCover(cover, title, Modifier.fillMaxSize(), catalog)
            if (pinned) {
                BadgeGroup(modifier = Modifier.padding(5.dp).align(Alignment.TopStart)) { PinnedBadge(true) }
            }
            if (badge != null) {
                BadgeGroup(
                    modifier = Modifier
                        .padding(5.dp)
                        .align(Alignment.TopEnd)
                        .semantics { badgeDescription?.let { contentDescription = it } },
                ) {
                    Badge(text = badge)
                }
            }
            if (progress > 0f) {
                MediaProgressBar(
                    progress = progress,
                    modifier = Modifier.align(Alignment.BottomCenter).padding(horizontal = 6.dp, vertical = 6.dp),
                )
            }
        }
        Text(
            text = title,
            fontSize = 12.sp,
            lineHeight = 16.sp,
            minLines = 2,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            style = MaterialTheme.typography.titleSmall,
            modifier = Modifier.padding(top = 6.dp, start = 2.dp, end = 2.dp),
        )
        if (caption != null) {
            Text(
                text = caption,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
                modifier = Modifier.padding(start = 2.dp, end = 2.dp, top = 2.dp),
            )
        }
    }
}

/** Skeleton cards while a grid loads. */
@Composable
fun NovelSkeletonCell(modifier: Modifier = Modifier) {
    Column(modifier.padding(4.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        Box(
            Modifier
                .fillMaxWidth()
                .aspectRatio(MangaCover.Book.ratio)
                .clip(RoundedCornerShape(8.dp))
                .background(MaterialTheme.colorScheme.surfaceContainerHigh),
        )
        Box(
            Modifier
                .fillMaxWidth(0.8f)
                .padding(horizontal = 2.dp)
                .aspectRatio(8f)
                .clip(RoundedCornerShape(4.dp))
                .background(MaterialTheme.colorScheme.surfaceContainerHigh),
        )
    }
}

/**
 * A failed plugin call: the message and Retry. A browser check is never solved for the user: "Open in web view" opens
 * the app's WebView on the plugin's [site], and coming back tells the plugin the check was passed ([onPassed]) and
 * retries.
 */
@Composable
fun NovelErrorState(
    error: Throwable,
    site: String?,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
    onPassed: suspend (host: String, userAgent: String?) -> Unit = { _, _ -> },
) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    var pendingHost by rememberSaveable { mutableStateOf<String?>(null) }

    // An event effect, not a resume effect: setting the host must not fire it before the WebView opens.
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        pendingHost?.let { host ->
            pendingHost = null
            scope.launch {
                onPassed(host, context.webViewUserAgent())
                onRetry()
            }
        }
    }

    val checkUrl = (error as? NovelRuntimeException.Challenge)?.let { it.url ?: site }?.takeIf { it.isNotBlank() }
    EmptyScreen(
        message = error.message?.takeIf { it.isNotBlank() } ?: stringResource(MR.strings.media_error_generic),
        icon = MaterialSymbols.Rounded.Error,
        modifier = modifier,
        actions = listOfNotNull(
            checkUrl?.let { url ->
                EmptyScreenAction(MR.strings.action_open_in_web_view, MaterialSymbols.Rounded.Public) {
                    val host = runCatching { java.net.URI(url).host }.getOrNull().orEmpty()
                    pendingHost = host
                    navigator.push(WebViewScreen(url, host))
                }
            },
            EmptyScreenAction(MR.strings.action_retry, MaterialSymbols.Rounded.Refresh, onRetry),
        ),
    )
}

/**
 * A scrolling row that reaches the screen edges although its parent pads its content by [inset]: it measures wider
 * by that padding on both sides. Pad the row's own content by at least [inset] so the first item still lines up.
 */
fun Modifier.scrollBleed(inset: Dp): Modifier = layout { measurable, constraints ->
    val extra = inset.roundToPx() * 2
    val placeable = measurable.measure(
        constraints.copy(minWidth = constraints.maxWidth + extra, maxWidth = constraints.maxWidth + extra),
    )
    layout(constraints.maxWidth, placeable.height) { placeable.place(-extra / 2, 0) }
}
