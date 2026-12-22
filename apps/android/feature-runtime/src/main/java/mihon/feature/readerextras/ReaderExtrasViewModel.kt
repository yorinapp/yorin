package mihon.feature.readerextras

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.ui.reader.ReaderViewModel
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch
import mihon.feature.common.utils.seriesKey
import mihon.feature.habits.PlanNudge
import mihon.feature.pagebookmarks.PageBookmark
import mihon.feature.pagebookmarks.PageBookmarks
import mihon.feature.queue.BingeQueue
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.chapter.repository.ChapterRepository
import tachiyomi.domain.history.interactor.GetNextChapters
import tachiyomi.domain.manga.model.Manga
import kotlin.time.Clock
import kotlin.time.Instant

/** Closes the reader once the chapter it was set in is left, or at a time. */
sealed interface SleepTimer {
    data class AfterChapter(val chapterId: Long) : SleepTimer

    data class At(val time: Instant) : SleepTimer
}

/** The series the queue offers next, and the chapter to open it at when it has one. */
data class QueueOffer(val manga: Manga, val chapter: Chapter?)

/** Page bookmarks, the sleep timer and the "Next in queue" offer, kept apart from [ReaderViewModel]. */
@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class ReaderExtrasViewModel(
    private val pageBookmarks: PageBookmarks,
    private val queue: BingeQueue,
    private val chapterRepository: ChapterRepository,
    private val getNextChapters: GetNextChapters,
) : ViewModel() {

    sealed interface Dialog {
        data class Bookmark(val manga: Manga, val chapter: Chapter, val page: Int, val existing: PageBookmark?) :
            Dialog

        data class Sleep(val current: SleepTimer?, val chapterId: Long) : Dialog
    }

    private val mutableDialog = MutableStateFlow<Dialog?>(null)
    val dialog: StateFlow<Dialog?> = mutableDialog.asStateFlow()

    private val mutableSleepTimer = MutableStateFlow<SleepTimer?>(null)
    val sleepTimer: StateFlow<SleepTimer?> = mutableSleepTimer.asStateFlow()

    private val mutableQueueOffer = MutableStateFlow<QueueOffer?>(null)
    val queueOffer: StateFlow<QueueOffer?> = mutableQueueOffer.asStateFlow()

    private val mutableNudge = MutableStateFlow<PlanNudge?>(null)
    val nudge: StateFlow<PlanNudge?> = mutableNudge.asStateFlow()

    /** The series an offer was already looked for, so it is made once per reading session. */
    private var offeredFor: Long? = null

    fun showBookmark(manga: Manga, chapter: Chapter, page: Int) {
        mutableDialog.value = Dialog.Bookmark(manga, chapter, page, pageBookmarks.find(manga, chapter.url, page))
    }

    fun showSleepTimer(chapterId: Long) {
        mutableDialog.value = Dialog.Sleep(sleepTimer.value, chapterId)
    }

    fun dismissDialog() {
        mutableDialog.value = null
    }

    fun saveBookmark(dialog: Dialog.Bookmark, note: String) {
        pageBookmarks.save(
            PageBookmark(
                series = dialog.manga.seriesKey,
                chapterUrl = dialog.chapter.url,
                chapterName = dialog.chapter.name,
                page = dialog.page,
                note = note.trim(),
                createdAt = dialog.existing?.createdAt ?: Clock.System.now().toEpochMilliseconds(),
            ),
        )
        dismissDialog()
    }

    fun removeBookmark(bookmark: PageBookmark) {
        pageBookmarks.remove(bookmark)
        dismissDialog()
    }

    fun setSleepTimer(timer: SleepTimer?) {
        mutableSleepTimer.value = timer
        dismissDialog()
    }

    /** Called on the last page of the last loaded chapter: offers the next queued series once [manga] is done. */
    fun onReachedEnd(manga: Manga, currentChapterId: Long) {
        if (offeredFor == manga.id) return
        offeredFor = manga.id
        viewModelScope.launch {
            val unreadLeft = chapterRepository.getChapterByMangaId(manga.id, applyScanlatorFilter = true)
                .any { !it.read && it.id != currentChapterId }
            if (unreadLeft) return@launch
            val key = manga.seriesKey
            val nextKey = BingeQueue.nextAfter(queue.get(), key) ?: return@launch
            queue.remove(key)
            val next = queue.resolve(listOf(nextKey), emptyList()).firstOrNull() ?: return@launch
            mutableQueueOffer.value = QueueOffer(next, getNextChapters.await(next.id).firstOrNull())
        }
    }

    fun showNudge(nudge: PlanNudge) {
        mutableNudge.value = nudge
    }

    fun dismissNudge() {
        mutableNudge.value = null
    }

    fun dismissQueueOffer() {
        mutableQueueOffer.value = null
    }
}
