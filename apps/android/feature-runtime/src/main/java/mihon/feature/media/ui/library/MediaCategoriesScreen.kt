package mihon.feature.media.ui.library

import android.widget.Toast
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.size
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.minimumInteractiveComponentSize
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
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
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import shiori.domain.library.MediaCategorySection
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem

/** Anime and Movies & TV keep their categories in the media store; Manga uses the manga list, Novels their own. */
fun MediaMode.usesMediaCategories(): Boolean = isMedia

/** Novels keep their categories in the novel store. */
fun MediaMode.usesNovelCategories(): Boolean = this == MediaMode.NOVELS

/** Only Manga has the manga category list (default category, per-category display); other modes hide those items. */
fun MediaMode.usesMangaCategories(): Boolean = !usesMediaCategories() && !usesNovelCategories()

/** The categories editor for [mode]; each store has its own editor, so modes must not share one. */
fun categoriesScreenFor(mode: MediaMode): Screen = when {
    mode.usesMediaCategories() -> MediaCategoriesScreen(MediaSections.of(mode))
    mode.usesNovelCategories() -> NovelCategoriesScreen()
    else -> eu.kanade.tachiyomi.ui.category.CategoryScreen()
}

/**
 * Library › Edit categories in a media mode: the manga screen's list, dialogs and drag to reorder. Each row says which
 * library it shows in and changes it; a category made here belongs to [section]'s library.
 */
class MediaCategoriesScreen(private val section: MediaCategorySection? = null) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val viewModel = metroViewModel<MediaCategoriesViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()
        val error by viewModel.errors.collectAsStateWithLifecycle()
        val sections by viewModel.sections.collectAsStateWithLifecycle()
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
            categoryDetail = { category ->
                SectionMenu(sections[category.id]) { viewModel.setSection(category, it) }
            },
        )
        val names = success.categories.map { it.name }
        when (val dialog = success.dialog) {
            null -> Unit
            CategoryDialog.Create -> CategoryCreateDialog(
                onDismissRequest = { viewModel.showDialog(null) },
                onCreate = { viewModel.create(it, section) },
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

/** Which library a category shows in, as a line under its name; tapping it opens "Show in: Anime, Movies & TV, Both". */
@Composable
private fun SectionMenu(current: MediaCategorySection?, onChange: (MediaCategorySection?) -> Unit) {
    var open by remember { mutableStateOf(false) }
    val description = stringResource(MR.strings.media_category_shown_in, current.label())
    Box {
        Row(
            modifier = Modifier
                .minimumInteractiveComponentSize()
                .clip(MaterialTheme.shapes.small)
                .clickable(role = Role.Button, onClickLabel = stringResource(MR.strings.media_category_show_in)) {
                    open = true
                }
                .semantics { contentDescription = description },
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(
                text = stringResource(MR.strings.media_category_show_in) + ": " + current.label(),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.primary,
            )
            Icon(
                imageVector = MaterialSymbols.Rounded.KeyboardArrowDown,
                contentDescription = null,
                tint = MaterialTheme.colorScheme.primary,
                modifier = Modifier.size(16.dp),
            )
        }
        YorinDropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            listOf(MediaCategorySection.ANIME, MediaCategorySection.MOVIES, null).forEach { option ->
                YorinDropdownMenuItem(
                    label = option.label(),
                    trailingIcon = {
                        if (option == current) Icon(MaterialSymbols.Rounded.Check, contentDescription = null)
                    },
                    onClick = {
                        open = false
                        if (option != current) onChange(option)
                    },
                )
            }
        }
    }
}

@Composable
private fun MediaCategorySection?.label(): String = stringResource(
    when (this) {
        MediaCategorySection.ANIME -> MR.strings.media_mode_anime
        MediaCategorySection.MOVIES -> MR.strings.media_mode_movies_tv
        null -> MR.strings.media_category_show_in_both
    },
)
