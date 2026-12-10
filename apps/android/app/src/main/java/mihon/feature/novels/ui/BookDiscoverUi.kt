package mihon.feature.novels.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyRow
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.dp
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LifecycleEventEffect
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AdaptiveSheet
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import mihon.feature.media.jellyfin.ui.SheetButton
import mihon.feature.novels.books.BookCopy
import mihon.feature.novels.books.CatalogBook
import mihon.feature.novels.books.CopyPlace
import mihon.feature.novels.opds.Gutenberg
import mihon.feature.novels.opds.OpdsException
import mihon.feature.novels.runtime.NovelRuntimeException
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSectionHeader

/** "Ada Example", "Ada Example and B. Other", "Ada Example, B. Other and 2 more". */
internal fun authorLine(authors: List<String>): String = when (authors.size) {
    0 -> ""
    1 -> authors[0]
    2 -> "${authors[0]} and ${authors[1]}"
    else -> "${authors[0]}, ${authors[1]} and ${authors.size - 2} more"
}

private fun CatalogBook.caption(): String? =
    listOfNotNull(authors.firstOrNull(), year?.toString()).joinToString(" · ").ifEmpty { null }

/** Shelf titles start on manga Browse's 16 dp gutter, like the covers. */
private val SHELF_TITLE_PADDING = 16.dp

/** Covers sit 4 dp inside their cell, so this puts them on the 16 dp edge of manga's source cards. */
private val SHELF_PADDING = PaddingValues(horizontal = 12.dp)

/** A titled row of catalogue books; a book opens its sheet. Nothing shows for a row that failed or came back empty. */
@Composable
fun BookRowSection(title: String, row: DiscoverRow<CatalogBook>, onOpen: (CatalogBook) -> Unit) {
    if (!row.loading && row.items.isEmpty()) return
    GroupedSectionHeader(title, horizontalPadding = SHELF_TITLE_PADDING)
    if (row.loading) {
        LazyRow(
            contentPadding = SHELF_PADDING,
            horizontalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            items(4) { NovelSkeletonCell(Modifier.width(112.dp)) }
        }
        return
    }
    LazyRow(contentPadding = SHELF_PADDING, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        items(row.items, key = { it.anilist ?: it.openLibrary ?: it.title }) { book ->
            NovelPosterCell(
                title = book.title,
                cover = book.coverUrl,
                caption = book.caption(),
                onClick = { onOpen(book) },
                modifier = Modifier.width(112.dp),
            )
        }
    }
}

/** Project Gutenberg's popular books: already a copy, so a book opens Gutenberg's own page for it. */
@Composable
fun GutenbergRow(row: DiscoverRow<Gutenberg.Entry>, onOpen: (Gutenberg.Entry) -> Unit) {
    if (!row.loading && row.items.isEmpty()) return
    GroupedSectionHeader(
        stringResource(MR.strings.novels_discover_gutenberg),
        horizontalPadding = SHELF_TITLE_PADDING,
    )
    LazyRow(contentPadding = SHELF_PADDING, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
        if (row.loading) {
            items(4) { NovelSkeletonCell(Modifier.width(112.dp)) }
        } else {
            items(row.items, key = { it.number }) { entry ->
                NovelPosterCell(
                    title = entry.title,
                    cover = Gutenberg.thumbnailUrl(entry.number),
                    caption = entry.author,
                    onClick = { onOpen(entry) },
                    modifier = Modifier.width(112.dp),
                )
            }
        }
    }
}

/**
 * A catalogue book: cover, title, authors, blurb, and "Find a copy": Project Gutenberg, every OPDS server and every
 * installed plugin are asked for the title, answers fill in as they come, and a copy is added from the place picked.
 */
@Composable
fun BookMetadataSheet(
    state: FindCopyViewModel.State,
    onFind: () -> Unit,
    onAdd: (BookCopy) -> Unit,
    onOpen: (Long) -> Unit,
    onDismiss: () -> Unit,
    onRetry: (CopyPlace) -> Unit = {},
    siteOf: (CopyPlace) -> String? = { null },
    onCheckPassed: (CopyPlace, host: String, userAgent: String?) -> Unit = { _, _, _ -> },
) {
    val book = state.book ?: return
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    // The place whose check is open in the web view (its source id, as the sheet is rebuilt when the web view closes)
    // and the host the check was on. An event effect, not a resume effect: setting them must not fire it early.
    var checking by rememberSaveable { mutableStateOf<Long?>(null) }
    var checkHost by rememberSaveable { mutableStateOf("") }
    LifecycleEventEffect(Lifecycle.Event.ON_RESUME) {
        val id = checking ?: return@LifecycleEventEffect
        checking = null
        state.places.firstOrNull { it.sourceId == id }?.let { onCheckPassed(it, checkHost, context.webViewUserAgent()) }
    }
    val passCheck = { place: CopyPlace, url: String ->
        checking = place.sourceId
        checkHost = runCatching { java.net.URI(url).host }.getOrNull().orEmpty()
        navigator.push(WebViewScreen(url, checkHost))
    }
    AdaptiveSheet(onDismissRequest = onDismiss, tabletMaxWidth = 600.dp) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Row(horizontalArrangement = Arrangement.spacedBy(14.dp)) {
                NovelCover(book.coverUrl, book.title, Modifier.width(96.dp))
                Column(verticalArrangement = Arrangement.spacedBy(4.dp), modifier = Modifier.weight(1f)) {
                    Text(book.title, style = MaterialTheme.typography.titleMedium)
                    authorLine(book.authors).takeIf { it.isNotEmpty() }?.let {
                        Text(
                            it,
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                        )
                    }
                    val lightNovel = stringResource(MR.strings.novels_book_light_novel)
                    val facts = listOfNotNull(
                        book.year?.toString(),
                        book.isbn?.let { "ISBN $it" },
                        lightNovel.takeIf { book.lightNovel },
                    ).joinToString(" · ")
                    if (facts.isNotEmpty()) {
                        Text(facts, style = MaterialTheme.typography.labelMedium, color = novelAccentText())
                    }
                }
            }
            Text(
                book.description ?: stringResource(MR.strings.novels_book_no_description),
                style = MaterialTheme.typography.bodyMedium,
                color = if (book.description == null) MaterialTheme.colorScheme.onSurfaceVariant else Color.Unspecified,
            )
            val looking = state.phase == FindCopyViewModel.Phase.LOOKING
            SheetButton(
                text = stringResource(
                    if (state.phase == FindCopyViewModel.Phase.IDLE) {
                        MR.strings.novels_find_copy
                    } else {
                        MR.strings.novels_find_copy_again
                    },
                ),
                enabled = !looking,
                busy = looking && state.copies.isEmpty(),
                onClick = onFind,
            )
            if (state.phase == FindCopyViewModel.Phase.IDLE) {
                Text(
                    stringResource(MR.strings.novels_find_copy_hint),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            } else {
                Copies(state, onAdd, onOpen, onRetry, siteOf, passCheck)
            }
        }
    }
}

@Composable
private fun Copies(
    state: FindCopyViewModel.State,
    onAdd: (BookCopy) -> Unit,
    onOpen: (Long) -> Unit,
    onRetry: (CopyPlace) -> Unit,
    siteOf: (CopyPlace) -> String?,
    onPassCheck: (CopyPlace, String) -> Unit,
) {
    if (state.phase == FindCopyViewModel.Phase.LOOKING) {
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp), verticalAlignment = Alignment.CenterVertically) {
            CircularProgressIndicator(Modifier.width(18.dp), strokeWidth = 2.dp)
            Text(
                stringResource(
                    MR.strings.novels_find_copy_looking,
                    state.places.size - state.waiting,
                    state.places.size,
                ),
                style = MaterialTheme.typography.bodySmall,
            )
        }
    }
    state.copies.forEach { copy ->
        CopyRow(copy, adding = state.adding == copy.key, busy = state.adding != null, onAdd, onOpen)
    }
    if (state.phase == FindCopyViewModel.Phase.DONE && state.copies.isEmpty()) {
        val failed = state.failures.map { it.first }
        val lookedIn = state.places.filter { it !in failed }.joinToString { it.name }
        Text(
            stringResource(MR.strings.novels_find_copy_none, lookedIn.ifEmpty { "-" }),
            style = MaterialTheme.typography.bodyMedium,
        )
        Text(
            stringResource(MR.strings.novels_find_copy_none_hint),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
    state.failures.forEach { (place, error) ->
        if (error is NovelRuntimeException.Blocked) {
            RefusedPlace(place, error, onRetry)
        } else if (error is NovelRuntimeException.Challenge) {
            CheckPlace(place, error, address = error.url ?: siteOf(place), onRetry, onPassCheck)
        } else {
            Text(
                "${place.name}: ${failureText(error)}",
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.error,
            )
        }
    }
    state.addError?.let {
        Text(failureText(it), style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.error)
    }
}

/** A place whose site asked for a browser check: "Pass the check" opens the web view, and the place is asked again. */
@Composable
private fun CheckPlace(
    place: CopyPlace,
    error: NovelRuntimeException.Challenge,
    address: String?,
    onRetry: (CopyPlace) -> Unit,
    onPassCheck: (CopyPlace, String) -> Unit,
) {
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            stringResource(MR.strings.novels_find_copy_check, place.name),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.error,
        )
        error.message?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (address != null) {
                OutlinedButton(onClick = { onPassCheck(place, address) }) {
                    Text(stringResource(MR.strings.novels_pass_check))
                }
            }
            OutlinedButton(onClick = { onRetry(place) }) { Text(stringResource(MR.strings.player_try_again)) }
        }
    }
}

/** A place whose site answered with its own block page: no check passes it, so Try again or the system browser. */
@Composable
private fun RefusedPlace(place: CopyPlace, error: NovelRuntimeException.Blocked, onRetry: (CopyPlace) -> Unit) {
    val uriHandler = LocalUriHandler.current
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        Text(
            stringResource(MR.strings.novels_find_copy_refused, place.name),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.error,
        )
        error.message?.takeIf { it.isNotBlank() }?.let {
            Text(it, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            OutlinedButton(onClick = { onRetry(place) }) { Text(stringResource(MR.strings.player_try_again)) }
            error.url?.let { url ->
                OutlinedButton(onClick = { runCatching { uriHandler.openUri(url) } }) {
                    Text(stringResource(MR.strings.action_open_in_browser))
                }
            }
        }
    }
}

@Composable
private fun failureText(error: Throwable): String =
    if (error is OpdsException || error is IllegalStateException) {
        catalogErrorMessage(error)
    } else {
        error.message?.takeIf { it.isNotBlank() } ?: stringResource(MR.strings.novels_catalog_error_generic)
    }

@Composable
private fun CopyRow(
    copy: BookCopy,
    adding: Boolean,
    busy: Boolean,
    onAdd: (BookCopy) -> Unit,
    onOpen: (Long) -> Unit,
) {
    Row(
        Modifier.fillMaxWidth(),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        NovelCover(copy.cover, copy.title, Modifier.width(40.dp))
        Column(Modifier.weight(1f)) {
            Text(copy.title, style = MaterialTheme.typography.bodyMedium, maxLines = 2)
            val line = listOfNotNull(
                copy.place.name,
                authorLine(copy.authors).ifEmpty { null },
                copy.formats.joinToString(" · ") { it.name }.ifEmpty { null },
            ).joinToString(" · ")
            Text(line, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
        }
        val novelId = copy.novelId
        if (novelId != null) {
            TextButton(onClick = { onOpen(novelId) }) { Text(stringResource(MR.strings.novels_book_open)) }
        } else if (adding) {
            CircularProgressIndicator(Modifier.width(20.dp), strokeWidth = 2.dp)
        } else {
            TextButton(enabled = copy.canAdd && !busy, onClick = { onAdd(copy) }) {
                Text(
                    stringResource(
                        if (copy.place.kind ==
                            CopyPlace.Kind.PLUGIN
                        ) {
                            MR.strings.novels_copy_add
                        } else {
                            MR.strings.novels_copy_download
                        },
                    ),
                )
            }
        }
    }
}
