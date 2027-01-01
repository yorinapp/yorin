package eu.kanade.tachiyomi.ui.browse.migration.search

import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.browse.MigrateSearchScreen
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.ui.browse.source.globalsearch.SearchViewModel
import mihon.app.di.appGraph
import mihon.feature.migration.dialog.MigrateMangaDialog
import mihon.feature.migration.list.MigrationListScreen
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

class MigrateSearchScreen(private val mangaId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = LocalAppNavigator.current
        val context = LocalContext.current

        fun showManga(id: Long) {
            val route = Route.MangaDetail(id, true)
            appNavigator?.push(route) ?: navigator.push(context.appGraph.routeRegistry.resolve(route))
        }

        val viewModel =
            assistedMetroViewModel<MigrateSearchViewModel, MigrateSearchViewModel.Factory> { create(mangaId = mangaId) }
        val state by viewModel.state.collectAsState()

        MigrateSearchScreen(
            state = state,
            fromSourceId = state.from?.source,
            navigateUp = navigator::pop,
            onChangeSearchQuery = viewModel::updateSearchQuery,
            onSearch = { viewModel.search() },
            getManga = { viewModel.getManga(it) },
            onChangeSearchFilter = viewModel::setSourceFilter,
            onToggleResults = viewModel::toggleFilterResults,
            onClickSource = { navigator.push(MigrateSourceSearchScreen(state.from!!, it.id, state.searchQuery)) },
            onClickItem = {
                val migrateListScreen = navigator.items
                    .filterIsInstance<MigrationListScreen>()
                    .lastOrNull()

                if (migrateListScreen == null) {
                    viewModel.setMigrateDialog(mangaId, it)
                } else {
                    migrateListScreen.addMatchOverride(current = mangaId, target = it.id)
                    navigator.popUntil { screen -> screen is MigrationListScreen }
                }
            },
            onLongClickItem = { showManga(it.id) },
        )

        when (val dialog = state.dialog) {
            is SearchViewModel.Dialog.Migrate -> {
                MigrateMangaDialog(
                    current = dialog.current,
                    target = dialog.target,
                    // Initiated from the context of [dialog.current] so we show [dialog.target].
                    onClickTitle = { showManga(dialog.target.id) },
                    onDismissRequest = { viewModel.clearDialog() },
                    onComplete = {
                        val route = Route.MangaDetail(dialog.target.id)
                        val lastItem = navigator.lastItem
                        val target by lazy { context.appGraph.routeRegistry.resolve(route) }
                        if (lastItem !is MigrateSearchScreen && lastItem::class == target::class) {
                            navigator.popUntil { navigator.items.contains(lastItem) }
                            appNavigator?.push(route) ?: navigator.push(target)
                        } else {
                            appNavigator?.replace(route) ?: navigator.replace(target)
                        }
                    },
                )
            }
            else -> {}
        }
    }
}
