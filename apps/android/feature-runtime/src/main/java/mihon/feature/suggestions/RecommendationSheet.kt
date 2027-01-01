package mihon.feature.suggestions

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Search
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.focusRing

/**
 * The tap on a Recommended card: Open in the series' source, Search all sources, View on a provider. The action the
 * user chose last is the filled one. A bottom sheet on a phone; on a TV a side panel with focus on the first action.
 */
@Composable
fun RecommendationSheet(
    card: RecommendedCard,
    title: String,
    sourceName: String,
    lastAction: String,
    modeName: String,
    working: Boolean,
    onOpenInSource: () -> Unit,
    onSearchAll: () -> Unit,
    onView: (Suggestions.Provider) -> Unit,
    onDismiss: () -> Unit,
) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        SheetContent(card, title, sourceName, lastAction, modeName, working, onOpenInSource, onSearchAll, onView)
    }
}

@Composable
private fun SheetContent(
    card: RecommendedCard,
    title: String,
    sourceName: String,
    lastAction: String,
    modeName: String,
    working: Boolean,
    onOpenInSource: () -> Unit,
    onSearchAll: () -> Unit,
    onView: (Suggestions.Provider) -> Unit,
) {
    val first = remember { FocusRequester() }
    LaunchedEffect(Unit) { runCatching { first.requestFocus() } }
    val names = card.providerList.map { providerName(it) }
    Column(
        modifier = Modifier.fillMaxWidth().padding(horizontal = 20.dp, vertical = 20.dp),
        verticalArrangement = Arrangement.spacedBy(10.dp),
    ) {
        Row(horizontalArrangement = Arrangement.spacedBy(12.dp), verticalAlignment = Alignment.CenterVertically) {
            SuggestionCover(card.cover, Modifier.width(48.dp).height(68.dp))
            Column {
                Text(title, fontSize = 17.sp, fontWeight = FontWeight.SemiBold, maxLines = 2)
                Text(
                    stringResource(MR.strings.suggestions_recommended_by, names.joinToString(", ")),
                    fontSize = 12.sp,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        SheetAction(
            icon = MaterialSymbols.Rounded.Book,
            title = stringResource(MR.strings.suggestions_open_in, sourceName),
            subtitle = stringResource(MR.strings.suggestions_open_in_subtitle),
            filled = lastAction != SuggestionsHost.ACTION_ALL,
            enabled = !working,
            onClick = onOpenInSource,
            modifier = Modifier.focusRequester(first),
        )
        SheetAction(
            icon = MaterialSymbols.Rounded.Search,
            title = stringResource(MR.strings.suggestions_search_all),
            subtitle = stringResource(MR.strings.suggestions_search_all_subtitle),
            filled = lastAction == SuggestionsHost.ACTION_ALL,
            enabled = !working,
            onClick = onSearchAll,
        )
        if (card.providerList.isNotEmpty()) {
            Text(
                stringResource(MR.strings.suggestions_view_on),
                fontSize = 12.sp,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(top = 4.dp),
            )
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                card.providerList.forEach { provider ->
                    SheetChip(providerMarkName(provider), onClick = { onView(provider) })
                }
            }
        }
        Text(
            stringResource(MR.strings.suggestions_remembered, modeName),
            fontSize = 12.sp,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(top = 6.dp),
        )
    }
}

@Composable
private fun providerMarkName(provider: Suggestions.Provider): String =
    if (provider == Suggestions.Provider.MYANIMELIST) providerMark(provider) else providerName(provider)

@Composable
private fun focusRingModifier(shape: RoundedCornerShape): Modifier = Modifier.focusRing()

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun SheetAction(
    icon: ImageVector,
    title: String,
    subtitle: String,
    filled: Boolean,
    enabled: Boolean,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val shape = RoundedCornerShape(14.dp)
    val ring = focusRingModifier(shape)
    val container = if (filled) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.surfaceContainerHighest
    val onContainer = if (filled) MaterialTheme.colorScheme.onPrimary else MaterialTheme.colorScheme.onSurface
    Row(
        modifier = modifier
            .fillMaxWidth()
            .then(ring)
            .clip(shape)
            .background(container)
            .clickable(enabled = enabled, role = Role.Button, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(icon, contentDescription = null, tint = onContainer, modifier = Modifier.size(22.dp))
        Column {
            Text(title, color = onContainer, fontSize = 15.sp, fontWeight = FontWeight.SemiBold)
            Text(subtitle, color = onContainer.copy(alpha = 0.75f), fontSize = 12.sp)
        }
    }
}

@Composable
private fun SheetChip(label: String, onClick: () -> Unit) {
    val shape = RoundedCornerShape(20.dp)
    val ring = focusRingModifier(shape)
    Text(
        text = label,
        fontSize = 13.sp,
        fontWeight = FontWeight.Medium,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier
            .then(ring)
            .clip(shape)
            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.12f))
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 8.dp),
    )
}
