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
import shiori.domain.novel.model.NovelCategory
import shiori.domain.novel.repository.NovelCategoryRepository
import tachiyomi.domain.category.model.Category

/** Create, rename, delete and reorder novel categories. */
class NovelCategoryEditor(private val repository: NovelCategoryRepository) {

    enum class Result { OK, BLANK, EXISTS }

    suspend fun create(name: String): Result {
        val trimmed = name.trim()
        val check = validate(trimmed, repository.getAll(), except = null)
        if (check == Result.OK) repository.create(trimmed)
        return check
    }

    suspend fun rename(id: Long, name: String): Result {
        val trimmed = name.trim()
        val check = validate(trimmed, repository.getAll(), except = id)
        if (check == Result.OK) repository.rename(id, trimmed)
        return check
    }

    suspend fun delete(id: Long) = repository.delete(id)

    /** Moves [id] to [newIndex] in the current order and rewrites every category's position. */
    suspend fun move(id: Long, newIndex: Int) {
        val ids = repository.getAll().sortedBy { it.order }.map { it.id }.toMutableList()
        if (!ids.remove(id)) return
        ids.add(newIndex.coerceIn(0, ids.size), id)
        repository.reorder(ids)
    }

    companion object {
        /** Blank or already used (ignoring case and the category being renamed) names are refused. */
        fun validate(name: String, existing: List<NovelCategory>, except: Long?): Result = when {
            name.isBlank() -> Result.BLANK
            existing.any { it.id != except && it.name.equals(name.trim(), ignoreCase = true) } -> Result.EXISTS
            else -> Result.OK
        }
    }
}

@Inject
@ViewModelKey
@ContributesIntoMap(AppScope::class, binding = binding<ViewModel>())
class NovelCategoriesViewModel(private val repository: NovelCategoryRepository) : ViewModel() {

    private val editor = NovelCategoryEditor(repository)
    private val _state = MutableStateFlow<CategoryScreenState>(CategoryScreenState.Loading)
    val state: StateFlow<CategoryScreenState> = _state.asStateFlow()

    /** The last refusal, shown once. */
    val errors = MutableStateFlow<NovelCategoryEditor.Result?>(null)

    init {
        reload()
    }

    private fun reload() {
        viewModelScope.launch {
            // The manga category list draws these; novel categories have no "Default" system entry.
            val categories = repository.getAll().sortedBy { it.order }
                .map { Category(it.id, it.name, it.order, it.flags) }
            _state.update { current ->
                CategoryScreenState.Success(categories, (current as? CategoryScreenState.Success)?.dialog)
            }
        }
    }

    private fun run(block: suspend () -> NovelCategoryEditor.Result?) {
        viewModelScope.launch {
            block()?.takeIf { it != NovelCategoryEditor.Result.OK }?.let { errors.value = it }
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
        (it as? CategoryScreenState.Success)?.copy(dialog = dialog) ?: it
    }
}
