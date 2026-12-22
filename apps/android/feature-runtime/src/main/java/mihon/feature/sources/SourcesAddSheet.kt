package mihon.feature.sources

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedButton
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.tachiyomi.util.system.LocaleHelper
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.ui.CloudStreamInstallSheet
import mihon.feature.media.cloudstream.ui.CloudStreamUpdateGate
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.novels.ui.AddOpdsServerSheet
import mihon.feature.novels.ui.OpdsServersViewModel
import mihon.feature.transfer.ReceiveFromPhoneScreen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import yorin.designsystem.components.YorinRow
import yorin.designsystem.theme.LocalDeviceCapabilities

/** The Add sheet: what a pasted link is, and what to do with it. */
@Composable
fun SourcesAddHost(vm: SourcesViewModel, state: AddState, languages: List<String>, onServerDone: () -> Unit) {
    when {
        state is AddState.Closed -> Unit
        state is AddState.Server && state.kind == SourceLinkKind.OPDS_SERVER -> {
            val opds = metroViewModel<OpdsServersViewModel>()
            AddOpdsServerSheet(null, opds, onDismiss = onServerDone, onSaved = onServerDone, startAddress = state.link)
        }
        state is AddState.Server -> AddServerSheet(
            onDismissRequest = onServerDone,
            startKind = if (state.kind == SourceLinkKind.SUWAYOMI_SERVER) SERVER_KIND_SUWAYOMI else 0,
            startAddress = state.link,
        )
        state is AddState.CloudStreamUpdate -> CloudStreamUpdateGate(onLeave = vm::dismissAdd)
        state is AddState.CloudStream -> CloudStreamInstallSheet(
            info = state.info,
            install = state.install,
            error = state.error,
            onInstall = vm::installCloudStream,
            onDismiss = vm::dismissAdd,
        )
        else -> AdaptiveSheet(onDismissRequest = vm::dismissAdd) {
            Column(
                Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
                verticalArrangement = Arrangement.spacedBy(10.dp),
            ) {
                Text(stringResource(MR.strings.src_add_title), style = MaterialTheme.typography.titleLarge)
                AddBody(vm, state, languages)
            }
        }
    }
}

@Composable
private fun AddBody(vm: SourcesViewModel, state: AddState, languages: List<String>) {
    when (state) {
        AddState.Start -> StartBody(vm)
        is AddState.Reading -> {
            Text(
                state.link,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                Text(stringResource(MR.strings.src_reading))
            }
        }
        is AddState.Failed -> {
            Text(
                state.link,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(state.message, color = IosColors.Red)
        }
        is AddState.Unknown -> {
            Text(
                state.link,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(stringResource(MR.strings.src_unknown_line))
        }
        is AddState.Aidoku -> {
            Text(stringResource(MR.strings.src_kind_aidoku), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(MR.strings.src_aidoku_message))
        }
        is AddState.AniyomiRepo -> {
            Text(stringResource(MR.strings.src_kind_aniyomi), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(MR.strings.src_aniyomi_message))
            state.error?.let { Text(it, color = IosColors.Red) }
            BigButton(stringResource(MR.strings.src_add_repo_only), state.busy) { vm.addAniyomi() }
        }
        is AddState.Addon -> AddonBody(vm, state)
        is AddState.Plugins -> {
            Text(stringResource(MR.strings.hub_plugins), style = MaterialTheme.typography.titleMedium)
            state.repos.forEach { (name, count) ->
                Text(
                    stringResource(MR.strings.src_plugins_count, name, count),
                    style = MaterialTheme.typography.bodyMedium,
                )
            }
            state.error?.let { Text(it, color = IosColors.Red) }
            BigButton(stringResource(MR.strings.src_plugins_add), state.busy) { vm.addPlugins() }
        }
        is AddState.Repo -> RepoBody(vm, state, languages)
        is AddState.YorinRepo -> YorinRepoBody(vm, state)
        AddState.Closed, is AddState.Server, is AddState.CloudStream, is AddState.CloudStreamUpdate -> Unit
    }
}

@Composable
private fun YorinRepoBody(vm: SourcesViewModel, state: AddState.YorinRepo) {
    Text(stringResource(MR.strings.yorin_server_add_offer_title), style = MaterialTheme.typography.titleMedium)
    Text(
        state.link,
        style = MaterialTheme.typography.bodySmall,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    state.error?.let { Text(it, color = IosColors.Red) }
    if (state.addedTo != null) {
        Text(stringResource(MR.strings.yorin_server_repo_added, state.addedTo))
        return
    }
    state.servers.forEach { (id, name) ->
        BigButton(stringResource(MR.strings.yorin_server_add_to, name), state.busy) { vm.addToYorin(id) }
    }
    OutlinedButton(
        onClick = { vm.open(state.link, onDevice = true) },
        enabled = !state.busy,
        modifier = Modifier.fillMaxWidth(),
    ) { Text(stringResource(MR.strings.yorin_server_add_here)) }
}

@Composable
private fun StartBody(vm: SourcesViewModel) {
    var text by rememberSaveable { mutableStateOf("") }
    Text(stringResource(MR.strings.src_add_intro), color = MaterialTheme.colorScheme.onSurfaceVariant)
    val caps = LocalDeviceCapabilities.current
    if (!caps.supportsTouchGestures) {
        // No clipboard on a TV: account and phone are the primary ways in, so put them first and keep the IME closed.
        val navigator = LocalNavigator.currentOrThrow
        val account = LocalContext.current.appGraph.yorinAccount
        YorinRow(
            title = stringResource(MR.strings.src_tv_copy),
            onClick = {
                vm.dismissAdd()
                account.openSetupSheet()
            },
        )
        YorinRow(
            title = stringResource(MR.strings.src_tv_phone),
            onClick = {
                vm.dismissAdd()
                navigator.push(ReceiveFromPhoneScreen)
            },
        )
        Text(stringResource(MR.strings.src_tv_phone_detail), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    IosSearchField(
        query = text,
        onQueryChange = { text = it },
        placeholder = stringResource(MR.strings.src_search_hint),
        onSearch = { if (SourceLinks.looksLikeLink(it)) vm.open(it) },
    )
    BigButton(stringResource(MR.strings.src_add_link), busy = false, enabled = SourceLinks.looksLikeLink(text)) {
        vm.open(text)
    }
}

@Composable
private fun AddonBody(vm: SourcesViewModel, state: AddState.Addon) {
    var discover by rememberSaveable { mutableStateOf(true) }
    Text(stringResource(MR.strings.src_kind_addon), style = MaterialTheme.typography.titleMedium)
    Text("${state.name} · v${state.version}")
    val parts = state.provides.map {
        stringResource(
            when (it) {
                AddonPart.STREAMS -> MR.strings.src_addon_streams
                AddonPart.CATALOGS -> MR.strings.src_addon_catalogs
                AddonPart.SUBTITLES -> MR.strings.src_addon_subtitles
                AddonPart.META -> MR.strings.src_addon_meta
            },
        )
    }
    Text(
        stringResource(MR.strings.src_addon_provides) + ": " + parts.joinToString(", "),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
    )
    if (state.replaces) Text(stringResource(MR.strings.src_addon_replaces), color = IosColors.Orange)
    if (AddonPart.CATALOGS in state.provides) {
        GroupedSection {
            GroupedRow(
                title = stringResource(MR.strings.src_addon_discover),
                chevron = false,
                trailing = { IosSwitch(discover, { discover = it }) },
            )
        }
    }
    state.error?.let { Text(it, color = IosColors.Red) }
    BigButton(stringResource(MR.strings.src_addon_install), state.busy) { vm.addAddon(discover) }
}

@Composable
private fun RepoBody(vm: SourcesViewModel, state: AddState.Repo, languages: List<String>) {
    val context = LocalContext.current
    val grouped = remember(state.picks, languages) { SourceGrouping.group(state.picks, languages) }
    var picked by remember(grouped) { mutableStateOf(grouped.ticked.toSet()) }
    var expanded by remember { mutableStateOf(false) }

    Text(state.name, style = MaterialTheme.typography.titleMedium)
    Text(
        listOf(
            stringResource(repoKindLabel(state.flavor)),
            stringResource(MR.strings.src_repo_sources, state.picks.size),
            stringResource(if (state.signed) MR.strings.src_signed else MR.strings.src_unverified),
            stringResource(MR.strings.src_works_here),
        ).joinToString(" · "),
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        style = MaterialTheme.typography.bodySmall,
    )
    if (state.alreadyAdded) Text(stringResource(MR.strings.src_repo_added), color = IosColors.Orange)
    state.siblings.forEach { sibling ->
        Text(
            stringResource(siblingLabel(sibling.flavor), sibling.picks.size),
            style = MaterialTheme.typography.bodyMedium,
        )
    }

    val open = grouped.sections.filter { it.open }
    val folded = grouped.sections.count { !it.open }
    if (grouped.total > 0) {
        Text(
            stringResource(MR.strings.src_pick_header).uppercase(),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        val openIds = open.flatMap { s -> s.sources.map { it.id } }
        TextButton(onClick = {
            picked = if (picked.containsAll(openIds)) picked - openIds.toSet() else picked + openIds
        }) {
            Text(stringResource(MR.strings.src_select_all, openIds.size))
        }
        GroupedSection {
            open.forEach { section ->
                val shown = if (expanded) section.sources else section.sources.take(section.visible)
                Text(
                    LocaleHelper.getSourceDisplayName(section.lang, context) + " " + section.count,
                    style = MaterialTheme.typography.labelMedium,
                    modifier = Modifier.padding(start = 16.dp, top = 8.dp),
                )
                shown.forEach { source ->
                    AvailableSourceRow(
                        source = source,
                        step = null,
                        checked = source.id in picked,
                        onClick = { picked = if (source.id in picked) picked - source.id else picked + source.id },
                    )
                }
            }
            val hidden = open.sumOf { it.more }
            if (hidden > 0 && !expanded) {
                TextButton(onClick = {
                    expanded = true
                }) { Text(stringResource(MR.strings.src_more_in_languages, hidden)) }
            }
        }
        if (folded > 0) {
            Text(
                stringResource(MR.strings.src_more_languages, folded),
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
    }
    if (grouped.leftOut > 0) {
        Text(
            stringResource(MR.strings.src_left_out, grouped.leftOut),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
    state.error?.let { Text(it, color = IosColors.Red) }
    val chosen = state.picks.filter { it.id in picked }
    BigButton(
        text = pluralStringResource(MR.plurals.src_add_and_install, chosen.size, chosen.size),
        busy = state.busy,
        enabled = chosen.isNotEmpty(),
    ) { vm.addRepo(chosen) }
    OutlinedButton(onClick = { vm.addRepo(emptyList()) }, enabled = !state.busy, modifier = Modifier.fillMaxWidth()) {
        Text(stringResource(MR.strings.src_only_add_repo))
    }
}

@Composable
private fun BigButton(text: String, busy: Boolean, enabled: Boolean = true, onClick: () -> Unit) {
    Button(onClick = onClick, enabled = enabled && !busy, modifier = Modifier.fillMaxWidth()) {
        if (busy) CircularProgressIndicator(Modifier.size(18.dp), strokeWidth = 2.dp) else Text(text)
    }
}

private fun repoKindLabel(flavor: RepoFlavor) = when (flavor) {
    RepoFlavor.APK -> MR.strings.src_kind_apk_repo
    RepoFlavor.JS -> MR.strings.src_kind_js_repo
    RepoFlavor.MEDIA -> MR.strings.src_kind_media_repo
    RepoFlavor.NOVEL -> MR.strings.src_kind_novel_repo
}

private fun siblingLabel(flavor: RepoFlavor) = when (flavor) {
    RepoFlavor.APK -> MR.strings.src_repo_also_apk
    RepoFlavor.JS -> MR.strings.src_repo_also_js
    RepoFlavor.MEDIA -> MR.strings.src_repo_also_media
    RepoFlavor.NOVEL -> MR.strings.src_repo_also_novel
}
