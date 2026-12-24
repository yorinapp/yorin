package mihon.feature.novels.ui

import android.text.format.DateFormat
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.sizeIn
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ProvideTextStyle
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.blur
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontFamily
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.Dp
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.manga.components.DotSeparatorText
import eu.kanade.tachiyomi.util.system.copyToClipboard
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaProgressBar
import mihon.feature.novels.NovelContents
import mihon.feature.novels.NovelDetailLogic
import mihon.feature.novels.NovelPageState
import mihon.feature.novels.NovelReadingMath
import mihon.feature.novels.details.CatalogCover
import mihon.feature.novels.details.DetailsView
import mihon.feature.novels.details.EntryFields
import mihon.feature.novels.details.NovelDetailsFill
import mihon.feature.titlepage.TitleAction
import mihon.feature.titlepage.TitleActionBar
import mihon.feature.titlepage.TitleBarButton
import mihon.feature.titlepage.TitlePageLayout
import mihon.feature.titlepage.shownIn
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Favorite
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import mihon.icons.materialsymbols.rounded.Person
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Schedule
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.rounded.Sync
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import mihon.icons.materialsymbols.roundedfilled.Favorite
import mihon.icons.materialsymbols.roundedfilled.PlayArrow
import shiori.domain.novel.model.NovelChapter
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.readableAccent
import tachiyomi.presentation.core.util.clickableNoIndication
import tachiyomi.presentation.core.util.secondaryItemAlpha
import java.util.Date

/** What the hero says in its meta line, beside the author: only the parts that are known. */
internal fun heroFacts(
    rating: Double?,
    ratingCount: Long?,
    year: Int?,
    pages: Long?,
): List<String> = listOfNotNull(
    rating?.let { "★ " + "%.1f".format(it) + (ratingCount?.let { n -> " (%,d)".format(n) } ?: "") },
    year?.toString(),
    pages?.takeIf { it > 0 }?.let { "$it p." },
)

/** The manga title page's head: the cover blurred as a backdrop, the cover beside the title, author, status and facts. */
@Composable
internal fun NovelInfoBox(
    state: NovelDetailViewModel.State,
    contentsRows: List<NovelContents.Row>,
    appBarPadding: Dp,
    onSearch: (String) -> Unit,
    modifier: Modifier = Modifier,
) {
    val novel = state.novel ?: return
    val page = state.page ?: return
    val context = LocalContext.current
    val cover = remember(novel) { context.appGraph.novelFiles.cover(novel) }
    val linked = state.details as? DetailsView.Linked
    val catalogFirst = remember(novel.sourceId) { context.appGraph.novelCatalogCovers.isCatalogFirst(novel.sourceId) }
    val catalogCover = CatalogCover(catalogFirst, linked?.details?.coverUrl, pending = state.details == null)
    val details = linked?.details
    val sections = if (page.contents == NovelPageState.Contents.TOC) contentsRows.size else state.chapters.size
    val totalMinutes = contentsTotalMinutes(state)
    val facts = heroFacts(details?.rating, details?.ratingCount, details?.year, details?.pages) +
        listOfNotNull(
            if (sections > 0 && page.chapterList) {
                if (page.contents == NovelPageState.Contents.TOC) {
                    pluralStringResource(MR.plurals.novels_sections_count, sections, sections)
                } else {
                    pluralStringResource(MR.plurals.novels_chapters_count, sections, sections)
                }
            } else {
                null
            },
            totalMinutes?.let { stringResource(MR.strings.novels_about_time, totalText(it)) },
        )
    val background = MaterialTheme.colorScheme.background
    val dark = background.luminance() < 0.5f
    Box(modifier = modifier.fillMaxWidth()) {
        if (cover != null) {
            AsyncImage(
                model = cover,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .matchParentSize()
                    .drawWithContent {
                        drawContent()
                        drawRect(
                            brush = Brush.verticalGradient(
                                0f to background.copy(alpha = 0.15f),
                                0.55f to background.copy(alpha = 0.35f),
                                1f to background,
                            ),
                        )
                    }
                    .blur(18.dp)
                    .alpha(if (dark) 0.45f else 0.4f),
            )
        } else {
            Box(
                Modifier
                    .matchParentSize()
                    .background(Brush.verticalGradient(listOf(background.copy(alpha = 0.35f), background))),
            )
        }
        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface) {
            Row(
                modifier = Modifier
                    .fillMaxWidth()
                    .padding(start = 16.dp, top = appBarPadding + 16.dp, end = 16.dp),
                horizontalArrangement = Arrangement.spacedBy(16.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                NovelCover(
                    cover,
                    novel.title,
                    Modifier
                        .width(118.dp)
                        .align(Alignment.Top)
                        .shadow(8.dp, RoundedCornerShape(8.dp)),
                    catalogCover,
                )
                Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
                    val title = novel.title
                    Text(
                        text = title.ifBlank { stringResource(MR.strings.unknown_title) },
                        style = MaterialTheme.typography.titleLarge.copy(fontWeight = FontWeight.Bold),
                        maxLines = 4,
                        overflow = TextOverflow.Ellipsis,
                        modifier = Modifier.clickableNoIndication(
                            onLongClick = { if (title.isNotBlank()) context.copyToClipboard(title, title) },
                            onClick = { if (title.isNotBlank()) onSearch(title) },
                        ),
                    )
                    details?.series?.let { series ->
                        Text(
                            text = listOfNotNull(series.name, series.position?.let { "#$it" }).joinToString(" · "),
                            style = MaterialTheme.typography.bodyMedium,
                            maxLines = 2,
                            overflow = TextOverflow.Ellipsis,
                            modifier = Modifier.secondaryItemAlpha(),
                        )
                    }
                    Spacer(Modifier.height(2.dp))
                    val author = novel.author
                    Row(
                        modifier = Modifier.secondaryItemAlpha(),
                        horizontalArrangement = Arrangement.spacedBy(MaterialTheme.padding.extraSmall),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Icon(MaterialSymbols.Rounded.Person, null, Modifier.size(16.dp))
                        Text(
                            text = author?.takeIf { it.isNotBlank() } ?: stringResource(MR.strings.unknown_author),
                            style = MaterialTheme.typography.titleSmall,
                            modifier = Modifier.clickableNoIndication(
                                onLongClick = { if (!author.isNullOrBlank()) context.copyToClipboard(author, author) },
                                onClick = { if (!author.isNullOrBlank()) onSearch(author) },
                            ),
                        )
                    }
                    Spacer(Modifier.height(2.dp))
                    Row(modifier = Modifier.secondaryItemAlpha(), verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            imageVector = MaterialSymbols.Rounded.Schedule,
                            contentDescription = null,
                            modifier = Modifier.padding(end = 4.dp).size(16.dp),
                        )
                        ProvideTextStyle(MaterialTheme.typography.bodyMedium) {
                            Text(
                                text = novelStatusLabel(novel.status) ?: stringResource(MR.strings.unknown),
                                overflow = TextOverflow.Ellipsis,
                                maxLines = 1,
                            )
                            DotSeparatorText()
                            Text(
                                text = page.badge ?: novel.kind.label(),
                                overflow = TextOverflow.Ellipsis,
                                maxLines = 1,
                            )
                        }
                    }
                    if (facts.isNotEmpty()) {
                        Text(
                            text = facts.joinToString(" · "),
                            style = MaterialTheme.typography.bodyMedium,
                            modifier = Modifier.secondaryItemAlpha(),
                        )
                    }
                }
            }
        }
    }
}

/** The title page's button bar: library, tracking, web view, share and download, as the book layout arranges them. */
@Composable
internal fun NovelActionRow(
    layout: TitlePageLayout,
    favorite: Boolean,
    trackingCount: Int,
    onAddToLibrary: () -> Unit,
    onEditCategory: () -> Unit,
    onTracking: () -> Unit,
    onWebView: (() -> Unit)?,
    onShare: (() -> Unit)?,
    onDownload: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    val available = buildMap {
        put(
            TitleAction.LIBRARY,
            TitleBarButton(
                action = TitleAction.LIBRARY,
                label = stringResource(if (favorite) MR.strings.in_library else MR.strings.add_to_library),
                icon = if (favorite) MaterialSymbols.RoundedFilled.Favorite else MaterialSymbols.Rounded.Favorite,
                on = favorite,
                onLongClick = onEditCategory,
                onClick = onAddToLibrary,
            ),
        )
        put(
            TitleAction.TRACKING,
            TitleBarButton(
                action = TitleAction.TRACKING,
                label = if (trackingCount == 0) {
                    stringResource(MR.strings.manga_tracking_tab)
                } else {
                    pluralStringResource(MR.plurals.num_trackers, count = trackingCount, trackingCount)
                },
                icon = if (trackingCount == 0) MaterialSymbols.Rounded.Sync else MaterialSymbols.Rounded.Check,
                on = trackingCount > 0,
                onClick = onTracking,
            ),
        )
        if (onWebView != null) {
            put(
                TitleAction.WEB_VIEW,
                TitleBarButton(
                    action = TitleAction.WEB_VIEW,
                    label = stringResource(MR.strings.action_web_view),
                    icon = MaterialSymbols.Rounded.Public,
                    onClick = onWebView,
                ),
            )
        }
        if (onShare != null) {
            put(
                TitleAction.SHARE,
                TitleBarButton(
                    action = TitleAction.SHARE,
                    label = stringResource(MR.strings.action_share),
                    icon = MaterialSymbols.Rounded.Share,
                    onClick = onShare,
                ),
            )
        }
        if (onDownload != null) {
            put(
                TitleAction.DOWNLOAD,
                TitleBarButton(
                    action = TitleAction.DOWNLOAD,
                    label = stringResource(MR.strings.manga_download),
                    icon = MaterialSymbols.Rounded.Download,
                    onClick = onDownload,
                ),
            )
        }
    }
    TitleActionBar(layout, layout.shownIn(available), modifier)
}

/**
 * iOS's primary button under the title page's header: a full-width accent capsule (Read, Continue, Download & read).
 * While a book downloads it is disabled and shows the progress ([downloading], [percent] when the size is known).
 */
@Composable
internal fun NovelPrimaryButton(
    text: String,
    enabled: Boolean,
    downloading: Boolean,
    percent: Int?,
    onClick: () -> Unit,
) {
    val colors = MaterialTheme.colorScheme
    Button(
        onClick = onClick,
        enabled = enabled && !downloading,
        shape = CircleShape,
        colors = ButtonDefaults.buttonColors(
            disabledContainerColor = colors.primary.copy(alpha = if (downloading) 0.85f else 0.38f),
            disabledContentColor = colors.onPrimary.copy(alpha = if (downloading) 1f else 0.6f),
        ),
        modifier = Modifier
            .fillMaxWidth()
            .heightIn(min = 54.dp)
            .padding(horizontal = 16.dp, vertical = 4.dp),
    ) {
        if (downloading) {
            if (percent != null) {
                CircularProgressIndicator(
                    progress = { percent / 100f },
                    modifier = Modifier.size(20.dp),
                    strokeWidth = 2.dp,
                    color = colors.onPrimary,
                    trackColor = colors.onPrimary.copy(alpha = 0.3f),
                )
            } else {
                CircularProgressIndicator(
                    modifier = Modifier.size(20.dp),
                    strokeWidth = 2.dp,
                    color = colors.onPrimary,
                    trackColor = colors.onPrimary.copy(alpha = 0.3f),
                )
            }
        } else {
            Icon(
                imageVector = MaterialSymbols.RoundedFilled.PlayArrow,
                contentDescription = null,
                modifier = Modifier.size(22.dp),
            )
        }
        Spacer(Modifier.width(10.dp))
        Text(
            text = text,
            style = MaterialTheme.typography.titleMedium,
            fontWeight = FontWeight.Bold,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** The progress bar and the "42% · Chapter 3 of 9 · 2 h left" line of a novel that was started. */
@Composable
internal fun NovelProgressLine(state: NovelDetailViewModel.State, resume: NovelChapter?) {
    val page = state.page ?: return
    if (!NovelDetailLogic.hasStarted(state.chapters)) return
    val progress = NovelDetailLogic.progress(state.chapters)
    val left = NovelReadingMath.timeLeft(NovelDetailLogic.minutesLeft(state.chapters, state.wordsPerMinute))
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp)) {
        MediaProgressBar(
            progress = progress.toFloat(),
            modifier = Modifier.background(MaterialTheme.colorScheme.surfaceContainerHighest, CircleShape),
            height = 4.dp,
        )
        val position = state.chapters.indexOf(resume).takeIf { it >= 0 }?.let { it + 1 }
        Text(
            text = listOfNotNull(
                "${NovelReadingMath.percent(progress)}%",
                position?.let {
                    stringResource(
                        if (page.isBook) MR.strings.novels_progress_section else MR.strings.novels_progress_chapter,
                        it,
                        state.chapters.size,
                    )
                },
                left.text(),
            ).joinToString(" · "),
            style = MaterialTheme.typography.labelMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(top = 4.dp),
        )
    }
}

@Composable
internal fun primaryLabel(
    primary: NovelPageState.Primary,
    resume: NovelChapter?,
    started: Boolean,
    finished: Boolean,
    book: Boolean,
    rows: List<NovelContents.Row>,
): String = when (primary) {
    NovelPageState.Primary.OPEN_EXTERNAL -> stringResource(MR.strings.novels_open_in_other_app)
    NovelPageState.Primary.IMPORT_AGAIN -> stringResource(MR.strings.novels_import_again)
    NovelPageState.Primary.BOOK_FILES -> stringResource(MR.strings.novels_download_and_read)
    NovelPageState.Primary.OPEN_PDF -> stringResource(
        if (started) MR.strings.novels_continue else MR.strings.novels_read,
    )
    else -> when {
        finished -> stringResource(MR.strings.novels_read_again)
        resume == null -> stringResource(if (started) MR.strings.novels_continue else MR.strings.novels_start)
        book -> {
            // A book names its own chapter ("Continue · The Bell"), a web novel its number.
            val name = rows.firstOrNull { it.current }?.rowTitle() ?: resume.name
            stringResource(if (started) MR.strings.novels_continue_named else MR.strings.novels_start_named, name)
        }
        else -> {
            val number = mihon.feature.novels.NovelChapterNaming.displayNumber(resume.number, isBook = false)
            when {
                number != null -> stringResource(
                    if (started) MR.strings.novels_continue_chapter else MR.strings.novels_start_chapter,
                    number,
                )
                else -> stringResource(if (started) MR.strings.novels_continue else MR.strings.novels_start)
            }
        }
    }
}

@Composable
internal fun NovelContents.Row.rowTitle(): String =
    section?.let { stringResource(MR.strings.novels_section_n, it) } ?: title

/** Total reading minutes of a book's contents, or of a web novel's chapters at the pace; null when unknown. */
private fun contentsTotalMinutes(state: NovelDetailViewModel.State): Int? {
    if (state.page?.isBook == true) {
        val words = state.bookWords.values.sum()
        return words.takeIf { it > 0 }?.let {
            NovelReadingMath.minutes(it.toDouble(), state.wordsPerMinute).toInt().coerceAtLeast(1)
        }
    }
    if (state.chapters.isEmpty()) return null
    return NovelDetailLogic.minutesLeft(
        state.chapters.map {
            it.copy(read = false, progress = 0.0)
        },
        state.wordsPerMinute,
    )
        .toInt().takeIf { it > 0 }
}

@Composable
internal fun totalText(minutes: Int): String = when {
    minutes < 60 -> stringResource(MR.strings.novels_total_minutes, minutes)
    else -> {
        val hours = minutes / 60
        val rest = minutes % 60
        if (hours >= 10 || rest < 5) {
            stringResource(MR.strings.novels_total_hours_about, hours + if (rest >= 30 && hours >= 10) 1 else 0)
        } else {
            stringResource(MR.strings.novels_total_hours_minutes, hours, rest)
        }
    }
}

/** One line of a book's Contents: read state, title (indented by level), estimated minutes; the current one barred. */
@Composable
internal fun NovelContentRow(row: NovelContents.Row, onClick: (() -> Unit)?, modifier: Modifier = Modifier) {
    val accent = novelAccentText()
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    val heading = row.chapterId == null
    val dim = if (row.readState == NovelContents.ReadState.READ && !row.current) 0.55f else 1f
    Row(
        modifier = modifier
            .fillMaxWidth()
            .heightIn(min = 48.dp)
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .padding(end = 16.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Box(
            Modifier
                .width(3.dp)
                .height(28.dp)
                .background(if (row.current) accent else Color.Transparent, RoundedCornerShape(2.dp)),
        )
        Box(Modifier.width((13 + (row.level - 1) * 16).dp))
        Box(Modifier.size(22.dp), contentAlignment = Alignment.Center) {
            when {
                row.readState == NovelContents.ReadState.READ -> Icon(
                    MaterialSymbols.RoundedFilled.CheckCircle,
                    stringResource(MR.strings.novels_read),
                    tint = muted,
                    modifier = Modifier.size(18.dp),
                )
                row.readState == NovelContents.ReadState.CURRENT && !heading -> Box(
                    Modifier.size(9.dp).background(accent, CircleShape),
                )
            }
        }
        Text(
            text = row.rowTitle(),
            style = if (heading) MaterialTheme.typography.titleSmall else MaterialTheme.typography.bodyLarge,
            color = (if (heading) muted else MaterialTheme.colorScheme.onSurface).copy(alpha = dim),
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            modifier = Modifier.weight(1f).padding(start = 8.dp, end = 8.dp),
        )
        if (row.readState == NovelContents.ReadState.CURRENT && !heading) {
            Text(
                "${NovelReadingMath.percent(row.progress)}%",
                style = MaterialTheme.typography.labelMedium,
                color = accent,
                modifier = Modifier.padding(end = 8.dp),
            )
        }
        row.minutes?.let {
            Text(
                stringResource(MR.strings.novels_minutes_short, it),
                style = MaterialTheme.typography.labelMedium,
                color = muted,
            )
        }
    }
}

/** A card of the title page's side: a title and rows of label and value. */
@Composable
internal fun NovelSideCard(title: String, modifier: Modifier = Modifier, content: @Composable () -> Unit) {
    Column(
        modifier = modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp, vertical = 8.dp)
            .clip(RoundedCornerShape(14.dp))
            .background(MaterialTheme.colorScheme.surfaceContainer)
            .padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(8.dp),
    ) {
        Text(title, style = MaterialTheme.typography.titleSmall)
        content()
    }
}

@Composable
internal fun CardRow(label: String, value: String, onClick: (() -> Unit)? = null) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .let { if (onClick != null) it.clickable(onClick = onClick) else it }
            .semantics(mergeDescendants = true) { contentDescription = "$label $value" },
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(label, style = MaterialTheme.typography.bodyMedium, color = MaterialTheme.colorScheme.onSurfaceVariant)
        Text(
            value,
            style = MaterialTheme.typography.bodyMedium,
            color = if (onClick != null) novelAccentText() else MaterialTheme.colorScheme.onSurface,
            modifier = Modifier.padding(start = 12.dp),
        )
    }
}

/** "Your reading": when it was started and last read, and the bookmarks and highlights (each opens the reader). */
@Composable
internal fun NovelYourReading(
    state: NovelDetailViewModel.State,
    onOpenBookmarks: () -> Unit,
    onOpenHighlights: () -> Unit,
) {
    val context = LocalContext.current
    val started = state.chapters.map { it.lastRead }.filter { it > 0 }.minOrNull()
    val last = state.chapters.maxOfOrNull { it.lastRead }?.takeIf { it > 0 }
    val format = remember(context) { DateFormat.getMediumDateFormat(context) }
    NovelSideCard(stringResource(MR.strings.novels_your_reading)) {
        started?.let { CardRow(stringResource(MR.strings.novels_reading_started), format.format(Date(it))) }
        last?.let { CardRow(stringResource(MR.strings.novels_reading_last), format.format(Date(it))) }
        CardRow(
            stringResource(MR.strings.novels_bookmarks),
            state.bookmarkCount.toString(),
            onClick = onOpenBookmarks.takeIf { state.bookmarkCount > 0 },
        )
        CardRow(
            stringResource(MR.strings.novels_highlights),
            state.highlightCount.toString(),
            onClick = onOpenHighlights.takeIf { state.highlightCount > 0 },
        )
    }
}

/** The merged catalog fields used by [NovelAbout] and the Details card, computed once per state. */
@Composable
internal fun rememberMerged(state: NovelDetailViewModel.State): mihon.feature.novels.details.MergedDetails? {
    val novel = state.novel ?: return null
    val context = LocalContext.current
    val linked = state.details as? DetailsView.Linked
    return remember(novel, linked) {
        NovelDetailsFill.merge(
            EntryFields(novel.description, novel.genre, novel.coverUrl),
            linked?.details,
            AndroidDetailsWords(context),
        )
    }
}
