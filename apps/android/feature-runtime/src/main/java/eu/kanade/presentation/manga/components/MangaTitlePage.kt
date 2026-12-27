package eu.kanade.presentation.manga.components

import androidx.compose.runtime.Composable
import androidx.compose.runtime.MutableState
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.platform.LocalContext
import coil3.request.ImageRequest
import coil3.request.crossfade
import mihon.feature.titlepage.TitleAction
import mihon.feature.titlepage.TitleMenuEntry
import mihon.feature.titlepage.TitlePageEditorSheet
import mihon.feature.titlepage.TitlePageKind
import mihon.feature.titlepage.TitlePageLayout
import mihon.feature.titlepage.TitlePreviewContent
import mihon.feature.titlepage.actionMenuEntry
import mihon.feature.titlepage.libraryMenuEntries
import mihon.feature.titlepage.rememberTitleLayout
import mihon.feature.titles.TitleKind
import mihon.feature.titles.displayTitle
import mihon.feature.titles.rememberTitleAliasState
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Person
import mihon.icons.materialsymbols.rounded.Public
import tachiyomi.domain.manga.model.Manga

/** The manga page's customizable chrome: its layout, what sits in the bar, the download menu and the editor sheet. */
@Stable
class MangaTitlePage(
    val layout: TitlePageLayout,
    val inBar: List<TitleAction>,
    val actionEntries: Map<TitleAction, List<TitleMenuEntry>>,
    private val preview: TitlePreviewContent,
    downloadMenuState: MutableState<Boolean>,
    customizingState: MutableState<Boolean>,
) {
    var downloadMenu by downloadMenuState
    var customizing by customizingState

    @Composable
    fun EditorSheet() {
        if (customizing) {
            TitlePageEditorSheet(TitlePageKind.MANGA, preview, onDismiss = { customizing = false })
        }
    }
}

/** The buttons the manga page can offer now: Share, Download and WebView only when the page has them. */
fun mangaBarAvailable(webView: Boolean, share: Boolean, download: Boolean): Set<TitleAction> = buildSet {
    add(TitleAction.LIBRARY)
    add(TitleAction.TRACKING)
    add(TitleAction.INTERVAL)
    add(TitleAction.NOTES)
    if (webView) add(TitleAction.WEB_VIEW)
    if (share) add(TitleAction.SHARE)
    if (download) add(TitleAction.DOWNLOAD)
}

@Composable
fun rememberMangaTitlePage(
    manga: Manga,
    sourceName: String,
    webView: Boolean,
    share: Boolean,
    download: Boolean,
    onAddToLibrary: () -> Unit,
    onEditCategory: (() -> Unit)?,
    onTracking: () -> Unit,
    onWebView: (() -> Unit)?,
    onEditInterval: (() -> Unit)?,
): MangaTitlePage {
    val layout = rememberTitleLayout(TitlePageKind.MANGA).layout
    val titles by rememberTitleAliasState()
    val shown = displayTitle(manga.title, TitleKind.MANGA)
    val context = LocalContext.current
    val details = buildList {
        add(MaterialSymbols.Rounded.Person to (manga.author?.takeIf { it.isNotBlank() } ?: ""))
        add(MaterialSymbols.Rounded.Public to sourceName)
    }.filter { it.second.isNotBlank() }
    val preview = TitlePreviewContent(
        title = shown,
        otherTitle = titles.otherName(manga.title, TitleKind.MANGA),
        details = details,
        inLibrary = manga.favorite,
        cover = ImageRequest.Builder(context).data(manga).crossfade(true).build(),
    )
    val inBar = layout.shownButtons(mangaBarAvailable(webView, share, download))
    val actionEntries = buildMap {
        put(TitleAction.LIBRARY, libraryMenuEntries(manga.favorite, onAddToLibrary, onEditCategory))
        put(TitleAction.TRACKING, listOf(actionMenuEntry(TitleAction.TRACKING, onClick = onTracking)))
        put(TitleAction.INTERVAL, listOf(actionMenuEntry(TitleAction.INTERVAL, onClick = { onEditInterval?.invoke() })))
        if (onWebView != null) {
            put(TitleAction.WEB_VIEW, listOf(actionMenuEntry(TitleAction.WEB_VIEW, onClick = onWebView)))
        }
    }
    return MangaTitlePage(
        layout = layout,
        inBar = inBar,
        actionEntries = actionEntries,
        preview = preview,
        downloadMenuState = remember { mutableStateOf(false) },
        customizingState = remember { mutableStateOf(false) },
    )
}
