package mihon.feature.media.ui.library

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.ContributesIntoMap
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.binding
import dev.zacsweers.metrox.viewmodel.ViewModelKey
import eu.kanade.tachiyomi.ui.category.CategoryDialog
import eu.kanade.tachiyomi.ui.category.CategoryScreenState
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.update
import kotlinx.coroutines.launch
import shiori.domain.library.MediaCategorySection
import shiori.domain.media.repository.MediaCategoryRepository
import tachiyomi.domain.category.model.Category

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class MediaCategoriesViewModel(private val repository: MediaCategoryRepository) : ViewModel() {

    private val editor = MediaCategoryEditor(repository)
    private val _state = MutableStateFlow<CategoryScreenState>(CategoryScreenState.Loading)
    val state: StateFlow<CategoryScreenState> = _state.asStateFlow()

    private val _sections = MutableStateFlow<Map<Long, MediaCategorySection?>>(emptyMap())
    val sections: StateFlow<Map<Long, MediaCategorySection?>> = _sections.asStateFlow()

    /** The last refusal, shown once. */
    val errors = MutableStateFlow<MediaCategoryEditor.Result?>(null)

    init {
        reload()
    }

    private fun reload() {
        viewModelScope.launch {
            val all = repository.getAll().sortedBy { it.order }
            _sections.value = all.associate { it.id to MediaCategorySection.from(it.section) }
            val categories = all.map { Category(it.id, it.name, it.order, it.flags) }
            _state.update { current ->
                CategoryScreenState.Success(categories, (current as? CategoryScreenState.Success)?.dialog)
            }
        }
    }

    private fun run(block: suspend () -> MediaCategoryEditor.Result?) {
        viewModelScope.launch {
            block()?.takeIf { it != MediaCategoryEditor.Result.OK }?.let { errors.value = it }
            reload()
        }
    }

    fun create(name: String, section: MediaCategorySection? = null) = run { editor.create(name, section) }

    fun setSection(category: Category, section: MediaCategorySection?) = run {
        editor.setSection(category.id, section)
        null
    }

    fun rename(category: Category, name: String) = run { editor.rename(category.id, name) }

    fun delete(id: Long) = run {
        editor.delete(id)
        null
    }

    fun move(category: Category, newIndex: Int) = run {
        editor.move(category.id, newIndex)
        null
    }

    fun showDialog(dialog: CategoryDialog?) = _state.update {
        (it as? CategoryScreenState.Success)?.copy(dialog = dialog)
            ?: it
    }
}
