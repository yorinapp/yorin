package mihon.feature.translation

import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.FilterChip
import androidx.compose.material3.ListItem
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import mihon.app.di.appGraph
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationProviders

/** From, To and Translate with, as the sheets of the books and pictures show them (the defaults come from Settings). */
class TranslationChoices(val service: TranslationService) {
    var from by mutableStateOf(service.prefs.source.get())
    var to by mutableStateOf(service.prefs.effectiveTarget())
    var mode by mutableStateOf(service.prefs.mode.get())

    /** Remembers the choice as the new default, as the sheets do when Translate is pressed. */
    fun save() {
        service.prefs.source.set(from)
        service.prefs.target.set(to)
        service.prefs.mode.set(mode)
    }

    fun config() = service.config(mode, from, to)
}

@Composable
fun rememberTranslationChoices(): TranslationChoices {
    val service = LocalContext.current.appGraph.translationService
    return remember { TranslationChoices(service) }
}

@Composable
fun TranslationChoicesColumn(choices: TranslationChoices) {
    val service = choices.service
    var picking by remember { mutableStateOf<String?>(null) }
    Column(verticalArrangement = Arrangement.spacedBy(4.dp)) {
        ListItem(
            headlineContent = { Text(stringResource(MR.strings.translation_source)) },
            supportingContent = {
                Text(
                    if (choices.from == TranslationLanguages.AUTO) {
                        stringResource(MR.strings.translation_detect)
                    } else {
                        TranslationLanguageNames.name(choices.from)
                    },
                )
            },
            modifier = Modifier.clickable { picking = "from" },
        )
        ListItem(
            headlineContent = { Text(stringResource(MR.strings.translation_target)) },
            supportingContent = { Text(TranslationLanguageNames.name(choices.to)) },
            modifier = Modifier.clickable { picking = "to" },
        )
        Text(stringResource(MR.strings.translation_with), style = MaterialTheme.typography.labelLarge)
        Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            listOf(
                "online" to MR.strings.translation_online,
                "device" to MR.strings.translation_device,
                "key" to MR.strings.translation_key,
            ).forEach { (id, label) ->
                FilterChip(
                    selected = choices.mode == id,
                    onClick = { choices.mode = id },
                    enabled = (id != "key" || service.ready("key")) &&
                        (id != "device" || service.deviceSupports(choices.to)),
                    label = { Text(stringResource(label)) },
                )
            }
        }
        Text(
            when (choices.mode) {
                "online" -> stringResource(MR.strings.translation_online_note)
                "device" -> stringResource(MR.strings.translation_device_note)
                else -> stringResource(
                    MR.strings.translation_key_note,
                    TranslationProviders.provider(service.prefs.provider.get())?.name.orEmpty(),
                )
            },
            style = MaterialTheme.typography.bodySmall,
        )
    }
    picking?.let { which ->
        val codes = TranslationLanguages.all.map { it.code }
        val all = if (which == "from") listOf(TranslationLanguages.AUTO) + codes else codes
        AlertDialog(
            onDismissRequest = { picking = null },
            confirmButton = {
                TextButton(onClick = { picking = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
            text = {
                LazyColumn {
                    items(all) { code ->
                        ListItem(
                            headlineContent = {
                                Text(
                                    if (code == TranslationLanguages.AUTO) {
                                        stringResource(MR.strings.translation_detect)
                                    } else {
                                        TranslationLanguageNames.name(code)
                                    },
                                )
                            },
                            modifier = Modifier.clickable {
                                if (which == "from") choices.from = code else choices.to = code
                                picking = null
                            },
                        )
                    }
                }
            },
        )
    }
}
