package mihon.feature.tv

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.Navigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.domain.manga.model.toSManga
import eu.kanade.presentation.util.AssistContentScreen
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.source.online.HttpSource
import eu.kanade.tachiyomi.ui.manga.MangaViewModel
import eu.kanade.tachiyomi.ui.reader.ReaderActivity
import eu.kanade.tachiyomi.ui.webview.WebViewScreen
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import logcat.LogPriority
import mihon.feature.friends.ui.SuggestToFriendSheet
import mihon.feature.friends.ui.SuggestToFriendViewModel
import tachiyomi.core.common.util.system.logcat
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.source.local.isLocal
import yorin.shell.tv.TvUtilityHostScreen

class TvMangaDetailScreen(
    val mangaId: Long,
    val fromSource: Boolean = false,
) : Screen(), AssistContentScreen {

    private var assistUrl: String? = null

    override fun onProvideAssistUrl() = assistUrl

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel =
            assistedMetroViewModel<MangaViewModel, MangaViewModel.Factory> {
                create(mangaId = mangaId, isFromSource = fromSource)
            }

        val state by viewModel.state.collectAsStateWithLifecycle()

        if (state is MangaViewModel.State.Loading) {
            Box(Modifier.fillMaxSize().background(TvBackground))
            return
        }

        val successState = state as MangaViewModel.State.Success
        val manga = successState.manga
        val isHttpSource = remember { successState.source is HttpSource }
        val suggestViewModel = metroViewModel<SuggestToFriendViewModel>()
        val canSuggest by suggestViewModel.canSuggest.collectAsStateWithLifecycle()
        var showSuggestSheet by remember { mutableStateOf(false) }

        LaunchedEffect(successState.manga, viewModel.source) {
            if (isHttpSource) {
                try {
                    withContext(Dispatchers.IO) {
                        assistUrl = getMangaUrl(viewModel.manga, viewModel.source)
                    }
                } catch (e: CancellationException) {
                    throw e
                } catch (e: Exception) {
                    logcat(LogPriority.ERROR, e) { "Failed to get manga URL" }
                }
            }
        }

        val onSuggest = { showSuggestSheet = true }.takeIf { canSuggest && !successState.source.isLocal() }
        TvMangaTitlePage(
            viewModel = viewModel,
            state = successState,
            onRead = { continueReading(context, it) },
            onChapterClick = { openChapter(context, it) },
            onOpenPage = { chapterId, page ->
                context.startActivity(ReaderActivity.newIntent(context, successState.manga.id, chapterId, page))
            },
            onWebView = {
                openMangaInWebView(navigator, viewModel.manga, viewModel.source)
            }.takeIf { isHttpSource },
            onSuggest = onSuggest,
            onFindElsewhere = { navigator.push(TvFindElsewhereScreen(manga.title, manga.id)) },
        )
        if (showSuggestSheet) {
            SuggestToFriendSheet(
                viewModel = suggestViewModel,
                manga = successState.manga,
                source = successState.source,
                onDismissRequest = { showSuggestSheet = false },
            )
        }
    }

    private fun continueReading(context: Context, unreadChapter: Chapter?) {
        if (unreadChapter != null) openChapter(context, unreadChapter)
    }

    private fun openChapter(context: Context, chapter: Chapter) {
        context.startActivity(ReaderActivity.newIntent(context, chapter.mangaId, chapter.id))
    }

    private fun getMangaUrl(manga_: Manga?, source_: Source?): String? {
        val manga = manga_ ?: return null
        val source = source_ as? HttpSource ?: return null

        return try {
            source.getMangaUrl(manga.toSManga())
        } catch (e: Exception) {
            logcat(LogPriority.ERROR, e) { "Failed to get manga URL" }
            null
        }
    }

    private fun openMangaInWebView(navigator: Navigator, manga_: Manga?, source_: Source?) {
        getMangaUrl(manga_, source_)?.let { url ->
            val screen = WebViewScreen(url = url, initialTitle = manga_?.title, sourceId = source_?.id)
            navigator.push(TvUtilityHostScreen(screen))
        }
    }
}
