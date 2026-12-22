package mihon.feature.titlepage

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalContentColor
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AppBar
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Share
import mihon.icons.materialsymbols.rounded.Tune
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.iosGlassCapsule
import tachiyomi.presentation.core.theme.readableAccent

/**
 * A button of a title page's bar. The page owns what it does and how it looks while on ([icon] is already the
 * filled symbol then); the bar owns how it is drawn.
 */
data class TitleBarButton(
    val action: TitleAction,
    val label: String,
    val icon: ImageVector,
    val on: Boolean = false,
    val onLongClick: (() -> Unit)? = null,
    val onClick: () -> Unit,
)

/** The height of a connected bar and of a compact button. */
private val BarHeight = 52.dp

/** The buttons of [layout] that apply: [available] is what the page offers right now (no web page, no trailer...). */
fun TitlePageLayout.shownIn(available: Map<TitleAction, TitleBarButton>): List<TitleBarButton> =
    shownButtons(available.keys).mapNotNull { available[it] }

/** The button bar under the title: [buttons] in the layout's style and icon colour. */
@Composable
fun TitleActionBar(
    layout: TitlePageLayout,
    buttons: List<TitleBarButton>,
    modifier: Modifier = Modifier,
    padding: PaddingValues = PaddingValues(start = 16.dp, top = 14.dp, end = 16.dp, bottom = 4.dp),
) {
    if (buttons.isEmpty()) return
    val padded = modifier.padding(padding)
    when (layout.barStyle) {
        TitleBarStyle.TILES -> Row(padded, horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            buttons.forEach { Tile(it, layout.iconColor) }
        }
        TitleBarStyle.COMPACT -> Row(padded, horizontalArrangement = Arrangement.spacedBy(4.dp)) {
            buttons.forEach { Round(it, layout.iconColor) }
        }
        TitleBarStyle.CONNECTED -> {
            val beside = TitlePageLayout.labelsBeside(buttons.size)
            Row(
                modifier = padded.fillMaxWidth().height(BarHeight).iosGlassCapsule().clip(CircleShape),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                buttons.forEachIndexed { index, button ->
                    if (index > 0) {
                        Box(
                            Modifier
                                .width(0.5.dp)
                                .height(24.dp)
                                .background(MaterialTheme.colorScheme.onSurface.copy(alpha = 0.15f)),
                        )
                    }
                    Segment(button, layout.iconColor, beside)
                }
            }
        }
    }
}

/** Every glyph takes the chosen colour: the accent with Theme, the text colour with White. */
@Composable
private fun glyphColor(color: TitleIconColor, on: Color): Color =
    if (color ==
        TitleIconColor.WHITE
    ) {
        MaterialTheme.colorScheme.onSurface
    } else {
        MaterialTheme.colorScheme.readableAccent(on)
    }

@OptIn(ExperimentalFoundationApi::class)
private fun Modifier.press(button: TitleBarButton): Modifier =
    combinedClickable(role = Role.Button, onClick = button.onClick, onLongClick = button.onLongClick)

@Composable
private fun RowScope.Tile(button: TitleBarButton, color: TitleIconColor) {
    val colors = MaterialTheme.colorScheme
    val fill = button.on && color == TitleIconColor.THEME
    val content = if (fill) colors.onPrimary else glyphColor(color, colors.card)
    Column(
        modifier = Modifier
            .weight(1f)
            .heightIn(min = 48.dp)
            .clip(RoundedCornerShape(12.dp))
            .background(if (fill) colors.primary else colors.card)
            .press(button)
            .padding(horizontal = 4.dp, vertical = 8.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
    ) {
        Icon(button.icon, contentDescription = null, tint = content, modifier = Modifier.size(24.dp))
        Spacer(Modifier.height(4.dp))
        Text(
            text = button.label,
            color = if (fill) colors.onPrimary else colors.onSurface,
            style = MaterialTheme.typography.labelSmall,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

@Composable
private fun RowScope.Round(button: TitleBarButton, color: TitleIconColor) {
    val colors = MaterialTheme.colorScheme
    val fill = button.on && color == TitleIconColor.THEME
    Column(
        modifier = Modifier.weight(1f).clip(RoundedCornerShape(12.dp)).press(button),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(4.dp),
    ) {
        Box(
            modifier = Modifier.size(BarHeight).clip(CircleShape).background(if (fill) colors.primary else colors.card),
            contentAlignment = Alignment.Center,
        ) {
            Icon(
                button.icon,
                contentDescription = null,
                tint = if (fill) colors.onPrimary else glyphColor(color, colors.card),
                modifier = Modifier.size(24.dp),
            )
        }
        Text(
            text = button.label,
            color = colors.onSurfaceVariant,
            style = MaterialTheme.typography.labelSmall,
            textAlign = TextAlign.Center,
            maxLines = 1,
            overflow = TextOverflow.Ellipsis,
        )
    }
}

/** A segment of the connected bar: a button that is on shows the filled symbol and its label in the text colour. */
@Composable
private fun RowScope.Segment(button: TitleBarButton, color: TitleIconColor, beside: Boolean) {
    val colors = MaterialTheme.colorScheme
    val label = if (color == TitleIconColor.WHITE || button.on) colors.onSurface else colors.onSurfaceVariant
    val icon = glyphColor(color, colors.card)
    Box(
        modifier = Modifier.weight(1f).heightIn(min = BarHeight).press(button).padding(horizontal = 6.dp),
        contentAlignment = Alignment.Center,
    ) {
        if (beside) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Icon(button.icon, null, tint = icon, modifier = Modifier.size(22.dp))
                Text(
                    button.label,
                    color = label,
                    style = MaterialTheme.typography.titleSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        } else {
            Column(
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(2.dp),
            ) {
                Icon(button.icon, null, tint = icon, modifier = Modifier.size(22.dp))
                Text(
                    button.label,
                    color = label,
                    style = MaterialTheme.typography.labelSmall,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}

/** An entry a page offers in its ⋯ menu; [id] is one of [TitleMenuIds]. Several entries may share an id. */
data class TitleMenuEntry(
    val id: String,
    val title: String,
    val icon: ImageVector? = null,
    val onClick: () -> Unit,
)

/**
 * The top bar's actions: Share next to ⋯ when the layout puts it there ([onShare] null when the page has nothing to
 * share), then the ⋯ menu: first the page's actions that aren't in the bar (so none vanishes), then [entries] as the
 * layout orders and hides them, with "Customize page…" always last. [actionEntries] gives the menu entries of an
 * action that has none among [entries] (Library, Tracking...); only actions this title offers have any.
 */
@Composable
fun titleBarActions(
    layout: TitlePageLayout,
    inBar: List<TitleAction>,
    entries: List<TitleMenuEntry>,
    onShare: (() -> Unit)?,
    onCustomize: () -> Unit,
    actionEntries: Map<TitleAction, List<TitleMenuEntry>> = emptyMap(),
): List<AppBar.AppBarAction> {
    val byId = entries.groupBy { it.id }
    val ids = layout.menuItems(entries.map { it.id })
    val pinned = TitlePageLayout.pinned(inBar, layout.topShare)
        .flatMap { actionEntries[it] ?: byId[it.id].orEmpty() }
        .filter { it.id != LIBRARY_CATEGORIES || "editCategories" !in ids }
    val shareTitle = stringResource(MR.strings.action_share)
    val customize = stringResource(MR.strings.title_page_customize)
    return buildList {
        if (layout.topShare && onShare != null) {
            add(AppBar.Action(title = shareTitle, icon = MaterialSymbols.Rounded.Share, onClick = onShare))
        }
        (
            pinned + ids.flatMap {
                byId[it].orEmpty()
            }
            ).forEach { add(AppBar.OverflowAction(it.title, it.icon, it.onClick)) }
        add(AppBar.OverflowAction(customize, MaterialSymbols.Rounded.Tune, onCustomize))
    }
}

/** The id of the "Edit categories" entry that comes with Library while the title is in the library. */
const val LIBRARY_CATEGORIES = "libraryCategories"

/** The pinned entries of Library: add, or remove with Edit categories. */
@Composable
fun libraryMenuEntries(
    inLibrary: Boolean,
    onToggle: () -> Unit,
    onEditCategories: (() -> Unit)?,
): List<TitleMenuEntry> = buildList {
    add(
        TitleMenuEntry(
            id = TitleAction.LIBRARY.id,
            title = stringResource(
                if (inLibrary) MR.strings.title_page_remove_from_library else MR.strings.add_to_library,
            ),
            icon = TitleAction.LIBRARY.icon,
            onClick = onToggle,
        ),
    )
    if (inLibrary && onEditCategories != null) {
        add(
            TitleMenuEntry(
                id = LIBRARY_CATEGORIES,
                title = stringResource(MR.strings.action_edit_categories),
                onClick = onEditCategories,
            ),
        )
    }
}

/** The pinned entry of an action, named and drawn as its button. */
@Composable
fun actionMenuEntry(action: TitleAction, title: String? = null, onClick: () -> Unit): TitleMenuEntry =
    TitleMenuEntry(action.id, title ?: stringResource(action.labelRes), action.icon, onClick)

/** Runs [content] with the top bar icons in the layout's colour: the text colour with White, else the bar's own. */
@Composable
fun TitleBarActionColor(layout: TitlePageLayout, content: @Composable () -> Unit) {
    if (layout.iconColor == TitleIconColor.WHITE) {
        CompositionLocalProvider(LocalContentColor provides MaterialTheme.colorScheme.onSurface, content = content)
    } else {
        content()
    }
}
