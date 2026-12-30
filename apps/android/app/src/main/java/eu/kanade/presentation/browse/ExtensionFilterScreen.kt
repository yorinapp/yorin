package eu.kanade.presentation.browse

import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.lazy.rememberLazyListState
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.toMutableStateList
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.more.settings.widget.SwitchPreferenceWidget
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionFilterState
import eu.kanade.tachiyomi.util.system.LocaleHelper
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.DragHandle
import sh.calvin.reorderable.ReorderableItem
import sh.calvin.reorderable.rememberReorderableLazyListState
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.screens.EmptyScreenAction
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.GroupedSeparator
import tachiyomi.presentation.core.theme.groupedRow

@Composable
fun ExtensionFilterScreen(
    navigateUp: () -> Unit,
    state: ExtensionFilterState.Success,
    onClickToggle: (String) -> Unit,
    onShowEvery: (Boolean) -> Unit,
    onReorder: (List<String>) -> Unit,
    onAddRepository: () -> Unit,
) {
    Scaffold(
        topBar = { scrollBehavior ->
            AppBar(
                title = stringResource(MR.strings.label_extensions),
                navigateUp = navigateUp,
                scrollBehavior = scrollBehavior,
            )
        },
    ) { contentPadding ->
        if (state.isEmpty) {
            EmptyScreen(
                stringRes = MR.strings.ms_languages_empty,
                modifier = Modifier.padding(contentPadding),
                actions = listOf(
                    EmptyScreenAction(MR.strings.media_repo_add, MaterialSymbols.Rounded.Add, onAddRepository),
                ),
            )
            return@Scaffold
        }
        ExtensionFilterContent(
            contentPadding = contentPadding,
            state = state,
            onClickLang = onClickToggle,
            onShowEvery = onShowEvery,
            onReorder = onReorder,
        )
    }
}

@Composable
private fun ExtensionFilterContent(
    contentPadding: PaddingValues,
    state: ExtensionFilterState.Success,
    onClickLang: (String) -> Unit,
    onShowEvery: (Boolean) -> Unit,
    onReorder: (List<String>) -> Unit,
) {
    val context = LocalContext.current
    val listState = rememberLazyListState()
    val mine = remember { state.mine.toMutableStateList() }
    val reorderable = rememberReorderableLazyListState(listState) { from, to ->
        val fromIndex = mine.indexOfFirst { "mine:$it" == from.key }
        val toIndex = mine.indexOfFirst { "mine:$it" == to.key }
        if (fromIndex < 0 || toIndex < 0) return@rememberReorderableLazyListState
        mine.add(toIndex, mine.removeAt(fromIndex))
        onReorder(mine.toList())
    }
    LaunchedEffect(state.mine) {
        if (!reorderable.isAnyItemDragging && mine.toList() != state.mine) {
            mine.clear()
            mine.addAll(state.mine)
        }
    }
    val others = state.languages.filter { it !in state.mine }
    LazyColumn(
        state = listState,
        contentPadding = contentPadding,
    ) {
        item {
            Column(Modifier.padding(bottom = 16.dp).groupedRow(0, 1)) {
                SwitchPreferenceWidget(
                    title = stringResource(MR.strings.src_show_every_language),
                    subtitle = stringResource(MR.strings.src_show_every_language_detail),
                    checked = state.showEvery,
                    onCheckedChanged = onShowEvery,
                )
            }
        }
        if (mine.isNotEmpty()) {
            item(key = "mine-header") { GroupedSectionHeader(stringResource(MR.strings.src_your_languages)) }
        }
        itemsIndexed(mine, key = { _, language -> "mine:$language" }) { index, language ->
            ReorderableItem(reorderable, key = "mine:$language") {
                Column(Modifier.groupedRow(index, mine.size)) {
                    if (index > 0) GroupedSeparator(startInset = 16.dp)
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            MaterialSymbols.Rounded.DragHandle,
                            contentDescription = stringResource(MR.strings.discover_reorder),
                            tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.draggableHandle().padding(start = 16.dp, top = 12.dp, bottom = 12.dp),
                        )
                        Box(Modifier.weight(1f)) {
                            SwitchPreferenceWidget(
                                title = LocaleHelper.getSourceDisplayName(language, context),
                                subtitle = stringResource(MR.strings.src_opens_first).takeIf { index == 0 },
                                checked = true,
                                onCheckedChanged = { onClickLang(language) },
                            )
                        }
                    }
                }
            }
        }
        item(key = "add-header") { GroupedSectionHeader(stringResource(MR.strings.src_add_language)) }
        itemsIndexed(others, key = { _, language -> language }) { index, language ->
            // One inset-grouped card of languages.
            Column(modifier = Modifier.animateItem().groupedRow(index, others.size)) {
                if (index > 0) GroupedSeparator(startInset = 16.dp)
                SwitchPreferenceWidget(
                    title = LocaleHelper.getSourceDisplayName(language, context),
                    checked = language in state.enabledLanguages,
                    onCheckedChanged = { onClickLang(language) },
                )
            }
        }
    }
}
