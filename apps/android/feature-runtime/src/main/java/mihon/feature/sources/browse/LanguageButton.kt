package mihon.feature.sources.browse

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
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
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionFilterScreen
import eu.kanade.tachiyomi.util.system.LocaleHelper
import mihon.app.di.appGraph
import mihon.feature.media.ui.MediaMode
import mihon.feature.sources.LanguageGroups
import tachiyomi.presentation.core.util.focusRing
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** "EN ▾": the language a grouped source opens in, with a menu of its others. */
@Composable
fun LanguageButton(entry: BrowseEntry, onPick: (BrowseEntry) -> Unit, onLanguages: () -> Unit) {
    val context = LocalContext.current
    var open by remember { mutableStateOf(false) }
    val label = stringResource(MR.strings.src_language_for, entry.name)
    Box {
        Row(
            Modifier
                .clip(CircleShape)
                .background(MaterialTheme.colorScheme.surfaceContainerHighest)
                .focusRing()
                .clickable(role = Role.Button) { open = true }
                .semantics { contentDescription = label }
                .padding(start = 10.dp, end = 6.dp, top = 5.dp, bottom = 5.dp),
            verticalAlignment = Alignment.CenterVertically,
        ) {
            val code = LanguageGroups.code(entry.lang)
            Text(
                if (code == LanguageGroups.ALL) {
                    LocaleHelper.getSourceDisplayName(code, context)
                } else {
                    code.uppercase()
                },
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.Bold,
            )
            Icon(MaterialSymbols.Rounded.KeyboardArrowDown, null, Modifier.size(16.dp))
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            Text(
                stringResource(MR.strings.src_opens_in, entry.name),
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                modifier = Modifier.padding(horizontal = 16.dp, vertical = 6.dp),
            )
            entry.variants.forEach { variant ->
                val code = LanguageGroups.code(variant.lang)
                DropdownMenuItem(
                    text = { Text(LocaleHelper.getSourceDisplayName(code, context)) },
                    trailingIcon = if (variant.key == entry.key) {
                        { Icon(MaterialSymbols.Rounded.Check, null) }
                    } else {
                        null
                    },
                    onClick = {
                        open = false
                        onPick(variant.copy(groupId = entry.groupId))
                    },
                )
            }
            DropdownMenuItem(
                text = {
                    Text(
                        if (entry.hiddenLanguages > 0) {
                            stringResource(MR.strings.src_more_source_languages, entry.hiddenLanguages)
                        } else {
                            stringResource(MR.strings.src_source_languages_link)
                        },
                    )
                },
                onClick = {
                    open = false
                    onLanguages()
                },
            )
        }
    }
}

/** The language button of a source screen's title; [onSwitch] opens the same source in another language. */
@Composable
fun SourceLanguageSwitch(mode: MediaMode, sourceId: Long, onSwitch: (Long) -> Unit) {
    val context = LocalContext.current
    val navigator = LocalNavigator.current
    val entry = rememberGroupedEntries(mode).sources.firstOrNull { sourceId in it.choiceIds } ?: return
    val own = entry.variants.firstOrNull { it.choiceId == sourceId }?.takeIf { entry.variants.size > 1 } ?: return
    LanguageButton(
        own.copy(
            name = entry.name,
            variants = entry.variants,
            groupId = entry.groupId,
            hiddenLanguages = entry.hiddenLanguages,
        ),
        onPick = { picked ->
            context.appGraph.sourcePreferences.chooseLanguage(picked.groupId, picked.lang)
            picked.choiceId?.takeIf { it != sourceId }?.let(onSwitch)
        },
        onLanguages = { navigator?.push(ExtensionFilterScreen()) },
    )
}
