package mihon.feature.details

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Assisted
import dev.zacsweers.metro.AssistedFactory
import dev.zacsweers.metro.AssistedInject
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactory
import dev.zacsweers.metrox.viewmodel.ManualViewModelAssistedFactoryKey
import kotlinx.coroutines.ExperimentalCoroutinesApi
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flatMapLatest
import kotlinx.coroutines.flow.stateIn
import mihon.feature.common.utils.seriesKey
import mihon.feature.pagebookmarks.PageBookmark
import mihon.feature.pagebookmarks.PageBookmarks
import mihon.feature.queue.BingeQueue
import mihon.feature.ratings.PersonalRatings
import mihon.feature.ratings.TopList
import mihon.feature.rhythm.ReleaseRhythm
import mihon.feature.rhythm.ReleaseRhythmLogic
import tachiyomi.domain.chapter.repository.ChapterRepository
import tachiyomi.domain.library.service.LibraryPreferences
import tachiyomi.domain.manga.interactor.GetManga
import tachiyomi.domain.manga.model.Manga
import kotlin.time.Clock

/** What the manga details page adds under the description: rhythm, score, queue, lists, page bookmarks. */
@OptIn(ExperimentalCoroutinesApi::class)
@AssistedInject
class MangaExtrasViewModel(
    @Assisted private val mangaId: Long,
    getManga: GetManga,
    chapterRepository: ChapterRepository,
    private val queue: BingeQueue,
    private val ratings: PersonalRatings,
    private val pageBookmarks: PageBookmarks,
    libraryPreferences: LibraryPreferences,
) : ViewModel() {

    @AssistedFactory
    @ManualViewModelAssistedFactoryKey
    @ContributesIntoMap(AppScope::class)
    interface Factory : ManualViewModelAssistedFactory {
        fun create(mangaId: Long): MangaExtrasViewModel
    }

    /** A page bookmark with the id of its chapter, when that chapter is still listed. */
    @Immutable
    data class Bookmark(val bookmark: PageBookmark, val chapterId: Long?)

    @Immutable
    data class State(
        val manga: Manga,
        val rhythm: ReleaseRhythm?,
        val score: Int?,
        val inQueue: Boolean,
        val topLists: List<TopList>,
        val bookmarks: List<Bookmark>,
    )

    val showPersonalBox = libraryPreferences.detailsPersonalBox

    private val mangaFlow = getManga.subscribe(mangaId)

    val state: StateFlow<State?> = mangaFlow.flatMapLatest { manga ->
        val key = manga.seriesKey
        combine(
            chapterRepository.getChapterByMangaIdAsFlow(mangaId),
            pageBookmarks.subscribe(manga),
            ratings.scores.changes(),
            ratings.topLists.changes(),
            queue.changes(),
        ) { chapters, bookmarks, scores, lists, queued ->
            val chapterIds = chapters.associate { it.url to it.id }
            State(
                manga = manga,
                rhythm = ReleaseRhythmLogic.infer(
                    dates = chapters.map { (it.dateUpload ?: it.dateFetch).toEpochMilliseconds() },
                    now = Clock.System.now().toEpochMilliseconds(),
                ),
                score = scores[key],
                inQueue = key in queued,
                topLists = lists,
                bookmarks = bookmarks.map { Bookmark(it, chapterIds[it.chapterUrl]) },
            )
        }
    }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    fun setScore(score: Int?) {
        state.value?.manga?.let { ratings.setScore(it, score) }
    }

    fun toggleQueue() {
        state.value?.manga?.let(queue::toggle)
    }

    fun toggleTopList(id: Long) {
        state.value?.manga?.let { ratings.toggle(id, it) }
    }

    fun createTopList(name: String) {
        val manga = state.value?.manga ?: return
        ratings.toggle(ratings.createList(name).id, manga)
    }

    fun removeBookmark(bookmark: PageBookmark) = pageBookmarks.remove(bookmark)
}
