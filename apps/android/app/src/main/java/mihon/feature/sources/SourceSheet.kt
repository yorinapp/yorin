package mihon.feature.sources

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import eu.kanade.presentation.components.AdaptiveSheet
import eu.kanade.tachiyomi.util.system.copyToClipboard
import eu.kanade.tachiyomi.util.system.openInBrowser
import mihon.app.di.appGraph
import mihon.feature.managesources.ItemIcon
import mihon.feature.managesources.ManageSection
import mihon.feature.managesources.ManagedItem
import mihon.feature.managesources.ManagedRef
import mihon.feature.managesources.settingsScreen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState
import cafe.adriel.voyager.core.screen.Screen as VoyagerScreen

/** One source: its health and the fix, Browse settings, About and Remove (Uninstall for an extension). */
@Composable
fun SourceSheet(
    item: ManagedItem,
    health: SourceHealth,
    titles: Long,
    hasUpdate: Boolean,
    onDismiss: () -> Unit,
    onRemove: () -> Unit,
    onUpdate: () -> Unit,
    open: (VoyagerScreen) -> Unit,
) {
    val context = LocalContext.current
    val prefs = remember { context.appGraph.sourcePreferences }
    val pinned by prefs.pinnedSources.collectAsState()
    val disabled by prefs.disabledSources.collectAsState()
    val ids = item.sourceIds.map { it.toString() }
    val perSource = ids.isNotEmpty() && item.section == ManageSection.INSTALLED && when (item.ref) {
        is ManagedRef.MangaExtension,
        is ManagedRef.JsExtension,
        is ManagedRef.AidokuExtension,
        is ManagedRef.AniyomiExtension,
        is ManagedRef.MediaSource,
        is ManagedRef.NovelPlugin,
        -> true
        else -> false
    }
    var confirmTrust by remember { mutableStateOf(false) }
    val untrustedAnime = item.ref is ManagedRef.AniyomiExtension && item.section == ManageSection.INSTALLED && item.untrusted
    val untrustedManga = item.ref is ManagedRef.MangaExtension && item.section == ManageSection.INSTALLED && item.untrusted
    val settings = remember(item.ref) { settingsScreen(item.ref) }
    val shareUrl = remember(item) {
        SourcesPageBuilder.repoUrl(item.ref)
            ?: (item.repo?.let(SourcesPageBuilder::repoUrl))
    }

    if (confirmTrust) {
        val pkg = (item.ref as? ManagedRef.AniyomiExtension)?.pkgName
        val mangaPkg = (item.ref as? ManagedRef.MangaExtension)?.pkgName
        AlertDialog(
            onDismissRequest = { confirmTrust = false },
            title = { Text(stringResource(MR.strings.untrusted_extension)) },
            text = { Text(stringResource(MR.strings.untrusted_extension_message)) },
            confirmButton = {
                TextButton(onClick = {
                    confirmTrust = false
                    if (pkg != null) context.appGraph.aniyomiExtensionManager.trust(pkg)
                    if (mangaPkg != null) context.appGraph.extensionManager.trustInstalled(mangaPkg)
                    onDismiss()
                }) { Text(stringResource(MR.strings.ext_trust)) }
            },
            dismissButton = {
                TextButton(onClick = { confirmTrust = false }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }

    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 16.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(12.dp)) {
                ItemIcon(item, 48.dp)
                Column {
                    Text(item.title, style = MaterialTheme.typography.titleLarge)
                    Text(
                        item.subtitle,
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                    )
                }
            }
            Column {
                HealthLine(health)
                health.action?.let { action ->
                    if (action == HealthAction.OPEN_SITE && item.siteUrl != null) {
                        TextButton(onClick = { context.openInBrowser(item.siteUrl!!) }) {
                            Text(stringResource(actionLabel(action)))
                        }
                    }
                }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                if (untrustedAnime || untrustedManga) {
                    Button(onClick = { confirmTrust = true }) { Text(stringResource(MR.strings.ext_trust)) }
                }
                if (hasUpdate) {
                    Button(onClick = {
                        onUpdate()
                        onDismiss()
                    }) { Text(stringResource(MR.strings.src_sheet_update)) }
                }
                if (shareUrl != null) {
                    OutlinedButton(onClick = { context.copyToClipboard(shareUrl, shareUrl) }) {
                        Text(stringResource(MR.strings.src_sheet_share))
                    }
                }
                if (settings != null) {
                    OutlinedButton(onClick = {
                        onDismiss()
                        open(settings)
                    }) { Text(stringResource(MR.strings.src_sheet_open_settings)) }
                }
            }
            if (perSource) {
                GroupedSection(header = stringResource(MR.strings.src_sheet_in_browse)) {
                    GroupedSwitchRow(
                        title = stringResource(MR.strings.src_sheet_pinned),
                        checked = ids.all { it in pinned },
                        onCheckedChange = { on ->
                            prefs.pinnedSources.set(if (on) pinned + ids else pinned - ids.toSet())
                        },
                    )
                    GroupedSwitchRow(
                        title = stringResource(MR.strings.src_sheet_show_in_browse),
                        checked = ids.none { it in disabled },
                        onCheckedChange = { on ->
                            prefs.disabledSources.set(
                                if (on) {
                                    disabled - ids.toSet()
                                } else {
                                    disabled +
                                        ids
                                },
                            )
                        },
                    )
                }
            }
            GroupedSection(header = stringResource(MR.strings.src_sheet_about)) {
                item.repo?.let { repo ->
                    GroupedRow(
                        title = stringResource(MR.strings.src_sheet_from),
                        value = SourcesPageBuilder.repoUrl(repo)?.let {
                            mihon.feature.media.ui.extensions.MediaSourceGroups.repoLabel(it)
                        },
                        chevron = false,
                    )
                }
                if (titles > 0) {
                    GroupedRow(
                        title = pluralStringResource(
                            MR.plurals.manage_library_use,
                            titles.toInt(),
                            titles.toInt(),
                            item.title,
                        ),
                        chevron = false,
                    )
                }
            }
            GroupedSection {
                GroupedRow(
                    title = stringResource(
                        when {
                            item.section == ManageSection.SERVERS -> MR.strings.jellyfin_remove
                            item.isExtension -> MR.strings.src_sheet_uninstall
                            item.canUninstall -> MR.strings.ext_uninstall
                            else -> MR.strings.src_sheet_remove
                        },
                    ),
                    titleColor = IosColors.Red,
                    chevron = false,
                    onClick = onRemove,
                )
            }
        }
    }
}
