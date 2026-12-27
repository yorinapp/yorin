package mihon.feature.novels.ui

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.drawWithContent
import androidx.compose.ui.graphics.drawscope.clipRect
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.novels.details.CatalogCover
import mihon.feature.novels.details.CatalogDetails
import mihon.feature.novels.details.DetailsRowKind
import mihon.feature.novels.details.DetailsView
import mihon.feature.novels.details.DetailsWords
import mihon.feature.novels.details.MergedDetails
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.roundedfilled.Star
import tachiyomi.core.common.i18n.pluralStringResource
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.i18n.stringResource

/** The Details block's texts, from string resources. */
class AndroidDetailsWords(private val context: Context) : DetailsWords {
    override fun label(kind: DetailsRowKind) = context.stringResource(
        when (kind) {
            DetailsRowKind.RATING -> MR.strings.novels_details_rating
            DetailsRowKind.PAGES -> MR.strings.novels_details_pages
            DetailsRowKind.FIRST_PUBLISHED -> MR.strings.novels_details_first_published
            DetailsRowKind.PUBLISHER -> MR.strings.novels_details_publisher
            DetailsRowKind.SERIES -> MR.strings.novels_details_series
            DetailsRowKind.ISBN -> MR.strings.novels_details_isbn
        },
    )

    override fun ratings(count: Long, formatted: String) =
        context.pluralStringResource(
            MR.plurals.novels_details_ratings,
            count.coerceAtMost(Int.MAX_VALUE.toLong()).toInt(),
            formatted,
        )

    override fun seriesAt(position: String, name: String) = context.stringResource(
        MR.strings.novels_details_series_at,
        position,
        name,
    )

    override fun seriesOnly(name: String) = context.stringResource(MR.strings.novels_details_series_only, name)

    override fun from(catalog: String) = context.stringResource(MR.strings.novels_details_from, catalog)
}

/**
 * Where a card's catalog cover stands, and the lookup that starts when the card appears (a lazy grid composes its
 * cards just before they scroll into view). Sources on "Source" cost nothing.
 */
@Composable
fun rememberCatalogCover(sourceId: Long, url: String, title: String): CatalogCover {
    val covers = LocalContext.current.appGraph.novelCatalogCovers
    val modes by covers.modes.collectAsState()
    val all by covers.found.collectAsState()
    val first = sourceId.toString() in modes
    LaunchedEffect(first, sourceId, url) { if (first) covers.visible(sourceId, url, title) }
    return covers.cover(sourceId, url, all, first)
}

private val HalfClip = Modifier.drawWithContent {
    clipRect(right = size.width / 2) { this@drawWithContent.drawContent() }
}

@Composable
private fun Stars(full: Int, half: Boolean) {
    Row(horizontalArrangement = Arrangement.spacedBy(2.dp)) {
        repeat(5) { index ->
            val on = index < full
            Box {
                Icon(
                    MaterialSymbols.RoundedFilled.Star,
                    null,
                    tint = MaterialTheme.colorScheme.surfaceContainerHighest,
                    modifier = Modifier.size(18.dp),
                )
                if (on || (half && index == full)) {
                    Icon(
                        MaterialSymbols.RoundedFilled.Star,
                        null,
                        tint = novelAccentText(),
                        modifier = Modifier.size(18.dp).then(if (on) Modifier else HalfClip),
                    )
                }
            }
        }
    }
}

/** The Details block under the head: stars and rows, the catalog line; or its loading, none, unlinked and offline states. */
@Composable
fun NovelDetailsBlock(
    view: DetailsView?,
    merged: MergedDetails,
    onFind: () -> Unit,
    onRetry: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val muted = MaterialTheme.colorScheme.onSurfaceVariant
    Column(modifier.fillMaxWidth().padding(top = 12.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
        when (view) {
            null -> repeat(3) {
                Box(
                    Modifier.fillMaxWidth(if (it == 0) 0.4f else 0.8f).heightIn(min = 14.dp)
                        .clip(RoundedCornerShape(4.dp)).background(MaterialTheme.colorScheme.surfaceContainerHigh),
                )
            }
            DetailsView.None, DetailsView.Unlinked -> {
                val message = if (view == DetailsView.None) {
                    MR.strings.novels_details_none
                } else {
                    MR.strings.novels_details_unlinked
                }
                Text(
                    stringResource(message),
                    style = MaterialTheme.typography.bodySmall,
                    color = muted,
                )
                TextButton(onClick = onFind) {
                    Text(stringResource(MR.strings.novels_details_find), color = novelAccentText())
                }
            }
            DetailsView.Offline -> Row(verticalAlignment = Alignment.CenterVertically) {
                Text(
                    stringResource(MR.strings.novels_details_offline),
                    style = MaterialTheme.typography.bodySmall,
                    color = muted,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onRetry) {
                    Text(stringResource(MR.strings.action_retry), color = novelAccentText())
                }
            }
            is DetailsView.Linked -> {
                merged.stars?.let { Stars(it.full, it.half) }
                merged.rows.forEachIndexed { index, row ->
                    if (index > 0) GroupedDivider()
                    Row(
                        Modifier.fillMaxWidth().padding(vertical = 4.dp),
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        Text(
                            row.label,
                            style = MaterialTheme.typography.bodyMedium,
                            color = muted,
                            modifier = Modifier.width(112.dp),
                        )
                        Text(row.value, style = MaterialTheme.typography.bodyMedium, modifier = Modifier.weight(1f))
                    }
                }
                val uri = LocalUriHandler.current
                val link = merged.sourceUrl
                merged.source?.let { source ->
                    Text(
                        text = source,
                        style = MaterialTheme.typography.labelLarge,
                        color = novelAccentText(),
                        modifier = Modifier.then(
                            if (link !=
                                null
                            ) {
                                Modifier.clickable { uri.openUri(link) }
                            } else {
                                Modifier
                            },
                        )
                            .padding(top = 4.dp),
                    )
                }
                val matched = if (view.manual) {
                    MR.strings.novels_details_matched_manual
                } else {
                    MR.strings.novels_details_matched_auto
                }
                Text(
                    stringResource(matched, view.details.title),
                    style = MaterialTheme.typography.labelSmall,
                    color = muted,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** "Find details" / "Change match": a search of this kind's catalogs, the likeliest first; Use this makes a manual link. */
@Composable
fun NovelFindDetailsSheet(
    sheet: NovelDetailViewModel.MatchSheet,
    currentId: String?,
    onSearch: (String) -> Unit,
    onChoose: (CatalogDetails) -> Unit,
    onDismiss: () -> Unit,
) {
    var text by remember { mutableStateOf(sheet.query) }
    // Typing searches after a short pause; the first search was started when the sheet opened.
    LaunchedEffect(text) {
        if (text != sheet.query) {
            delay(400)
            onSearch(text)
        }
    }
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 20.dp)) {
            Text(
                text = stringResource(MR.strings.novels_details_find),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            IosSearchField(
                query = text,
                onQueryChange = { text = it },
                placeholder = stringResource(MR.strings.novels_details_search_hint),
                onSearch = onSearch,
                modifier = Modifier.padding(horizontal = 4.dp),
            )
            if (sheet.failed.isNotEmpty() && !sheet.error) {
                val failed = sheet.failed.map { stringResource(MR.strings.novels_details_failed, it) }
                Text(
                    failed.joinToString(" "),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                )
            }
            when {
                sheet.loading -> Box(Modifier.fillMaxWidth().padding(24.dp), contentAlignment = Alignment.Center) {
                    CircularProgressIndicator(Modifier.size(28.dp), strokeWidth = 2.dp)
                }
                sheet.error -> Row(
                    Modifier.padding(horizontal = 20.dp),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    Text(
                        stringResource(MR.strings.novels_details_search_failed),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.weight(1f),
                    )
                    TextButton(onClick = { onSearch(text) }) {
                        Text(stringResource(MR.strings.action_retry), color = novelAccentText())
                    }
                }
                sheet.results.isEmpty() -> Text(
                    stringResource(MR.strings.novels_details_no_results),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 16.dp),
                )
                else -> LazyColumn(Modifier.heightIn(max = 420.dp)) {
                    items(sheet.results, key = { it.catalog.key + it.id }) { result ->
                        val current = result.id == currentId
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.spacedBy(12.dp),
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            NovelCover(result.coverUrl, result.title, Modifier.width(44.dp))
                            Column(Modifier.weight(1f)) {
                                Text(
                                    result.title,
                                    style = MaterialTheme.typography.titleSmall,
                                    maxLines = 2,
                                    overflow = TextOverflow.Ellipsis,
                                )
                                Text(
                                    listOfNotNull(
                                        result.authors.firstOrNull(),
                                        result.year?.toString(),
                                        result.catalog.label,
                                    )
                                        .joinToString(" · "),
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    maxLines = 1,
                                    overflow = TextOverflow.Ellipsis,
                                )
                            }
                            when {
                                sheet.choosing == result.id -> CircularProgressIndicator(
                                    Modifier.size(24.dp),
                                    strokeWidth = 2.dp,
                                )
                                current -> Text(
                                    stringResource(MR.strings.novels_details_current),
                                    style = MaterialTheme.typography.labelMedium,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                                else -> TextButton(onClick = { onChoose(result) }, enabled = sheet.choosing == null) {
                                    Text(stringResource(MR.strings.novels_details_use_this), color = novelAccentText())
                                }
                            }
                        }
                    }
                }
            }
        }
    }
}
