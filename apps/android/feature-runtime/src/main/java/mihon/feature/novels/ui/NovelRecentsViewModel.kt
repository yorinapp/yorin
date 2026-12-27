package mihon.feature.novels.ui

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import mihon.feature.novels.NovelSync
import shiori.domain.novel.model.LibraryNovel
import shiori.domain.novel.model.Novel
import shiori.domain.novel.model.NovelChapter
import shiori.domain.novel.repository.NovelChapterRepository
import shiori.domain.novel.repository.NovelRepository

/** One chapter read, newest first. */
data class NovelHistoryItem(val novel: Novel, val chapter: NovelChapter, val lastRead: Long, val progress: Double)

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelRecentsViewModel(
    private val novels: NovelRepository,
    private val chapters: NovelChapterRepository,
    private val sync: NovelSync,
) : ViewModel() {

    data class State(
        val loading: Boolean = true,
        val history: List<NovelHistoryItem> = emptyList(),
        /** Library novels with chapters fetched since they were last read, newest first. */
        val updates: List<LibraryNovel> = emptyList(),
        val refreshing: Boolean = false,
    )

    private val _state = MutableStateFlow(State())
    val state: StateFlow<State> = _state.asStateFlow()

    init {
        viewModelScope.launch {
            combine(chapters.getRecentAsFlow(HISTORY_LIMIT), novels.getLibraryAsFlow()) { recent, library ->
                val history = recent.distinctBy { it.novelId }.mapNotNull { row ->
                    val novel = novels.getById(row.novelId) ?: return@mapNotNull null
                    val chapter = chapters.getById(row.chapterId) ?: return@mapNotNull null
                    NovelHistoryItem(novel, chapter, row.lastRead, if (chapter.read) 1.0 else chapter.progress)
                }
                history to library.filter { it.newChapters > 0 }.sortedByDescending { it.latestFetch }
            }.collect { (history, updates) ->
                _state.update { it.copy(loading = false, history = history, updates = updates) }
            }
        }
    }

    fun refresh() {
        if (_state.value.refreshing) return
        viewModelScope.launch {
            _state.update { it.copy(refreshing = true) }
            try {
                sync.refreshLibrary()
            } finally {
                _state.update { it.copy(refreshing = false) }
            }
        }
    }

    fun removeHistory(novelId: Long) {
        viewModelScope.launch { chapters.removeHistory(novelId) }
    }

    private companion object {
        const val HISTORY_LIMIT = 100L
    }
}
