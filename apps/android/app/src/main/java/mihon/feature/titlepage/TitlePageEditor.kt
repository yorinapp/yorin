package mihon.feature.titlepage

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Switch
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.shadow
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AdaptiveSheet
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.tachiyomi.util.system.friendsConfigured
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.ArrowBack
import mihon.icons.materialsymbols.rounded.ArrowDownward
import mihon.icons.materialsymbols.rounded.ArrowUpward
import mihon.icons.materialsymbols.rounded.Close
import mihon.icons.materialsymbols.rounded.MoreHoriz
import mihon.icons.materialsymbols.rounded.Person
import mihon.icons.materialsymbols.rounded.Public
import mihon.icons.materialsymbols.rounded.Schedule
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.roundedfilled.Favorite
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.readableAccent

/** What the preview shows of the open title: its cover, name, other name and the lines under it. */
data class TitlePreviewContent(
    val title: String,
    /** The other name (original or English); shown when the layout says so and it differs. */
    val otherTitle: String? = null,
    val details: List<Pair<ImageVector, String>> = emptyList(),
    val inLibrary: Boolean = false,
    /** Whatever [MangaCover] can load. */
    val cover: Any? = null,
)

/** "Customize page…": the editor in a sheet over the page, with the open title in its preview. */
@Composable
fun TitlePageEditorSheet(
    kind: TitlePageKind,
    content: TitlePreviewContent?,
    onDismiss: () -> Unit,
) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.fillMaxWidth()) {
            Row(
                modifier = Modifier.fillMaxWidth().padding(start = 20.dp, end = 4.dp, top = 8.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(MR.strings.title_page_customize_title),
                    style = MaterialTheme.typography.titleLarge,
                    modifier = Modifier.weight(1f),
                )
                TextButton(onClick = onDismiss, modifier = Modifier.heightIn(min = 48.dp)) {
                    Text(stringResource(MR.strings.action_ok))
                }
            }
            TitlePageEditor(kind = kind, content = content)
        }
    }
}

/** A live preview of the page's header on top and the layout's settings under it. */
@Composable
fun TitlePageEditor(
    kind: TitlePageKind,
    content: TitlePreviewContent?,
    modifier: Modifier = Modifier,
) {
    val state = rememberTitleLayout(kind)
    val layout = state.layout
    var confirmingReset by rememberSaveable { mutableStateOf(false) }
    val available = remember(kind) { TitleAction.available(kind) }

    Column(modifier.fillMaxWidth()) {
        TitlePagePreview(kind, layout, content, Modifier.padding(horizontal = 16.dp, vertical = 8.dp))
        Column(
            modifier = Modifier.weight(1f, fill = false).verticalScroll(rememberScrollState()).padding(bottom = 16.dp),
        ) {
            GroupedSection(header = stringResource(MR.strings.title_page_bar)) {
                Column(
                    Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    SegmentedPicker(
                        options = TitleBarStyle.entries.map { stringResource(it.labelRes) },
                        selectedIndex = layout.barStyle.ordinal,
                        onSelect = { state.update { l -> l.copy(barStyle = TitleBarStyle.entries[it]) } },
                    )
                    Text(stringResource(MR.strings.title_page_icons), style = MaterialTheme.typography.labelLarge)
                    SegmentedPicker(
                        options = TitleIconColor.entries.map { stringResource(it.labelRes) },
                        selectedIndex = layout.iconColor.ordinal,
                        onSelect = { state.update { l -> l.copy(iconColor = TitleIconColor.entries[it]) } },
                    )
                }
            }

            Spacer(Modifier.size(16.dp))
            GroupedSection(
                header = stringResource(MR.strings.title_page_in_bar),
                footer = stringResource(
                    MR.strings.title_page_in_bar_hint,
                    layout.barStyle.maxButtons,
                    stringResource(layout.barStyle.labelRes),
                ),
            ) { BarButtons(state, available) }

            Spacer(Modifier.size(16.dp))
            GroupedSection(header = stringResource(MR.strings.title_page_top_right)) {
                GroupedSwitchRow(
                    title = stringResource(MR.strings.title_page_share_button),
                    subtitle = stringResource(MR.strings.title_page_share_button_hint),
                    checked = layout.topShare,
                    onCheckedChange = { on -> state.update { it.copy(topShare = on) } },
                )
            }

            Spacer(Modifier.size(16.dp))
            GroupedSection(
                header = stringResource(MR.strings.title_page_menu),
                footer = stringResource(MR.strings.title_page_menu_hint),
            ) { MenuEntries(state) }

            Spacer(Modifier.size(16.dp))
            GroupedSection(header = stringResource(MR.strings.title_page_title)) {
                GroupedSwitchRow(
                    title = stringResource(MR.strings.title_page_other_title),
                    subtitle = stringResource(MR.strings.title_page_other_title_hint),
                    checked = layout.showOtherTitle,
                    onCheckedChange = { on -> state.update { it.copy(showOtherTitle = on) } },
                )
            }

            Spacer(Modifier.size(16.dp))
            GroupedSection(footer = stringResource(MR.strings.title_page_same_hint)) {
                GroupedSwitchRow(
                    title = stringResource(MR.strings.title_page_same),
                    checked = state.sameForEveryType,
                    onCheckedChange = state::setSameForEveryType,
                )
                GroupedDivider(startInset = 16.dp)
                GroupedRow(
                    title = stringResource(MR.strings.title_page_reset),
                    titleColor = MaterialTheme.colorScheme.error,
                    chevron = false,
                    onClick = { confirmingReset = true },
                )
            }
        }
    }

    if (confirmingReset) {
        AlertDialog(
            onDismissRequest = { confirmingReset = false },
            title = { Text(stringResource(MR.strings.title_page_reset_confirm)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        state.reset()
                        confirmingReset = false
                    },
                ) { Text(stringResource(MR.strings.title_page_reset), color = MaterialTheme.colorScheme.error) }
            },
            dismissButton = {
                TextButton(onClick = { confirmingReset = false }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

@Composable
private fun BarButtons(state: TitleLayoutState, available: List<TitleAction>) {
    val full = state.layout.barButtons
    val buttons = full.filter { it in available }
    val addable = available.filter { it !in full }
    buttons.forEachIndexed { index, action ->
        val name = stringResource(action.labelRes)
        if (index > 0) GroupedDivider(startInset = 16.dp)
        Row(
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Icon(action.icon, contentDescription = null, tint = MaterialTheme.colorScheme.primary)
            Text(name, modifier = Modifier.weight(1f).padding(horizontal = 12.dp))
            MoveButtons(
                name = name,
                canUp = index > 0,
                canDown = index < buttons.lastIndex,
                onMove = { by ->
                    state.update {
                        it.copy(barButtons = TitlePageLayout.merged(it.barButtons, buttons, buttons.moved(index, by)))
                    }
                },
            )
            IconButton(
                onClick = { state.update { it.copy(barButtons = it.barButtons - action) } },
                modifier = Modifier.size(48.dp),
            ) {
                Icon(MaterialSymbols.Rounded.Close, stringResource(MR.strings.title_page_remove, name))
            }
        }
    }
    if (addable.isNotEmpty()) {
        if (buttons.isNotEmpty()) GroupedDivider(startInset = 16.dp)
        var open by remember { mutableStateOf(false) }
        Box {
            GroupedRow(
                title = stringResource(MR.strings.title_page_add_button),
                icon = MaterialSymbols.Rounded.Add,
                chevron = false,
                onClick = { open = true },
            )
            DropdownMenu(expanded = open, offset = DpOffset.Zero, onDismissRequest = { open = false }) {
                addable.forEach { action ->
                    DropdownMenuItem(
                        text = { Text(stringResource(action.labelRes)) },
                        leadingIcon = { Icon(action.icon, contentDescription = null) },
                        onClick = {
                            open = false
                            state.update { it.copy(barButtons = it.barButtons + action) }
                        },
                    )
                }
            }
        }
    }
}

@Composable
private fun MoveButtons(name: String, canUp: Boolean, canDown: Boolean, onMove: (Int) -> Unit) {
    IconButton(onClick = { onMove(-1) }, enabled = canUp, modifier = Modifier.size(48.dp)) {
        Icon(MaterialSymbols.Rounded.ArrowUpward, stringResource(MR.strings.title_page_move_up, name))
    }
    IconButton(onClick = { onMove(1) }, enabled = canDown, modifier = Modifier.size(48.dp)) {
        Icon(MaterialSymbols.Rounded.ArrowDownward, stringResource(MR.strings.title_page_move_down, name))
    }
}

/** The ⋯ menu's entries for the kind: show or hide each and move it; those the bar or the top right carries are left out. */
@Composable
private fun MenuEntries(state: TitleLayoutState) {
    val layout = state.layout
    val defaults = remember(state.kind) {
        TitleMenuIds.forKind(state.kind)
            .filter { !TitlePageLayout.isAction(it) && (friendsConfigured || (it != "suggest" && it != "recommend")) }
    }
    val order = layout.arranged(defaults)
    order.forEachIndexed { index, id ->
        val name = stringResource(titleMenuLabel(id))
        if (index > 0) GroupedDivider(startInset = 16.dp)
        Row(
            modifier = Modifier.fillMaxWidth().heightIn(min = 48.dp).padding(start = 16.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            Text(name, modifier = Modifier.weight(1f))
            MoveButtons(
                name = name,
                canUp = index > 0,
                canDown = index < order.lastIndex,
                onMove = { by ->
                    state.update {
                        val moved = TitlePageLayout.merged(it.arranged(defaults), order, order.moved(index, by))
                        it.copy(menuOrder = moved)
                    }
                },
            )
            Switch(
                checked = id !in layout.menuHidden,
                onCheckedChange = { shown ->
                    state.update { l ->
                        l.copy(menuHidden = l.menuHidden.filter { it != id } + if (shown) emptyList() else listOf(id))
                    }
                },
                modifier = Modifier.padding(end = 16.dp).semantics { contentDescription = name },
            )
        }
    }
}

private fun <T> List<T>.moved(index: Int, by: Int): List<T> {
    val target = index + by
    if (target !in indices) return this
    return toMutableList().apply { add(target, removeAt(index)) }
}

/**
 * The top of a title page drawn with the layout being edited: the back button and the Share / ⋯ capsule, the cover
 * with the name, other name and detail lines, and the button bar. The open title when there is one, else made-up.
 */
@Composable
fun TitlePagePreview(
    kind: TitlePageKind,
    layout: TitlePageLayout,
    content: TitlePreviewContent?,
    modifier: Modifier = Modifier,
) {
    val colors = MaterialTheme.colorScheme
    val tint = if (layout.iconColor == TitleIconColor.WHITE) colors.onSurface else colors.readableAccent(colors.card)
    val description = stringResource(MR.strings.title_page_preview)
    val sampleTitle = stringResource(MR.strings.title_page_sample_title)
    val title = content?.title ?: sampleTitle
    val other = if (content != null) {
        TitlePageLayout.otherTitle(content.title, content.otherTitle, layout.showOtherTitle)
    } else {
        stringResource(MR.strings.title_page_sample_other).takeIf { layout.showOtherTitle }
    }
    val details = content?.details ?: listOf(
        MaterialSymbols.Rounded.Person to stringResource(MR.strings.title_page_sample_author),
        MaterialSymbols.Rounded.Schedule to stringResource(MR.strings.ongoing),
        MaterialSymbols.Rounded.Public to stringResource(MR.strings.title_page_sample_source),
    )
    val libraryLabel = stringResource(MR.strings.in_library)
    val buttons = TitleAction.available(kind).map { action ->
        val inLibrary = action == TitleAction.LIBRARY && (content?.inLibrary ?: true)
        TitleBarButton(
            action = action,
            label = if (inLibrary) libraryLabel else stringResource(action.labelRes),
            icon = if (inLibrary) MaterialSymbols.RoundedFilled.Favorite else action.icon,
            on = inLibrary,
            onClick = {},
        )
    }
    // The preview is a picture of the page, not controls.
    Column(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(18.dp))
            .background(colors.card)
            .padding(12.dp)
            .clearAndSetSemantics { contentDescription = description },
        verticalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row(Modifier.fillMaxWidth(), verticalAlignment = Alignment.CenterVertically) {
            Box(
                Modifier.size(34.dp).clip(CircleShape).background(colors.surfaceContainerHigh),
                contentAlignment = Alignment.Center,
            ) { Icon(MaterialSymbols.Rounded.ArrowBack, null, tint = tint, modifier = Modifier.size(20.dp)) }
            Box(Modifier.weight(1f))
            Row(
                modifier = Modifier.clip(
                    CircleShape,
                ).background(colors.surfaceContainerHigh).padding(horizontal = 2.dp),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                if (layout.topShare) {
                    Icon(
                        MaterialSymbols.Rounded.Share,
                        null,
                        tint = tint,
                        modifier = Modifier.padding(8.dp).size(20.dp),
                    )
                }
                Icon(
                    MaterialSymbols.Rounded.MoreHoriz,
                    null,
                    tint = tint,
                    modifier = Modifier.padding(8.dp).size(20.dp),
                )
            }
        }
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            val coverModifier = Modifier.size(width = 72.dp, height = 108.dp).shadow(5.dp, RoundedCornerShape(7.dp))
            if (content?.cover != null) {
                MangaCover.Book(data = content.cover, modifier = coverModifier, shape = RoundedCornerShape(7.dp))
            } else {
                Box(
                    coverModifier.clip(RoundedCornerShape(7.dp)).background(
                        Brush.linearGradient(listOf(colors.primary, colors.primary.copy(alpha = 0.4f))),
                    ),
                )
            }
            Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(4.dp)) {
                Text(
                    title,
                    style = MaterialTheme.typography.titleMedium,
                    fontWeight = FontWeight.Bold,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
                other?.let {
                    Text(
                        it,
                        style = MaterialTheme.typography.bodySmall,
                        color = colors.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
                details.forEach { (icon, text) ->
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        Icon(
                            icon,
                            null,
                            tint = colors.onSurfaceVariant,
                            modifier = Modifier.padding(end = 4.dp).size(14.dp),
                        )
                        Text(
                            text,
                            style = MaterialTheme.typography.bodySmall,
                            color = colors.onSurfaceVariant,
                            maxLines = 1,
                            overflow = TextOverflow.Ellipsis,
                        )
                    }
                }
            }
        }
        TitleActionBar(layout, layout.shownIn(buttons.associateBy { it.action }), padding = PaddingValues(0.dp))
    }
}
