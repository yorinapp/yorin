package mihon.feature.suggestions

import androidx.compose.animation.core.RepeatMode
import androidx.compose.animation.core.animateFloat
import androidx.compose.animation.core.infiniteRepeatable
import androidx.compose.animation.core.rememberInfiniteTransition
import androidx.compose.animation.core.tween
import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.scale
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import coil3.compose.AsyncImage
import coil3.request.ImageRequest
import coil3.request.crossfade
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.LocalIsTv

private val CardWidth = 84.dp
private val CoverHeight = 118.dp
private val CoverShape = RoundedCornerShape(8.dp)
private val Placeholder = Color(0x1F888888)

/** A provider's short mark on a Recommended card ("AL", "MU", "MAL"). */
@Composable
fun providerMark(provider: Suggestions.Provider): String = stringResource(
    when (provider) {
        Suggestions.Provider.ANILIST -> MR.strings.suggestions_provider_mark_anilist
        Suggestions.Provider.MANGAUPDATES -> MR.strings.suggestions_provider_mark_mangaupdates
        Suggestions.Provider.MYANIMELIST -> MR.strings.suggestions_provider_mark_myanimelist
    },
)

@Composable
fun providerName(provider: Suggestions.Provider): String = stringResource(
    when (provider) {
        Suggestions.Provider.ANILIST -> MR.strings.suggestions_provider_anilist
        Suggestions.Provider.MANGAUPDATES -> MR.strings.suggestions_provider_mangaupdates
        Suggestions.Provider.MYANIMELIST -> MR.strings.suggestions_provider_myanimelist
    },
)

/** On a TV the focused card gets a white ring and a slight zoom; elsewhere it is plain. */
@Composable
fun Modifier.tvFocus(shape: androidx.compose.ui.graphics.Shape): Modifier {
    if (!LocalIsTv.current) return this
    var focused by remember { mutableStateOf(false) }
    return this
        .onFocusChanged { focused = it.isFocused }
        .scale(if (focused) 1.06f else 1f)
        .border(if (focused) 3.dp else 0.dp, if (focused) Color.White else Color.Transparent, shape)
}

/** A cover that fades in over its placeholder, so a loaded row never pops. */
@Composable
fun SuggestionCover(url: String?, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    Box(modifier.clip(CoverShape).background(Placeholder)) {
        if (url != null) {
            AsyncImage(
                model = remember(url) { ImageRequest.Builder(context).data(url).crossfade(300).build() },
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.fillMaxSize(),
            )
        }
    }
}

/** One card: cover, title (two lines) and, on Recommended, the provider marks. */
@OptIn(ExperimentalFoundationApi::class)
@Composable
fun SuggestionCard(
    title: String,
    cover: String?,
    marks: String?,
    inLibrary: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    onLongClick: (() -> Unit)? = null,
    width: androidx.compose.ui.unit.Dp = CardWidth,
) {
    Column(
        modifier = modifier
            .width(width)
            .tvFocus(RoundedCornerShape(10.dp))
            .combinedClickable(role = Role.Button, onLongClick = onLongClick, onClick = onClick),
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box {
            SuggestionCover(cover, Modifier.width(width).height(width * (CoverHeight / CardWidth)))
            if (inLibrary) {
                Text(
                    text = stringResource(MR.strings.suggestions_in_library),
                    color = Color.White,
                    fontSize = 10.sp,
                    fontWeight = FontWeight.SemiBold,
                    modifier = Modifier
                        .padding(6.dp)
                        .clip(RoundedCornerShape(6.dp))
                        .background(Color.Black.copy(alpha = 0.6f))
                        .padding(horizontal = 6.dp, vertical = 2.dp),
                )
            }
        }
        Text(
            text = title,
            fontSize = 12.sp,
            lineHeight = 15.sp,
            fontWeight = FontWeight.Medium,
            maxLines = 2,
            overflow = TextOverflow.Ellipsis,
            color = MaterialTheme.colorScheme.onBackground,
        )
        if (marks != null) {
            Text(
                text = marks,
                fontSize = 10.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.primary,
            )
        }
    }
}

/** Skeleton cards instead of a spinner. */
@Composable
fun SuggestionSkeletonRow() {
    val pulse by rememberInfiniteTransition(label = "skeleton").animateFloat(
        initialValue = 0.35f,
        targetValue = 0.7f,
        animationSpec = infiniteRepeatable(tween(800), RepeatMode.Reverse),
        label = "alpha",
    )
    Row(
        modifier = Modifier.padding(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        repeat(5) {
            Column(Modifier.width(CardWidth).alpha(pulse), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                Box(Modifier.width(CardWidth).height(CoverHeight).clip(CoverShape).background(Placeholder))
                Box(
                    Modifier.width(
                        CardWidth - 12.dp,
                    ).height(10.dp).clip(RoundedCornerShape(5.dp)).background(Placeholder),
                )
            }
        }
    }
}

@Composable
fun SuggestionRowHeader(title: String, subtitle: String, onSeeAll: (() -> Unit)?) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp, bottom = 8.dp),
        verticalAlignment = Alignment.Bottom,
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Column(Modifier.weight(1f)) {
            Text(
                title,
                fontSize = 16.sp,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.onBackground,
            )
            Text(
                subtitle,
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        if (onSeeAll != null) {
            TextButton(onClick = onSeeAll, modifier = Modifier.tvFocus(RoundedCornerShape(20.dp))) {
                Text(stringResource(MR.strings.suggestions_see_all), fontSize = 14.sp)
                Icon(MaterialSymbols.Rounded.ChevronRight, contentDescription = null, modifier = Modifier.size(16.dp))
            }
        }
    }
}

/** The one-line answer of an empty or failed row, with Retry when it failed. */
@Composable
fun SuggestionNote(text: String, onRetry: (() -> Unit)? = null) {
    Row(
        modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(
            text = text,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.weight(1f).padding(vertical = 8.dp),
        )
        if (onRetry != null) {
            TextButton(onClick = onRetry, modifier = Modifier.tvFocus(RoundedCornerShape(20.dp))) {
                Text(stringResource(MR.strings.action_retry))
            }
        }
    }
}

/** The failed providers of a partly answered Recommended row, one line with Retry. */
@Composable
fun providerFailureText(failed: List<Suggestions.Provider>): String =
    failed.map { stringResource(MR.strings.suggestions_provider_failed, providerName(it)) }.joinToString(", ")

@Composable
fun SuggestionCardsRow(content: androidx.compose.foundation.lazy.LazyListScope.() -> Unit) {
    LazyRow(
        contentPadding = PaddingValues(horizontal = 20.dp),
        horizontalArrangement = Arrangement.spacedBy(10.dp),
        content = content,
    )
}

@Composable
fun RowSpacer() = Spacer(Modifier.height(16.dp))

@Composable
fun SourceCardsRow(
    cards: List<SourceCard>,
    marks: LibraryMarks,
    sourceId: Long,
    onOpen: (SourceCard) -> Unit,
    onAdd: ((SourceCard) -> Unit)?,
    onSearchAll: (SourceCard) -> Unit,
) {
    SuggestionCardsRow {
        items(cards, key = { it.url }) { card ->
            SourceSuggestionCard(card, marks.source(sourceId, card), onOpen, onAdd, onSearchAll)
        }
    }
}

/** A From <source> card; a long press opens the menu: add to library, open, search all sources. */
@Composable
fun SourceSuggestionCard(
    card: SourceCard,
    inLibrary: Boolean,
    onOpen: (SourceCard) -> Unit,
    onAdd: ((SourceCard) -> Unit)?,
    onSearchAll: (SourceCard) -> Unit,
    modifier: Modifier = Modifier,
    width: androidx.compose.ui.unit.Dp = CardWidth,
) {
    var menu by remember { mutableStateOf(false) }
    Box(modifier) {
        SuggestionCard(
            title = card.title,
            cover = card.cover,
            marks = null,
            inLibrary = inLibrary,
            onClick = { onOpen(card) },
            onLongClick = { menu = true },
            width = width,
        )
        DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
            if (!inLibrary && onAdd != null) {
                DropdownMenuItem(
                    text = { Text(stringResource(MR.strings.suggestions_add_to_library)) },
                    leadingIcon = { Icon(MaterialSymbols.Rounded.Add, contentDescription = null) },
                    onClick = {
                        menu = false
                        onAdd(card)
                    },
                )
            }
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.suggestions_open)) },
                leadingIcon = { Icon(MaterialSymbols.Rounded.Book, contentDescription = null) },
                onClick = {
                    menu = false
                    onOpen(card)
                },
            )
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.suggestions_search_all)) },
                leadingIcon = { Icon(MaterialSymbols.Rounded.Search, contentDescription = null) },
                onClick = {
                    menu = false
                    onSearchAll(card)
                },
            )
        }
    }
}

@Composable
fun RecommendedCardsRow(
    cards: List<RecommendedCard>,
    marks: LibraryMarks,
    english: Boolean,
    onOpen: (RecommendedCard) -> Unit,
) {
    val labels = Suggestions.Provider.entries.associateWith { providerMark(it) }
    SuggestionCardsRow {
        items(cards, key = { it.title + it.ids.toString() }) { card ->
            SuggestionCard(
                title = card.displayTitle(english),
                cover = card.cover,
                marks = card.providerList.joinToString(" · ") { labels.getValue(it) },
                inLibrary = marks.recommended(card),
                onClick = { onOpen(card) },
            )
        }
    }
}
