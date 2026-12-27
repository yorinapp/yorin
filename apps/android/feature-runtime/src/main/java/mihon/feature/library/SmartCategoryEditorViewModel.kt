package mihon.feature.library

import androidx.compose.runtime.Immutable
import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.data.download.DownloadManager
import eu.kanade.tachiyomi.data.track.TrackerManager
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.combine
import kotlinx.coroutines.flow.flowOn
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.flow.update
import tachiyomi.domain.category.interactor.GetCategories
import tachiyomi.domain.library.model.LibraryManga
import tachiyomi.domain.manga.interactor.GetLibraryManga
import tachiyomi.domain.source.service.SourceManager
import tachiyomi.domain.track.interactor.GetTracksPerManga
import kotlin.time.Clock

/** What the rule pickers offer: the library's sources and genres and the stored categories. */
@Immutable
data class SmartRuleChoices(
    val sources: List<Pair<Long, String>> = emptyList(),
    val genres: List<String> = emptyList(),
    val categories: List<String> = emptyList(),
)

private data class EditorLibrary(
    val items: List<LibraryManga>,
    val context: SmartRuleContext,
    val choices: SmartRuleChoices,
)

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class SmartCategoryEditorViewModel(
    private val preferences: SmartCategoryPreferences,
    private val extrasPreferences: LibraryExtrasPreferences,
    getLibraryManga: GetLibraryManga,
    getCategories: GetCategories,
    getTracksPerManga: GetTracksPerManga,
    trackerManager: TrackerManager,
    downloadManager: DownloadManager,
    sourceManager: SourceManager,
) : ViewModel() {

    val draft = MutableStateFlow<SmartCategory?>(null)

    var isNew = false
        private set

    private val library = combine(
        getLibraryManga.subscribe().map { list -> list.distinctBy { it.id } },
        getCategories.subscribe(),
        getTracksPerManga.subscribe(),
    ) { items, categories, tracks ->
        val downloads = downloadManager.getDownloadCounts(items.map { it.manga })
        val context = SmartRuleContext(
            now = Clock.System.now(),
            downloadedIds = downloads.filterValues { it > 0 }.keys,
            trackStatuses = tracks.mapValues { (_, list) -> TrackBadge.all(list, trackerManager) },
            categoryNames = categories.associate { it.id to it.name },
        )
        val sources = items.map { it.manga.source }.distinct()
            .map { it to sourceManager.getOrStub(it).name }
            .sortedBy { it.second.lowercase() }
        val genres = items.flatMap { it.manga.genre.orEmpty() }
            .flatMap { it.split(',') }
            .map { it.trim() }
            .filter { it.isNotEmpty() }
            .distinctBy { it.lowercase() }
            .sortedBy { it.lowercase() }
        val choices = SmartRuleChoices(
            sources = sources,
            genres = genres,
            categories = categories.filterNot { it.isSystemCategory }.map { it.name },
        )
        EditorLibrary(items, context, choices)
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    val choices: StateFlow<SmartRuleChoices> = library.map { it?.choices ?: SmartRuleChoices() }
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), SmartRuleChoices())

    /** How many series the draft matches now, or null while the library loads. */
    val matchCount: StateFlow<Int?> = combine(library, draft) { library, draft ->
        if (library == null || draft == null) return@combine null
        library.items.count { SmartCategoryLogic.matches(it, draft, library.context) }
    }
        .flowOn(Dispatchers.Default)
        .stateIn(viewModelScope, SharingStarted.WhileSubscribed(5_000), null)

    fun load(id: String?) {
        if (draft.value != null) return
        val existing = id?.let { preferences.get().find { it.id == id } }
        isNew = existing == null
        draft.value = existing ?: SmartCategory(name = "", rules = emptyList())
    }

    fun update(transform: (SmartCategory) -> SmartCategory) = draft.update { it?.let(transform) }

    fun applyPreset(preset: SmartPreset, name: String) {
        val stalledDays = extrasPreferences.stalledDays.get().takeIf { it > 0 } ?: 30
        update { it.copy(name = name, rules = preset.rules(stalledDays)) }
    }

    fun save() {
        draft.value?.let { preferences.save(it.copy(name = it.name.trim())) }
    }

    fun delete() {
        draft.value?.let { preferences.delete(it.id) }
    }
}
