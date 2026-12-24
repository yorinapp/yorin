package mihon.feature.media.stremio.importer.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.luminance
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import mihon.feature.media.stremio.importer.StremioImportResult
import mihon.feature.media.stremio.importer.StremioImporter
import mihon.feature.media.stremio.importer.StremioImporter.FailureKind
import mihon.feature.media.stremio.importer.StremioImporter.Phase
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Hub
import mihon.icons.materialsymbols.rounded.Schedule
import mihon.icons.materialsymbols.rounded.VideoLibrary
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.util.LocalIsTv
import java.io.File

/** The pink of the Import button: the canvas's lighter pink, which takes dark text at 6.3:1 (white on #E91E7A is 4.26:1). */
private val ImportFill = Color(0xFFF06AA5)
private val OnImportFill = Color(0xFF1A0A12)

/** Accent text: the lighter pink on dark themes, a deeper one on light (the lighter one is 2.8:1 on white). */
@Composable
internal fun stremioAccentText(): Color =
    if (MaterialTheme.colorScheme.background.luminance() < 0.5f) ImportFill else Color(0xFFB0125F)

/** Settings › Tracking › Import from Stremio on a phone: link code, preview, progress, result, in one screen. */
class StremioImportScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val importer = remember { context.appGraph.stremioImporter }

        LaunchedEffect(Unit) { StremioImportDemo.apply(context, importer) }
        DisposableEffect(Unit) {
            onDispose { if (!importer.isImporting) importer.reset() }
        }

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.stremio_import_title),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            Column(Modifier.padding(padding).fillMaxSize().verticalScroll(rememberScrollState())) {
                StremioImportBody(importer, onClose = navigator::pop)
            }
        }
    }
}

/** What the flow shows for its current phase; [onClose] leaves it (Cancel, Done). */
@Composable
internal fun StremioImportBody(importer: StremioImporter, onClose: () -> Unit) {
    val phase by importer.phase.collectAsStateWithLifecycle()
    when (val current = phase) {
        Phase.Idle, Phase.Loading -> Busy(stringResource(MR.strings.stremio_reading))
        is Phase.Linking -> StremioLinkContent(link = current.link, onCancel = {
            importer.reset()
            onClose()
        })
        Phase.Preview -> PreviewContent(importer)
        is Phase.Importing -> ImportingContent(current, importer)
        Phase.Finished -> ResultContent(importer) {
            importer.reset()
            onClose()
        }
        is Phase.Failed -> FailedContent(current, importer)
    }
}

@Composable
internal fun StremioPrimaryButton(text: String, onClick: () -> Unit, modifier: Modifier = Modifier) {
    Button(
        onClick = onClick,
        modifier = modifier.fillMaxWidth().heightIn(min = 52.dp),
        shape = RoundedCornerShape(26.dp),
        colors = ButtonDefaults.buttonColors(containerColor = ImportFill, contentColor = OnImportFill),
    ) {
        Text(text, style = MaterialTheme.typography.titleMedium)
    }
}

@Composable
private fun Busy(text: String) {
    Column(
        Modifier.fillMaxWidth().padding(vertical = 96.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        CircularProgressIndicator(color = stremioAccentText())
        Text(text, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun PreviewContent(importer: StremioImporter) {
    val preview by importer.preview.collectAsStateWithLifecycle()
    val choices by importer.choices.collectAsStateWithLifecycle()
    Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(Modifier.padding(horizontal = 20.dp)) {
            Text(
                stringResource(MR.strings.stremio_found),
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.ExtraBold,
            )
            if (preview.email.isNotEmpty()) {
                Text(
                    stringResource(MR.strings.stremio_signed_in_as, preview.email),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Row(Modifier.padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            Tile(preview.movies, stringResource(MR.strings.stremio_movies), Modifier.weight(1f))
            Tile(preview.shows, stringResource(MR.strings.stremio_shows), Modifier.weight(1f))
            Tile(preview.anime, stringResource(MR.strings.stremio_anime), Modifier.weight(1f))
        }
        GroupedSection(footer = stringResource(MR.strings.stremio_cant_place_note)) {
            GroupedRow(
                stringResource(MR.strings.stremio_in_progress),
                value = preview.inProgress.format(),
                chevron = false,
            )
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_episodes_watched),
                value = preview.episodesWatched.format(),
                chevron = false,
            )
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_cant_place),
                value = preview.cantPlace.format(),
                chevron = false,
            )
        }
        GroupedSection(
            header = stringResource(MR.strings.stremio_section_import),
            footer = stringResource(MR.strings.stremio_preview_note),
        ) {
            GroupedSwitchRow(
                title = stringResource(MR.strings.stremio_choice_library),
                subtitle = stringResource(MR.strings.stremio_choice_library_summary, preview.libraryCount),
                icon = MaterialSymbols.Rounded.VideoLibrary,
                iconColor = IosColors.Blue,
                checked = choices.library,
                onCheckedChange = { on -> importer.setChoices { it.copy(library = on) } },
            )
            GroupedDivider()
            GroupedSwitchRow(
                title = stringResource(MR.strings.stremio_choice_progress),
                subtitle = stringResource(MR.strings.stremio_choice_progress_summary),
                icon = MaterialSymbols.Rounded.Schedule,
                iconColor = IosColors.Indigo,
                checked = choices.progress,
                onCheckedChange = { on -> importer.setChoices { it.copy(progress = on) } },
            )
            GroupedDivider()
            GroupedSwitchRow(
                title = stringResource(MR.strings.stremio_choice_addons, preview.addons),
                subtitle = stringResource(MR.strings.stremio_choice_addons_summary),
                icon = MaterialSymbols.Rounded.Hub,
                iconColor = IosColors.Gray,
                checked = choices.addons,
                onCheckedChange = { on -> importer.setChoices { it.copy(addons = on) } },
            )
        }
        StremioPrimaryButton(
            stringResource(MR.strings.stremio_start),
            onClick = importer::start,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
        )
    }
}

@Composable
private fun Tile(value: Int, title: String, modifier: Modifier) {
    Column(
        modifier.clip(RoundedCornerShape(16.dp)).background(MaterialTheme.colorScheme.card).padding(12.dp),
    ) {
        Text(
            value.format(),
            style = MaterialTheme.typography.headlineMedium,
            fontWeight = FontWeight.ExtraBold,
            maxLines = 1,
        )
        Text(title, style = MaterialTheme.typography.bodySmall, color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
}

@Composable
private fun ImportingContent(phase: Phase.Importing, importer: StremioImporter) {
    Column(
        Modifier.fillMaxWidth().padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        LinearProgressIndicator(
            progress = { if (phase.total == 0) 0f else phase.done.toFloat() / phase.total },
            modifier = Modifier.fillMaxWidth(),
            color = stremioAccentText(),
        )
        Text(
            stringResource(MR.strings.stremio_running, minOf(phase.done + 1, phase.total), phase.total),
            style = MaterialTheme.typography.titleMedium,
        )
        Text(
            phase.current,
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            maxLines = 1,
        )
        Text(
            stringResource(MR.strings.stremio_running_note),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        TextButton(onClick = importer::cancel) {
            Text(stringResource(MR.strings.stremio_stop), color = MaterialTheme.colorScheme.error)
        }
    }
}

@Composable
private fun ResultContent(importer: StremioImporter, onDone: () -> Unit) {
    val result by importer.result.collectAsStateWithLifecycle()
    var showingSkipped by remember { mutableStateOf(false) }
    Column(Modifier.padding(vertical = 8.dp), verticalArrangement = Arrangement.spacedBy(8.dp)) {
        Column(
            Modifier.fillMaxWidth().padding(horizontal = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Icon(
                imageVector = MaterialSymbols.Rounded.Check,
                contentDescription = null,
                tint = stremioAccentText(),
            )
            Text(
                stringResource(MR.strings.stremio_result_title),
                style = MaterialTheme.typography.headlineSmall,
                fontWeight = FontWeight.ExtraBold,
            )
            Text(
                stringResource(MR.strings.stremio_result_summary),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
        }
        GroupedSection {
            GroupedRow(stringResource(MR.strings.stremio_result_added), value = result.added.format(), chevron = false)
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_result_already),
                subtitle = stringResource(MR.strings.stremio_result_already_summary),
                value = result.alreadyThere.format(),
                chevron = false,
            )
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_result_episodes),
                value = result.episodesWatched.format(),
                chevron = false,
            )
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_result_resume),
                value = result.resumePoints.format(),
                chevron = false,
            )
            GroupedDivider(16.dp)
            GroupedRow(
                stringResource(MR.strings.stremio_result_addons),
                subtitle = result.addonsSkipped.takeIf { it > 0 }
                    ?.let { stringResource(MR.strings.stremio_result_addons_skipped, it) },
                value = result.addonsAdded.format(),
                chevron = false,
            )
        }
        if (result.skippedTitles.isNotEmpty()) {
            GroupedSection(header = stringResource(MR.strings.stremio_skipped_header, result.skippedTitles.size)) {
                GroupedRow(
                    stringResource(MR.strings.stremio_skipped_title, result.skippedTitles.size),
                    subtitle = stringResource(MR.strings.stremio_skipped_summary),
                    chevron = false,
                    trailing = {
                        Text(
                            stringResource(MR.strings.stremio_show_skipped),
                            style = MaterialTheme.typography.labelLarge,
                            fontWeight = FontWeight.Bold,
                            color = stremioAccentText(),
                            modifier = Modifier
                                .clip(RoundedCornerShape(50))
                                .background(stremioAccentText().copy(alpha = 0.16f))
                                .clickable { showingSkipped = true }
                                .padding(horizontal = 12.dp, vertical = 8.dp),
                        )
                    },
                )
            }
        }
        GroupedSectionFooter(stringResource(MR.strings.stremio_result_again))
        StremioPrimaryButton(
            stringResource(MR.strings.stremio_done),
            onClick = onDone,
            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
        )
    }
    if (showingSkipped) SkippedDialog(result) { showingSkipped = false }
}

@Composable
private fun SkippedDialog(result: StremioImportResult, onDismiss: () -> Unit) {
    AlertDialog(
        onDismissRequest = onDismiss,
        title = { Text(stringResource(MR.strings.stremio_skipped_header, result.skippedTitles.size)) },
        text = {
            Column(Modifier.heightIn(max = 360.dp).verticalScroll(rememberScrollState())) {
                result.skippedTitles.forEach { Text(it, Modifier.padding(vertical = 6.dp)) }
            }
        },
        confirmButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.stremio_done)) } },
    )
}

@Composable
private fun FailedContent(phase: Phase.Failed, importer: StremioImporter) {
    val message = when (phase.failure.kind) {
        FailureKind.SESSION_ENDED -> stringResource(MR.strings.stremio_error_session)
        FailureKind.CODE_EXPIRED -> stringResource(MR.strings.stremio_error_code)
        FailureKind.OFFLINE -> stringResource(MR.strings.stremio_error_offline)
        FailureKind.UNREACHABLE -> stringResource(MR.strings.stremio_error_unreachable)
        FailureKind.API -> phase.failure.message.orEmpty()
    }
    Column(
        Modifier.fillMaxWidth().padding(24.dp),
        horizontalAlignment = Alignment.CenterHorizontally,
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        Icon(
            imageVector = MaterialSymbols.Rounded.Error,
            contentDescription = null,
            tint = IosColors.Orange,
        )
        Text(message, textAlign = TextAlign.Center)
        StremioPrimaryButton(
            stringResource(
                if (phase.signInAgain) MR.strings.stremio_sign_in_again else MR.strings.stremio_try_again,
            ),
            onClick = importer::retry,
        )
    }
}

private fun Int.format(): String = "%,d".format(this)
