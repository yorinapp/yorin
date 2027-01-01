package mihon.feature.tv

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.unit.dp
import androidx.tv.material3.MaterialTheme
import androidx.tv.material3.Text
import eu.kanade.tachiyomi.source.model.Filter
import eu.kanade.tachiyomi.source.model.FilterList
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Refresh
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/**
 * A source's filters on TV, as the phone's filter sheet, in a side panel. Changes write into [filters] in place, as on
 * the phone, and [onApply] searches with them.
 */
@Composable
fun TvSourceFilters(
    filters: FilterList,
    onUpdate: (FilterList) -> Unit,
    onReset: () -> Unit,
    onApply: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    // Filter.state isn't snapshot state: rows take this to redraw after a change.
    var revision by remember { mutableIntStateOf(0) }
    val opened = remember { mutableStateListOf<Filter<*>>() }
    val change = {
        revision++
        onUpdate(filters)
    }
    val anyFocusable = filters.any { it.focusable }
    TvSidePanel(title = stringResource(MR.strings.action_filter), onDismissRequest = onDismissRequest) { first ->
        item(key = "apply") {
            TvPanelRow(
                label = stringResource(MR.strings.action_apply),
                selected = false,
                onClick = onApply,
                trailing = MaterialSymbols.Rounded.Check,
                modifier = if (anyFocusable) Modifier else Modifier.focusRequester(first),
            )
        }
        item(key = "reset") {
            TvPanelRow(
                label = stringResource(MR.strings.action_reset),
                selected = false,
                onClick = onReset,
                trailing = MaterialSymbols.Rounded.Refresh,
            )
        }
        filterItems(filters, revision, first, onOpen = opened::add, onChange = change)
    }
    opened.forEach { filter ->
        FilterPanel(
            filter = filter,
            revision = revision,
            onOpen = opened::add,
            onChange = change,
            onDismissRequest = { opened.remove(filter) },
        )
    }
}

private val Filter<*>.focusable get() = this !is Filter.Header && this !is Filter.Separator

/** The rows of [filters], the first focusable one tagged with [first]. */
private fun LazyListScope.filterItems(
    filters: List<Filter<*>>,
    revision: Int,
    first: FocusRequester,
    onOpen: (Filter<*>) -> Unit,
    onChange: () -> Unit,
) {
    val firstIndex = filters.indexOfFirst { it.focusable }
    itemsIndexed(filters, key = { index, _ -> index }) { index, filter ->
        FilterRow(
            filter = filter,
            revision = revision,
            modifier = if (index == firstIndex) Modifier.focusRequester(first) else Modifier,
            onOpen = onOpen,
            onChange = onChange,
        )
    }
}

@Composable
private fun FilterRow(
    filter: Filter<*>,
    /** Only to redraw: [Filter.state] changes in place. */
    revision: Int,
    modifier: Modifier,
    onOpen: (Filter<*>) -> Unit,
    onChange: () -> Unit,
) {
    when (filter) {
        is Filter.Header -> Text(
            filter.name,
            style = MaterialTheme.typography.titleSmall,
            color = MaterialTheme.colorScheme.primary,
            modifier = Modifier.padding(start = 12.dp, top = 14.dp, bottom = 2.dp),
        )
        is Filter.Separator -> Box(
            Modifier
                .padding(vertical = 8.dp)
                .fillMaxWidth()
                .height(1.dp)
                .background(MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.3f)),
        )
        is Filter.CheckBox -> TvPanelRow(
            label = filter.name,
            selected = filter.state,
            onClick = {
                filter.state = !filter.state
                onChange()
            },
            modifier = modifier,
            trailing = (if (filter.state) TvToggleState.On else TvToggleState.Off).icon,
        )
        is Filter.TriState -> {
            val state = when {
                filter.isIncluded() -> TvToggleState.On
                filter.isExcluded() -> TvToggleState.Excluded
                else -> TvToggleState.Off
            }
            TvPanelRow(
                label = filter.name,
                selected = state != TvToggleState.Off,
                onClick = {
                    filter.state = when (state) {
                        TvToggleState.Off -> Filter.TriState.STATE_INCLUDE
                        TvToggleState.On -> Filter.TriState.STATE_EXCLUDE
                        TvToggleState.Excluded -> Filter.TriState.STATE_IGNORE
                    }
                    onChange()
                },
                modifier = modifier,
                trailing = state.icon,
            )
        }
        is Filter.Text -> Column(modifier.padding(vertical = 4.dp)) {
            Text(
                filter.name,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(start = 12.dp, bottom = 6.dp),
            )
            TvSearchField(
                query = filter.state,
                onQuery = {
                    filter.state = it
                    onChange()
                },
                onSubmit = {},
                hint = filter.name,
                focusOnOpen = false,
                voice = false,
                padding = PaddingValues(),
            )
        }
        is Filter.Select<*> -> TvPanelRow(
            label = filter.name,
            selected = false,
            onClick = { onOpen(filter) },
            modifier = modifier,
            supporting = filter.values.getOrNull(filter.state)?.toString(),
            trailing = MaterialSymbols.Rounded.ChevronRight,
        )
        is Filter.Sort -> TvPanelRow(
            label = filter.name,
            selected = false,
            onClick = { onOpen(filter) },
            modifier = modifier,
            supporting = filter.state?.let { selection ->
                listOfNotNull(
                    filter.values.getOrNull(selection.index),
                    stringResource(if (selection.ascending) MR.strings.action_asc else MR.strings.action_desc),
                ).joinToString(" · ")
            },
            trailing = MaterialSymbols.Rounded.ChevronRight,
        )
        is Filter.Group<*> -> TvPanelRow(
            label = filter.name,
            selected = false,
            onClick = { onOpen(filter) },
            modifier = modifier,
            supporting = filter.state.filterIsInstance<Filter<*>>()
                .mapNotNull { child ->
                    when (child) {
                        is Filter.CheckBox -> child.name.takeIf { child.state }
                        is Filter.TriState -> when {
                            child.isIncluded() -> child.name
                            child.isExcluded() -> "−${child.name}"
                            else -> null
                        }
                        else -> null
                    }
                }
                .joinToString(", ")
                .ifEmpty { null },
            trailing = MaterialSymbols.Rounded.ChevronRight,
        )
    }
}

/** The panel a select, sort or group opens: a select closes on a pick, the others stay open until Back. */
@Composable
private fun FilterPanel(
    filter: Filter<*>,
    revision: Int,
    onOpen: (Filter<*>) -> Unit,
    onChange: () -> Unit,
    onDismissRequest: () -> Unit,
) {
    when (filter) {
        is Filter.Select<*> -> TvChoicePanel(
            title = filter.name,
            choices = filter.values.mapIndexed { index, value -> index.toString() to value.toString() },
            current = filter.state.toString(),
            onDismissRequest = onDismissRequest,
            onPick = {
                filter.state = it.toInt()
                onChange()
                onDismissRequest()
            },
        )
        is Filter.Sort -> {
            val selection = filter.state
            TvSidePanel(title = filter.name, onDismissRequest = onDismissRequest) { first ->
                itemsIndexed(filter.values.toList(), key = { index, _ -> index }) { index, label ->
                    // As on the phone: OK on the current sort flips its direction, on another keeps it.
                    val ascending = selection?.ascending?.takeIf { index == selection.index }
                    TvPanelRow(
                        label = label,
                        selected = ascending != null,
                        onClick = {
                            filter.state = Filter.Sort.Selection(
                                index = index,
                                ascending = ascending?.not() ?: selection?.ascending ?: true,
                            )
                            onChange()
                        },
                        modifier = if (index == (selection?.index ?: 0)) Modifier.focusRequester(first) else Modifier,
                        supporting = ascending?.let {
                            stringResource(if (it) MR.strings.action_asc else MR.strings.action_desc)
                        },
                        trailing = when (ascending) {
                            true -> MaterialSymbols.Rounded.ArrowUpward
                            false -> MaterialSymbols.Rounded.ArrowDownward
                            null -> null
                        },
                    )
                }
            }
        }
        is Filter.Group<*> -> TvSidePanel(title = filter.name, onDismissRequest = onDismissRequest) { first ->
            filterItems(filter.state.filterIsInstance<Filter<*>>(), revision, first, onOpen, onChange)
        }
        else -> Unit
    }
}
