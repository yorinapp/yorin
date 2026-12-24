package mihon.feature.updateerrors

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.manga.components.MangaCover
import eu.kanade.presentation.util.Screen
import eu.kanade.presentation.util.relativeTimeSpanString
import mihon.app.di.appGraph
import mihon.feature.migration.config.MigrationConfigScreen
import mihon.feature.novels.ui.GeneratedNovelCover
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.CloudOff
import mihon.icons.materialsymbols.rounded.Error
import mihon.icons.materialsymbols.rounded.Schedule
import mihon.icons.materialsymbols.rounded.Search
import mihon.icons.materialsymbols.roundedfilled.CheckCircle
import mihon.icons.materialsymbols.roundedfilled.Extension
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.EmptyScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.domain.manga.model.MangaCover as MangaCoverData

/** The titles that failed in the last library update, each with what went wrong and a way to try again. */
class UpdateErrorsScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val viewModel = metroViewModel<UpdateErrorsViewModel>()
        val state by viewModel.state.collectAsStateWithLifecycle()

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.update_errors),
                    navigateUp = navigator::pop,
                    actions = {
                        if (state.errors.isNotEmpty()) {
                            TextButton(
                                onClick = { viewModel.retry(state.errors) },
                                enabled = state.retrying.size < state.errors.size,
                            ) {
                                Text(stringResource(MR.strings.update_errors_retry_all))
                            }
                        }
                    },
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { contentPadding ->
            if (state.errors.isEmpty()) {
                EmptyScreen(
                    message = stringResource(MR.strings.update_errors_empty),
                    icon = MaterialSymbols.RoundedFilled.CheckCircle,
                    modifier = Modifier.padding(contentPadding),
                )
            } else {
                LazyColumn(contentPadding = contentPadding) {
                    item(key = "header") {
                        val count = pluralStringResource(
                            MR.plurals.update_errors_count,
                            state.errors.size,
                            state.errors.size,
                        )
                        Text(
                            text = stringResource(
                                MR.strings.update_errors_header,
                                count,
                                relativeTimeSpanString(state.lastUpdate),
                            ),
                            style = MaterialTheme.typography.bodyMedium,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 12.dp),
                        )
                    }
                    item(key = "errors") {
                        GroupedSection {
                            state.errors.forEachIndexed { index, error ->
                                if (index > 0) GroupedDivider(startInset = 76.dp)
                                ErrorRow(
                                    error = error,
                                    retrying = (error.kind to error.id) in state.retrying,
                                    onRetry = { viewModel.retry(listOf(error)) },
                                    onMigrate = { navigator.push(MigrationConfigScreen(error.id)) },
                                )
                            }
                        }
                    }
                }
            }
        }
    }
}

@Composable
private fun ErrorRow(error: UpdateError, retrying: Boolean, onRetry: () -> Unit, onMigrate: () -> Unit) {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .defaultMinSize(minHeight = 72.dp)
            .padding(horizontal = 16.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Cover(error, Modifier.width(44.dp))
        Column(Modifier.weight(1f).padding(horizontal = 12.dp), verticalArrangement = Arrangement.spacedBy(1.dp)) {
            Text(
                text = error.title,
                style = MaterialTheme.typography.titleMedium,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (error.sourceName.isNotBlank()) {
                Text(
                    text = error.sourceName,
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            Row(verticalAlignment = Alignment.CenterVertically) {
                Icon(
                    imageVector = error.reason.icon(),
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.size(16.dp),
                )
                Spacer(Modifier.width(6.dp))
                Text(
                    text = error.reason.label(error.message),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
        if (retrying) {
            CircularProgressIndicator(modifier = Modifier.size(24.dp), strokeWidth = 2.dp)
        } else {
            val migrate = error.reason == UpdateErrorReason.NOT_FOUND && error.kind == UpdateErrorKind.MANGA
            FilledTonalButton(
                onClick = if (migrate) onMigrate else onRetry,
                contentPadding = PaddingValues(horizontal = 16.dp),
                modifier = Modifier.defaultMinSize(minHeight = 48.dp),
            ) {
                Text(stringResource(if (migrate) MR.strings.migrate else MR.strings.update_errors_retry))
            }
        }
    }
}

@Composable
private fun Cover(error: UpdateError, modifier: Modifier) {
    when (error.kind) {
        UpdateErrorKind.MANGA -> MangaCover.Book(
            data = MangaCoverData(
                mangaId = error.id,
                sourceId = error.sourceId,
                isMangaFavorite = true,
                url = error.coverUrl,
                lastModified = null,
            ),
            modifier = modifier,
        )
        UpdateErrorKind.MEDIA -> MangaCover.Book(data = error.coverUrl, modifier = modifier)
        UpdateErrorKind.NOVEL ->
            if (error.coverUrl == null) {
                GeneratedNovelCover(error.title, modifier)
            } else {
                MangaCover.Book(data = error.coverUrl, modifier = modifier)
            }
    }
}

private fun UpdateErrorReason.icon(): ImageVector = when (this) {
    UpdateErrorReason.SOURCE_UNRESPONSIVE -> MaterialSymbols.Rounded.Schedule
    UpdateErrorReason.NETWORK -> MaterialSymbols.Rounded.CloudOff
    UpdateErrorReason.NOT_FOUND -> MaterialSymbols.Rounded.Search
    UpdateErrorReason.SOURCE_MISSING -> MaterialSymbols.RoundedFilled.Extension
    UpdateErrorReason.OTHER -> MaterialSymbols.Rounded.Error
}

@Composable
private fun UpdateErrorReason.label(message: String?): String = when (this) {
    UpdateErrorReason.SOURCE_UNRESPONSIVE -> stringResource(MR.strings.update_error_unresponsive)
    UpdateErrorReason.NETWORK -> stringResource(MR.strings.update_error_network)
    UpdateErrorReason.NOT_FOUND -> stringResource(MR.strings.update_error_not_found)
    UpdateErrorReason.SOURCE_MISSING -> stringResource(MR.strings.update_error_source_missing)
    UpdateErrorReason.OTHER -> message?.takeIf { it.isNotBlank() } ?: stringResource(MR.strings.update_error_other)
}

/** How many titles the last update couldn't update, for the Library menus. */
@Composable
fun rememberUpdateErrorCount(): Int {
    val store = LocalContext.current.appGraph.updateErrorStore
    val log by store.log.collectAsStateWithLifecycle()
    return log.errors.size
}

/** The Library menu item's text: "Update errors (6)", or without the count when there are none. */
@Composable
fun updateErrorsActionTitle(count: Int): String =
    if (count > 0) stringResource(MR.strings.action_update_errors, count) else stringResource(MR.strings.update_errors)
