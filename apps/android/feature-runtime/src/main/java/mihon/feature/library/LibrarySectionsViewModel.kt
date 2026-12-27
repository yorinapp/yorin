package mihon.feature.library

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.mapLatest
import kotlinx.coroutines.flow.stateIn
import tachiyomi.domain.chapter.interactor.GetChaptersByMangaId
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.interactor.GetLibraryManga
import kotlin.time.Clock

/** A series in Up next: the chapter to open and how many arrived since it was last read. */
@Immutable
data class UpNextEntry(val item: LibraryManga, val next: Chapter, val newCount: Int)

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class LibrarySectionsViewModel(
    getLibraryManga: GetLibraryManga,
    private val getChaptersByMangaId: GetChaptersByMangaId,
    val preferences: LibraryExtrasPreferences,
) : ViewModel() {

    private val library = getLibraryManga.subscribe().map { list -> list.distinctBy { it.id } }

    val sections: StateFlow<List<LibrarySection>> =
        combine(preferences.sectionOrder.changes(), preferences.sectionsEnabled.changes(), LibrarySection::visible)
            .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val continueReading: StateFlow<List<LibraryManga>> = library
        .map { LibraryInsights.continueReading(it) }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    val upNext: StateFlow<List<UpNextEntry>> = combine(library, preferences.upNextDays.changes(), ::Pair)
        .mapLatest { (library, days) ->
            LibraryInsights.upNextCandidates(library, Clock.System.now(), days)
                .mapNotNull { item ->
                    val chapters = getChaptersByMangaId.await(item.id, applyScanlatorFilter = true)
                    val lastRead = item.lastRead ?: return@mapNotNull null
                    val fresh = chapters.filter { !it.read && it.dateFetch > lastRead }
                    val next = LibraryInsights.nextChapter(chapters)
                    if (fresh.isEmpty() || next == null) null else UpNextEntry(item, next, fresh.size)
                }
                .sortedByDescending { it.item.chapterFetchedAt }
                .take(UP_NEXT_LIMIT)
        }
        .flowOn(Dispatchers.IO)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), emptyList())

    fun move(from: Int, to: Int) {
        val order = LibrarySection.parseOrder(preferences.sectionOrder.get()).toMutableList()
        order.add(to, order.removeAt(from))
        preferences.sectionOrder.set(order.joinToString(",") { it.name })
    }

    fun toggle(section: LibrarySection) {
        val enabled = preferences.sectionsEnabled.get()
        preferences.sectionsEnabled.set(if (section.name in enabled) enabled - section.name else enabled + section.name)
    }

    private companion object {
        const val UP_NEXT_LIMIT = 12
    }
}
