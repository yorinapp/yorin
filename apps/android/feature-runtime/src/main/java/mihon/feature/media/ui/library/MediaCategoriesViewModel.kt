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
import shiori.domain.media.repository.MediaCategoryRepository
import tachiyomi.domain.category.model.Category

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class MediaCategoriesViewModel(private val repository: MediaCategoryRepository) : ViewModel() {

    private val editor = MediaCategoryEditor(repository)
    private val _state = MutableStateFlow<CategoryScreenState>(CategoryScreenState.Loading)
    val state: StateFlow<CategoryScreenState> = _state.asStateFlow()

    /** The last refusal, shown once. */
    val errors = MutableStateFlow<MediaCategoryEditor.Result?>(null)

    init {
        reload()
    }

    private fun reload() {
        viewModelScope.launch {
            // The manga category list draws these; media categories have no "Default" system entry, so ids never clash.
            val categories = repository.getAll().sortedBy {
                it.order
            }.map { Category(it.id, it.name, it.order, it.flags) }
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

    fun create(name: String) = run { editor.create(name) }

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
