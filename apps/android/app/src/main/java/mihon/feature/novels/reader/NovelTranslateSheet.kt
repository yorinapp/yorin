package mihon.feature.novels.reader

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import mihon.app.di.appGraph
import mihon.feature.translation.TranslationChoicesColumn
import mihon.feature.translation.rememberTranslationChoices
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** Translate chapter: languages, engine, then the Original / Translated / Side by side switch. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
internal fun NovelTranslateSheet(model: NovelReaderModel, onDismiss: () -> Unit) {
    val choices = rememberTranslationChoices()
    val prefs = choices.service.prefs
    val translation = model.translation
    val state = translation.state

    ModalBottomSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp),
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(stringResource(MR.strings.translation_book_translate), style = MaterialTheme.typography.titleMedium)
            TranslationChoicesColumn(choices)
            HorizontalDivider()
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                listOf(
                    "original" to MR.strings.translation_book_original,
                    "translated" to MR.strings.translation_book_translated,
                    "both" to MR.strings.translation_book_both,
                ).forEach { (id, label) ->
                    FilterChip(
                        selected = state.show == id,
                        onClick = {
                            prefs.booksShow.set(id)
                            translation.setShow(id)
                        },
                        label = { Text(stringResource(label)) },
                    )
                }
            }
            if (state.running) {
                Text(stringResource(MR.strings.translation_up_to_paragraph, state.upTo))
                OutlinedButton(onClick = translation::stop, Modifier.fillMaxWidth()) {
                    Text(stringResource(MR.strings.translation_book_stop))
                }
            } else {
                Button(
                    onClick = {
                        choices.save()
                        translation.start(choices.config())
                        onDismiss()
                    },
                    modifier = Modifier.fillMaxWidth(),
                ) { Text(stringResource(MR.strings.translation_book_translate)) }
            }
        }
    }
}

/** "Translated up to paragraph 12" with Retry after a failure, or "Translating…" while it runs. */
@Composable
internal fun NovelTranslationBanner(model: NovelReaderModel, modifier: Modifier = Modifier) {
    val service = LocalContext.current.appGraph.translationService
    val state = model.translation.state
    if (!state.running && state.failure == null) return
    Column(modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 6.dp)) {
        Text(
            if (state.failure != null) {
                stringResource(MR.strings.translation_up_to_paragraph, state.upTo)
            } else {
                stringResource(MR.strings.translation_working) + " " +
                    stringResource(MR.strings.translation_up_to_paragraph, state.upTo)
            },
        )
        if (state.failure != null) {
            state.failureMessage?.let { Text(it, style = MaterialTheme.typography.bodySmall) }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                OutlinedButton(onClick = { model.translation.start(service.config()) }) {
                    Text(stringResource(MR.strings.translation_retry))
                }
                listOf("online", "device", "key").filter {
                    it != service.prefs.mode.get() && service.ready(it)
                }.forEach { m ->
                    OutlinedButton(onClick = { model.translation.start(service.config(mode = m)) }) {
                        Text(
                            stringResource(
                                MR.strings.translation_try_other,
                                stringResource(
                                    when (m) {
                                        "online" -> MR.strings.translation_online
                                        "device" -> MR.strings.translation_device
                                        else -> MR.strings.translation_key
                                    },
                                ),
                            ),
                        )
                    }
                }
            }
        }
    }
}
