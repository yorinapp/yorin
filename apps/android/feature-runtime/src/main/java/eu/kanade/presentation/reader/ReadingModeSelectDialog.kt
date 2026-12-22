package eu.kanade.presentation.reader

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.lazy.grid.items
import androidx.compose.material3.Surface
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.tooling.preview.PreviewLightDark
import dev.icerock.moko.resources.StringResource
import eu.kanade.domain.manga.model.readingMode
import eu.kanade.presentation.reader.components.ModeSelectionDialog
import eu.kanade.presentation.theme.TachiyomiPreviewTheme
import eu.kanade.tachiyomi.ui.reader.setting.ReaderSettingsViewModel
import eu.kanade.tachiyomi.ui.reader.setting.ReadingMode
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.SettingsIconGrid
import tachiyomi.presentation.core.components.material.IconToggleButton
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvInitialFocus
import yorin.designsystem.theme.LocalDeviceCapabilities

private val ReadingModesWithoutDefault = ReadingMode.entries - ReadingMode.DEFAULT

@Composable
fun ReadingModeSelectDialog(
    onDismissRequest: () -> Unit,
    viewModel: ReaderSettingsViewModel,
    onChange: (StringResource) -> Unit,
) {
    val manga by viewModel.mangaFlow.collectAsState()
    val readingMode = remember(manga) { ReadingMode.fromPreference(manga?.readingMode?.toInt()) }
    val resolvedMode by viewModel.readingMode.collectAsState()

    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        DialogContent(
            readingMode = readingMode,
            resolvedMode = resolvedMode,
            onChangeReadingMode = {
                viewModel.setReadingMode(it)
                onChange(it.stringRes)
                onDismissRequest()
            },
        )
    }
}

internal class ReadingModeSelection(
    stored: ReadingMode,
    resolved: ReadingMode,
    isTv: Boolean,
    picked: ReadingMode?,
) {
    // Highlight the inherited mode without pinning it to the series on an untouched Apply.
    val initial = if (isTv && stored == ReadingMode.DEFAULT) resolved else stored
    val checked = picked ?: initial
    val toApply = picked ?: stored
    val canRevert = stored != ReadingMode.DEFAULT
}

@Composable
private fun DialogContent(
    readingMode: ReadingMode,
    resolvedMode: ReadingMode,
    onChangeReadingMode: (ReadingMode) -> Unit,
) {
    var picked by remember(readingMode) { mutableStateOf<ReadingMode?>(null) }
    val selection = ReadingModeSelection(
        readingMode,
        resolvedMode,
        LocalDeviceCapabilities.current.isDpad,
        picked,
    )

    ModeSelectionDialog(
        onUseDefault = { onChangeReadingMode(ReadingMode.DEFAULT) }.takeIf { selection.canRevert },
        onApply = { onChangeReadingMode(selection.toApply) },
    ) {
        SettingsIconGrid(MR.strings.pref_category_reading_mode) {
            items(ReadingModesWithoutDefault) { mode ->
                IconToggleButton(
                    checked = mode == selection.checked,
                    onCheckedChange = {
                        picked = mode
                    },
                    modifier = Modifier.then(tvInitialFocus(mode == selection.initial)).fillMaxWidth(),
                    imageVector = mode.icon,
                    title = stringResource(mode.stringRes),
                )
            }
        }
    }
}

@PreviewLightDark
@Composable
private fun DialogContentPreview() {
    TachiyomiPreviewTheme {
        Surface {
            Column {
                DialogContent(
                    readingMode = ReadingMode.DEFAULT,
                    resolvedMode = ReadingMode.RIGHT_TO_LEFT,
                    onChangeReadingMode = {},
                )

                DialogContent(
                    readingMode = ReadingMode.LEFT_TO_RIGHT,
                    resolvedMode = ReadingMode.LEFT_TO_RIGHT,
                    onChangeReadingMode = {},
                )
            }
        }
    }
}
