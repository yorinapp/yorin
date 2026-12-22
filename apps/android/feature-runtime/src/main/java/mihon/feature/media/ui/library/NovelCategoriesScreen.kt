package mihon.feature.media.ui.library

import android.widget.Toast
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.category.CategoryScreen
import eu.kanade.presentation.category.components.CategoryCreateDialog
import eu.kanade.presentation.category.components.CategoryDeleteDialog
import eu.kanade.presentation.category.components.CategoryRenameDialog
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.category.CategoryDialog
import eu.kanade.tachiyomi.ui.category.CategoryScreenState
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen

/** Novels mode, Edit categories: the same list, dialogs and drag to reorder as the media one, on the novel store. */
class NovelCategoriesScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel = metroViewModel<NovelCategoriesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val error by viewModel.errors.collectAsStateWithLifecycle()
        val exists = stringResource(MR.strings.media_category_exists)
        LaunchedEffect(error) {
            if (error == NovelCategoryEditor.Result.EXISTS) Toast.makeText(context, exists, Toast.LENGTH_SHORT).show()
            viewModel.errors.value = null
        }
        val success = state as? CategoryScreenState.Success
        if (success == null) {
            LoadingScreen()
            return
        }
        CategoryScreen(
            state = success,
            onClickCreate = { viewModel.showDialog(CategoryDialog.Create) },
            onClickRename = { viewModel.showDialog(CategoryDialog.Rename(it)) },
            onClickDelete = { viewModel.showDialog(CategoryDialog.Delete(it)) },
            onChangeOrder = viewModel::move,
            navigateUp = navigator::pop,
        )
        val names = success.categories.map { it.name }
        when (val dialog = success.dialog) {
            null -> Unit
            CategoryDialog.Create -> CategoryCreateDialog(
                onDismissRequest = { viewModel.showDialog(null) },
                onCreate = viewModel::create,
                categories = names,
            )
            is CategoryDialog.Rename -> CategoryRenameDialog(
                onDismissRequest = { viewModel.showDialog(null) },
                onRename = { viewModel.rename(dialog.category, it) },
                categories = names,
                category = dialog.category.name,
            )
            is CategoryDialog.Delete -> CategoryDeleteDialog(
                onDismissRequest = { viewModel.showDialog(null) },
                onDelete = { viewModel.delete(dialog.category.id) },
                category = dialog.category.name,
            )
        }
    }
}
