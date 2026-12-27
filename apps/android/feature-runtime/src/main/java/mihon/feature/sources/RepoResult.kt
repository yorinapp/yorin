package mihon.feature.sources

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.tachiyomi.util.system.LocaleHelper
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Error
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.util.focusRing

/** The header card of the Add repo screen. */
data class ResultHeader(
    val name: String,
    val line: String,
    val chips: List<String> = emptyList(),
    val signed: Boolean = false,
)

/**
 * What a pasted repository holds, the same for every format: its card, the language chips, one checkbox row per
 * source and the add buttons. [onPick] gets the ticked ids; an already added repository has a Get button per row.
 */
@OptIn(ExperimentalLayoutApi::class)
@Composable
fun RepoResult(
    header: ResultHeader,
    items: List<PickItem>,
    languages: List<String>,
    showEvery: Boolean,
    ticked: Set<String>,
    busy: Boolean,
    primary: @Composable (Int) -> String,
    onPick: (Set<String>) -> Unit,
    modifier: Modifier = Modifier,
    error: String? = null,
    notes: List<String> = emptyList(),
    alreadyAdded: Boolean = false,
    /** Adds the repository without installing anything; null when this kind has no such thing. */
    onOnlyAdd: (() -> Unit)? = null,
    /** The button works with nothing ticked (a file that lists nothing until it is added). */
    needsPick: Boolean = true,
) {
    val context = LocalContext.current
    val visible = remember(items, languages, showEvery) {
        items.associateWith { it.visibleLanguages(languages, showEvery) }
    }
    val (shown, others) = remember(visible) {
        items.sortedWith(compareBy({ !it.popular }, { it.name.lowercase() }))
            .partition { visible.getValue(it).isNotEmpty() }
    }
    var picked by remember(items, ticked) { mutableStateOf(ticked) }
    var off by remember(items) { mutableStateOf(emptySet<String>()) }
    var showOthers by remember(items) { mutableStateOf(false) }
    val mine = remember(languages) { languages.map(LanguageGroups::code).filter { it != LanguageGroups.ALL } }
    val chips = remember(visible, mine) { mine.map { code -> code to shown.count { code in visible.getValue(it) } } }
        .filter { it.second > 0 }
    val moreLanguages = remember(items, mine) {
        items.flatMap {
            it.langs
        }.map(LanguageGroups::code).distinct().count { it !in mine && it != LanguageGroups.ALL }
    }
    val inChips = shown.filter { item ->
        visible.getValue(item).any { it !in off || it == LanguageGroups.ALL }
    }
    val rows = if (showOthers) inChips + others else inChips
    val pickable = rows.filter { !it.installed && it.unsupported == null }.map { it.id }
    val installedCount = items.count { it.installed }
    val chosen = picked.intersect(items.filter { !it.installed && it.unsupported == null }.map { it.id }.toSet())

    Column(modifier) {
        LazyColumn(Modifier.weight(1f, fill = false)) {
            item(key = "header") { HeaderCard(header) }
            items(notes) { Note(it) }
            if (alreadyAdded) {
                item(key = "added") {
                    Text(
                        stringResource(MR.strings.src_already_added, installedCount),
                        style = MaterialTheme.typography.bodyMedium,
                        fontWeight = FontWeight.SemiBold,
                        color = IosColors.Green,
                        modifier = Modifier.padding(horizontal = 16.dp, vertical = 4.dp).fillMaxWidth()
                            .clip(RoundedCornerShape(14.dp)).background(IosColors.Green.copy(alpha = 0.14f))
                            .padding(horizontal = 12.dp, vertical = 10.dp),
                    )
                }
            }
            if (items.isNotEmpty() && !alreadyAdded) {
                item(key = "pick") {
                    Row(
                        Modifier.fillMaxWidth().padding(start = 20.dp, end = 8.dp, top = 8.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        Text(
                            stringResource(MR.strings.src_pick_header).uppercase(),
                            style = MaterialTheme.typography.labelMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.weight(1f),
                        )
                        TextButton(
                            onClick = {
                                picked =
                                    if (picked.containsAll(pickable)) picked - pickable.toSet() else picked + pickable
                            },
                        ) { Text(stringResource(MR.strings.src_select_all, pickable.size)) }
                    }
                }
            }
            if (chips.isNotEmpty() && (moreLanguages > 0 || chips.size > 1)) {
                item(key = "chips") {
                    FlowRow(
                        Modifier.padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        chips.forEach { (code, count) ->
                            FilterPill(
                                selected = code !in off,
                                onClick = { off = if (code in off) off - code else off + code },
                                label = { Text(LocaleHelper.getSourceDisplayName(code, context) + " " + count) },
                            )
                        }
                        if (moreLanguages > 0) {
                            FilterPill(
                                selected = showOthers,
                                onClick = { showOthers = !showOthers },
                                label = {
                                    Text(
                                        pluralStringResource(
                                            MR.plurals.src_more_languages,
                                            moreLanguages,
                                            moreLanguages,
                                        ),
                                    )
                                },
                            )
                        }
                    }
                }
            }
            item(key = "gap") { Spacer(Modifier.height(8.dp)) }
            val footer = !showOthers && others.isNotEmpty()
            val count = rows.size + if (footer) 1 else 0
            itemsIndexed(rows, key = { _, it -> it.id }) { index, item ->
                Column(Modifier.groupedRow(index, count)) {
                    if (index > 0) HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp)
                    PickRow(
                        item = item,
                        langs = visible.getValue(item).ifEmpty { item.langs.map(LanguageGroups::code) },
                        checked = item.id in picked,
                        getOnly = alreadyAdded,
                        busy = busy,
                        onToggle = { picked = if (item.id in picked) picked - item.id else picked + item.id },
                        onGet = { onPick(setOf(item.id)) },
                    )
                }
            }
            if (footer) {
                item(key = "others") {
                    Column(Modifier.groupedRow(rows.size, count)) {
                        if (rows.isNotEmpty()) HorizontalDivider(thickness = 0.5.dp)
                        Text(
                            stringResource(MR.strings.src_more_other_languages, others.size),
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.fillMaxWidth().focusRing().clickable { showOthers = true }
                                .padding(horizontal = 16.dp, vertical = 14.dp),
                        )
                    }
                }
            }
        }
        error?.let { Text(it, color = IosColors.Red, modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp)) }
        if (!alreadyAdded) {
            HorizontalDivider(thickness = 0.5.dp)
            Column(
                Modifier.padding(horizontal = 16.dp, vertical = 10.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
            ) {
                Button(
                    onClick = { onPick(chosen) },
                    enabled = !busy && (!needsPick || chosen.isNotEmpty()),
                    modifier = Modifier.fillMaxWidth().height(52.dp),
                ) {
                    if (busy) {
                        CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    } else {
                        Text(primary(chosen.size))
                    }
                }
                if (onOnlyAdd != null) {
                    TextButton(onClick = onOnlyAdd, enabled = !busy) {
                        Text(stringResource(MR.strings.src_only_add_repo))
                    }
                }
            }
        }
    }
}

@Composable
private fun Note(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(horizontal = 20.dp, vertical = 2.dp),
    )
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun HeaderCard(header: ResultHeader) {
    Column(
        Modifier.padding(horizontal = 16.dp, vertical = 8.dp).fillMaxWidth()
            .clip(RoundedCornerShape(18.dp)).background(MaterialTheme.colorScheme.card).padding(14.dp),
    ) {
        Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
            SourceMono(header.name, null, 46.dp)
            Column {
                Text(header.name, style = MaterialTheme.typography.titleMedium, fontWeight = FontWeight.Bold)
                Text(
                    header.line,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (header.signed || header.chips.isNotEmpty()) {
            FlowRow(
                Modifier.padding(top = 12.dp),
                horizontalArrangement = Arrangement.spacedBy(6.dp),
                verticalArrangement = Arrangement.spacedBy(6.dp),
            ) {
                if (header.signed) Badge(stringResource(MR.strings.src_signed), IosColors.Green)
                header.chips.forEach { Badge(it, MaterialTheme.colorScheme.onSurfaceVariant) }
            }
        }
    }
}

@Composable
private fun Badge(text: String, color: androidx.compose.ui.graphics.Color) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.Bold,
        color = color,
        modifier = Modifier.clip(RoundedCornerShape(8.dp)).background(color.copy(alpha = 0.14f))
            .padding(horizontal = 8.dp, vertical = 3.dp),
    )
}

@Composable
private fun PickRow(
    item: PickItem,
    langs: List<String>,
    checked: Boolean,
    getOnly: Boolean,
    busy: Boolean,
    onToggle: () -> Unit,
    onGet: () -> Unit,
) {
    val context = LocalContext.current
    val checkable = !getOnly && !item.installed && item.unsupported == null
    Row(
        Modifier.fillMaxWidth()
            .then(
                if (checkable) {
                    Modifier.focusRing().clickable(role = Role.Checkbox, onClick = onToggle)
                } else {
                    Modifier
                },
            )
            .defaultMinSize(minHeight = 60.dp)
            .padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        if (!getOnly) Checkbox(checked && checkable, checkable)
        SourceMono(item.name, item.icon, 36.dp)
        Column(Modifier.weight(1f)) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                Text(
                    item.name,
                    fontWeight = FontWeight.SemiBold,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f, fill = false),
                )
                val badge = when {
                    item.popular -> stringResource(MR.strings.src_badge_popular)
                    item.nsfw -> "18+"
                    else -> null
                }
                badge?.let { Badge(it, MaterialTheme.colorScheme.primary) }
            }
            val names = LanguageGroups.pickNames(langs)
            val language = when {
                item.langs.isEmpty() -> null
                names != null -> names.joinToString(", ") { LocaleHelper.getSourceDisplayName(it, context) }
                else -> pluralStringResource(MR.plurals.src_lang_count, langs.size, langs.size)
            }
            Text(
                item.unsupported ?: listOfNotNull(
                    language,
                    item.version.takeIf { it.isNotBlank() }?.let { "v$it" },
                    stringResource(MR.strings.src_no_icon).takeIf { item.icon == null },
                ).joinToString(" · "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = if (item.unsupported != null) 3 else 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        when {
            item.installed -> Text(
                stringResource(MR.strings.src_done),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            getOnly && item.unsupported == null -> FilledTonalButton(onClick = onGet, enabled = !busy) {
                Text(stringResource(MR.strings.src_get))
            }
        }
    }
}

@Composable
private fun Checkbox(checked: Boolean, enabled: Boolean) {
    val ring = if (enabled) MaterialTheme.colorScheme.outline else MaterialTheme.colorScheme.outlineVariant
    Box(
        Modifier.size(24.dp).clip(CircleShape)
            .then(
                if (checked) {
                    Modifier.background(MaterialTheme.colorScheme.primary)
                } else {
                    Modifier.border(2.dp, ring, CircleShape)
                },
            ),
        contentAlignment = Alignment.Center,
    ) {
        if (checked) {
            Icon(MaterialSymbols.Rounded.Check, null, Modifier.size(16.dp), MaterialTheme.colorScheme.onPrimary)
        }
    }
}

/** Placeholder rows while the link is read. */
@Composable
fun RepoResultSkeleton(link: String) {
    val block = MaterialTheme.colorScheme.surfaceContainerHighest

    @Composable
    fun Bar(width: Float, height: Int) {
        Box(Modifier.fillMaxWidth(width).height(height.dp).clip(CircleShape).background(block))
    }

    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        LinkText(link)
        Row(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(MaterialTheme.colorScheme.card)
                .padding(14.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Box(Modifier.size(46.dp).clip(RoundedCornerShape(12.dp)).background(block))
            Column(verticalArrangement = Arrangement.spacedBy(7.dp)) {
                Bar(0.6f, 14)
                Bar(0.8f, 10)
            }
        }
        Text(stringResource(MR.strings.src_reading), style = MaterialTheme.typography.bodySmall)
        Column(Modifier.clip(RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.card)) {
            repeat(5) {
                Row(
                    Modifier.fillMaxWidth().padding(horizontal = 14.dp, vertical = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(12.dp),
                ) {
                    Box(Modifier.size(24.dp).clip(CircleShape).background(block))
                    Box(Modifier.size(36.dp).clip(RoundedCornerShape(10.dp)).background(block))
                    Column(verticalArrangement = Arrangement.spacedBy(6.dp)) {
                        Bar(0.7f, 12)
                        Bar(0.45f, 10)
                    }
                }
            }
        }
    }
}

/** A link that couldn't be read, with Retry. */
@Composable
fun RepoResultError(link: String, message: String, onRetry: () -> Unit) {
    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        LinkText(link)
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(18.dp)).background(MaterialTheme.colorScheme.card)
                .padding(20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Icon(MaterialSymbols.Rounded.Error, null, Modifier.size(28.dp), IosColors.Red)
            Text(
                stringResource(MR.strings.src_cant_read),
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.Bold,
            )
            Text(message, color = MaterialTheme.colorScheme.onSurfaceVariant)
            Button(onClick = onRetry) { Text(stringResource(MR.strings.action_retry)) }
        }
    }
}

@Composable
private fun LinkText(link: String) {
    Text(
        link,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        maxLines = 1,
        overflow = TextOverflow.Ellipsis,
    )
}
