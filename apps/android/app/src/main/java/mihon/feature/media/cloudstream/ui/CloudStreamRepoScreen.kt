package mihon.feature.media.cloudstream.ui

import androidx.compose.foundation.ExperimentalFoundationApi
import androidx.compose.foundation.background
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.defaultMinSize
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.DpOffset
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.DropdownMenu
import eu.kanade.presentation.components.DropdownMenuItem
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.CloudStreamExtension
import mihon.feature.media.cloudstream.ExtensionStep
import mihon.feature.media.cloudstream.addonSizeLabel
import mihon.feature.media.cloudstream.stepKey
import mihon.feature.sources.focusRing
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.MoreVert
import mihon.icons.materialsymbols.rounded.Settings
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.core.common.i18n.stringResource as contextString

/**
 * A CloudStream repository's page (`docs/design/cloudstream-companion/cs-AndroidRepo`): installed and available
 * extensions, each acted on through the add-on.
 */
class CloudStreamRepoScreen(private val url: String) : Screen() {

    @OptIn(ExperimentalFoundationApi::class)
    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val companion = context.appGraph.cloudStreamCompanion
        val scope = rememberCoroutineScope()
        val state by companion.state.collectAsStateWithLifecycle()
        val repo = state.repos.firstOrNull { it.url == url }
        val ready = state.installed && state.connected
        var menu by remember { mutableStateOf(false) }
        var removing by remember { mutableStateOf(false) }
        var uninstalling by remember { mutableStateOf<CloudStreamExtension?>(null) }

        if (state.updateRequired) CloudStreamUpdateGate(onLeave = navigator::pop)

        Scaffold(
            topBar = {
                AppBar(
                    title = repo?.name?.ifBlank { null } ?: url,
                    navigateUp = navigator::pop,
                    actions = {
                        Box {
                            IconButton(onClick = { menu = true }) {
                                Icon(MaterialSymbols.Rounded.MoreVert, contentDescription = null)
                            }
                            DropdownMenu(expanded = menu, offset = DpOffset.Zero, onDismissRequest = { menu = false }) {
                                if (repo?.updates?.isNotEmpty() == true && ready) {
                                    DropdownMenuItem(
                                        text = { Text(stringResource(MR.strings.ext_update_all)) },
                                        onClick = {
                                            menu = false
                                            scope.launch { companion.updateAll(url) }
                                        },
                                    )
                                }
                                DropdownMenuItem(
                                    text = { Text(stringResource(MR.strings.repo_remove), color = IosColors.Red) },
                                    isDestructive = true,
                                    onClick = {
                                        menu = false
                                        removing = true
                                    },
                                )
                            }
                        }
                    },
                )
            },
        ) { padding ->
            if (repo == null) return@Scaffold
            val installed = repo.extensions.filter { it.installed }.sortedBy { it.name.lowercase() }
            val available = repo.extensions.filterNot { it.installed }.sortedBy { it.name.lowercase() }
            LazyColumn(
                Modifier.fillMaxSize().padding(padding),
                contentPadding = PaddingValues(bottom = 24.dp),
            ) {
                item(key = "head") {
                    Row(
                        Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(14.dp),
                    ) {
                        Box(
                            Modifier.size(56.dp).clip(RoundedCornerShape(14.dp))
                                .background(MaterialTheme.colorScheme.surfaceContainerHighest),
                            contentAlignment = Alignment.Center,
                        ) { Text(repo.name.take(1).uppercase(), style = MaterialTheme.typography.titleLarge) }
                        Column {
                            Text(repo.name, style = MaterialTheme.typography.titleLarge, fontWeight = FontWeight.Bold)
                            Row(
                                verticalAlignment = Alignment.CenterVertically,
                                horizontalArrangement = Arrangement.spacedBy(6.dp),
                            ) {
                                CloudStreamBadge()
                                Text(
                                    stringResource(
                                        MR.strings.ms_installed_of,
                                        repo.installedCount,
                                        repo.extensions.size,
                                    ),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                )
                            }
                        }
                    }
                }
                item(key = "status") {
                    Text(
                        stringResource(
                            when {
                                ready -> MR.strings.cs_repo_runs_in
                                !state.installed -> MR.strings.cs_repo_not_installed
                                else -> MR.strings.cs_repo_away
                            },
                        ),
                        style = MaterialTheme.typography.bodySmall,
                        color = if (ready || !state.installed) {
                            MaterialTheme.colorScheme.onSurfaceVariant
                        } else {
                            IosColors.Orange
                        },
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 4.dp),
                    )
                }
                if (!state.installed) {
                    item(key = "banner") {
                        CloudStreamBanner(
                            paused = repo.installedCount,
                            install = state.companion,
                            sizeLabel = addonSizeLabel(state.addonBytes),
                            onInstall = { scope.launch { companion.installCompanion() } },
                            modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                        )
                    }
                }
                if (installed.isNotEmpty()) {
                    item(key = "h-installed") { SectionHeader(stringResource(MR.strings.cs_section_installed)) }
                    items(installed, key = { "i-" + it.internalName }) { extension ->
                        val step = state.steps[stepKey(url, extension.internalName)]
                        ExtensionRow(
                            extension = extension,
                            step = step,
                            enabled = ready,
                            onInstall = { scope.launch { companion.install(url, extension.internalName) } },
                            onUpdate = { scope.launch { companion.update(url, extension.internalName) } },
                            onSettings = { companion.openSettings(extension.internalName) },
                            onRemove = { uninstalling = extension },
                            modifier = Modifier.groupedRow(installed.indexOf(extension), installed.size),
                        )
                    }
                }
                if (available.isNotEmpty()) {
                    item(key = "h-available") {
                        SectionHeader(stringResource(MR.strings.cs_section_available, available.size))
                    }
                    items(available, key = { "a-" + it.internalName }) { extension ->
                        val step = state.steps[stepKey(url, extension.internalName)]
                        ExtensionRow(
                            extension = extension,
                            step = step,
                            enabled = ready,
                            onInstall = { scope.launch { companion.install(url, extension.internalName) } },
                            onUpdate = {},
                            onSettings = {},
                            onRemove = null,
                            modifier = Modifier.groupedRow(available.indexOf(extension), available.size),
                        )
                    }
                }
                item(key = "hint") {
                    Text(
                        stringResource(MR.strings.cs_repo_hint),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
                    )
                }
            }
        }

        uninstalling?.let { extension ->
            AlertDialog(
                isDestructive = true,
                onDismissRequest = { uninstalling = null },
                title = { Text(stringResource(MR.strings.cs_remove_extension)) },
                text = { Text(extension.name) },
                confirmButton = {
                    TextButton(onClick = {
                        uninstalling = null
                        scope.launch {
                            companion.uninstall(url, extension.internalName)
                            val failed = companion.state.value.steps[stepKey(url, extension.internalName)]
                            if (failed is ExtensionStep.Failed) {
                                context.toast(
                                    context.contextString(MR.strings.cs_remove_failed, extension.name, failed.message),
                                )
                            }
                        }
                    }) { Text(stringResource(MR.strings.cs_remove_extension), color = IosColors.Red) }
                },
                dismissButton = {
                    TextButton(onClick = { uninstalling = null }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
        if (removing) {
            AlertDialog(
                isDestructive = true,
                onDismissRequest = { removing = false },
                title = { Text(stringResource(MR.strings.repo_remove_title, repo?.name ?: url)) },
                text = { Text(stringResource(MR.strings.cs_remove_message)) },
                confirmButton = {
                    TextButton(onClick = {
                        removing = false
                        scope.launch { companion.removeRepository(url) }
                        navigator.pop()
                    }) { Text(stringResource(MR.strings.repo_remove), color = IosColors.Red) }
                },
                dismissButton = {
                    TextButton(onClick = { removing = false }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
    }
}

@Composable
private fun SectionHeader(text: String) {
    Text(
        text.uppercase(),
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.padding(start = 32.dp, end = 16.dp, top = 16.dp, bottom = 4.dp),
    )
}

@OptIn(ExperimentalFoundationApi::class)
@Composable
private fun ExtensionRow(
    extension: CloudStreamExtension,
    step: ExtensionStep?,
    enabled: Boolean,
    onInstall: () -> Unit,
    onUpdate: () -> Unit,
    onSettings: () -> Unit,
    onRemove: (() -> Unit)?,
    modifier: Modifier = Modifier,
) {
    var menu by remember { mutableStateOf(false) }
    val version = if (extension.hasUpdate) {
        "v${extension.installedVersion} → v${extension.version}"
    } else {
        "v${extension.installedVersion ?: extension.version}"
    }
    val detail = listOfNotNull(
        extension.tvTypes.joinToString(", ").ifBlank { null },
        extension.language?.takeIf { it.isNotBlank() },
        version,
    ).joinToString(" · ")
    Box(modifier) {
        Row(
            Modifier.fillMaxWidth().focusRing()
                .combinedClickable(onClick = {}, onLongClick = onRemove?.let { { menu = true } })
                .defaultMinSize(minHeight = 56.dp).padding(horizontal = 16.dp, vertical = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            val icon = extension.iconUrl
            if (icon != null) {
                AsyncImage(
                    model = icon,
                    contentDescription = null,
                    modifier = Modifier.size(36.dp).clip(RoundedCornerShape(9.dp)),
                )
            } else {
                Box(
                    Modifier.size(36.dp).clip(RoundedCornerShape(9.dp))
                        .background(MaterialTheme.colorScheme.surfaceContainerHighest),
                    contentAlignment = Alignment.Center,
                ) { Text(extension.name.take(1).uppercase(), color = MaterialTheme.colorScheme.onSurfaceVariant) }
            }
            Column(Modifier.weight(1f)) {
                Text(extension.name, maxLines = 1, overflow = TextOverflow.Ellipsis)
                val problem = (step as? ExtensionStep.Failed)?.message ?: extension.error
                if (problem != null) {
                    Text(
                        stringResource(MR.strings.cs_failed_line, problem),
                        style = MaterialTheme.typography.bodySmall,
                        color = IosColors.Red,
                        maxLines = 2,
                        overflow = TextOverflow.Ellipsis,
                    )
                } else {
                    Text(
                        detail,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
            when {
                step == ExtensionStep.Working -> Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(6.dp),
                ) {
                    CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp)
                    Text(
                        stringResource(MR.strings.cs_installing),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
                step is ExtensionStep.Failed -> TextButton(onClick = onInstall, enabled = enabled) {
                    Text(stringResource(MR.strings.action_retry))
                }
                extension.installed -> {
                    if (extension.hasSettings) {
                        IconButton(onClick = onSettings, enabled = enabled) {
                            Icon(
                                MaterialSymbols.Rounded.Settings,
                                contentDescription = stringResource(MR.strings.cs_settings),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    if (extension.hasUpdate) {
                        TextButton(onClick = onUpdate, enabled = enabled) {
                            Text(stringResource(MR.strings.src_sheet_update))
                        }
                    }
                }
                else -> TextButton(onClick = onInstall, enabled = enabled) {
                    Text(stringResource(MR.strings.ext_install))
                }
            }
        }
        DropdownMenu(expanded = menu, offset = DpOffset.Zero, onDismissRequest = { menu = false }) {
            DropdownMenuItem(
                text = { Text(stringResource(MR.strings.cs_remove_extension), color = IosColors.Red) },
                isDestructive = true,
                onClick = {
                    menu = false
                    onRemove?.invoke()
                },
            )
        }
    }
}
