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
import mihon.feature.media.ui.MediaMode
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen

/** Anime and Movies & TV keep their categories in the media store; Manga uses the manga list, Novels their own. */
fun MediaMode.usesMediaCategories(): Boolean = isMedia

/** Novels keep their categories in the novel store. */
fun MediaMode.usesNovelCategories(): Boolean = this == MediaMode.NOVELS

/** Only Manga has the manga category list (default category, per-category display); other modes hide those items. */
fun MediaMode.usesMangaCategories(): Boolean = !usesMediaCategories() && !usesNovelCategories()

/** The categories editor for [mode]; each store has its own editor, so modes must not share one. */
fun categoriesScreenFor(mode: MediaMode): Screen = when {
    mode.usesMediaCategories() -> MediaCategoriesScreen()
    mode.usesNovelCategories() -> NovelCategoriesScreen()
    else -> eu.kanade.tachiyomi.ui.category.CategoryScreen()
}

/** Library › Edit categories in a media mode: the manga screen's list, dialogs and drag to reorder. */
class MediaCategoriesScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel = metroViewModel<MediaCategoriesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val error by viewModel.errors.collectAsStateWithLifecycle()
        val exists = stringResource(MR.strings.media_category_exists)
        LaunchedEffect(error) {
            if (error == MediaCategoryEditor.Result.EXISTS) Toast.makeText(context, exists, Toast.LENGTH_SHORT).show()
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
