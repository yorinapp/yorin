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
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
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
import eu.kanade.presentation.components.AdaptiveSheet
import mihon.app.di.appGraph
import mihon.feature.media.cloudstream.ui.CloudStreamInstallSheet
import mihon.feature.media.cloudstream.ui.CloudStreamUpdateGate
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.novels.ui.AddOpdsServerSheet
import mihon.feature.novels.ui.OpdsServersViewModel
import mihon.feature.transfer.ReceiveFromPhoneScreen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.LocalIsTv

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
            if (state.isResult) {
                Column {
                    Text(
                        stringResource(MR.strings.src_add_title),
                        style = MaterialTheme.typography.titleLarge,
                        modifier = Modifier.padding(horizontal = 20.dp, vertical = 12.dp),
                    )
                    ResultBody(vm, state, languages)
                }
            } else {
                Column(
                    Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 16.dp),
                    verticalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Text(stringResource(MR.strings.src_add_title), style = MaterialTheme.typography.titleLarge)
                    AddBody(vm, state)
                }
            }
        }
    }
}

/** The states drawn as the one result screen (or its loading and error forms). */
private val AddState.isResult: Boolean
    get() = this is AddState.Reading || this is AddState.Failed || this is AddState.Repo ||
        this is AddState.AniyomiRepo || this is AddState.Kotatsu || this is AddState.Shim ||
        this is AddState.Seanime || this is AddState.SeanimeMarketplace || this is AddState.IReader

@Composable
private fun ResultBody(vm: SourcesViewModel, state: AddState, languages: List<String>) {
    val showEvery by vm.showEvery.collectAsState()
    when (state) {
        is AddState.Reading -> RepoResultSkeleton(state.link)
        is AddState.Failed -> RepoResultError(state.link, state.message) { vm.open(state.link) }
        is AddState.Repo -> RepoBody(vm, state, languages, showEvery)
        is AddState.AniyomiRepo -> AniyomiBody(vm, state, languages, showEvery)
        is AddState.Kotatsu -> KotatsuBody(vm, state, languages, showEvery)
        is AddState.Shim -> ShimBody(vm, state, languages, showEvery)
        is AddState.Seanime -> SeanimeBody(vm, state, languages, showEvery)
        is AddState.SeanimeMarketplace -> SeanimeMarketplaceBody(vm, state, languages, showEvery)
        is AddState.IReader -> IReaderBody(vm, state, languages, showEvery)
        else -> Unit
    }
}

@Composable
private fun AddBody(vm: SourcesViewModel, state: AddState) {
    when (state) {
        AddState.Start -> StartBody(vm)
        is AddState.Unknown -> {
            Text(
                state.link,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Text(
                stringResource(
                    if (state.link.startsWith(
                            "http",
                            ignoreCase = true,
                        )
                    ) {
                        MR.strings.src_no_index
                    } else {
                        MR.strings.src_unknown_line
                    },
                ),
            )
        }
        is AddState.Aidoku -> {
            Text(stringResource(MR.strings.src_kind_aidoku), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(MR.strings.src_aidoku_message))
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
        is AddState.YorinRepo -> YorinRepoBody(vm, state)
        is AddState.Sora -> SoraBody(vm, state)
        is AddState.Hayase -> HayaseBody(vm, state)
        else -> Unit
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
    IosSearchField(
        query = text,
        onQueryChange = { text = it },
        placeholder = stringResource(MR.strings.src_search_hint),
        onSearch = { if (SourceLinks.looksLikeLink(it)) vm.open(it) },
    )
    val tv = LocalIsTv.current
    if (tv) {
        // No clipboard on a TV: the account and the phone are the ways in
        val navigator = LocalNavigator.currentOrThrow
        val account = LocalContext.current.appGraph.yorinAccount
        OutlinedButton(
            onClick = {
                vm.dismissAdd()
                account.openSetupSheet()
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text(stringResource(MR.strings.src_tv_copy)) }
        OutlinedButton(
            onClick = {
                vm.dismissAdd()
                navigator.push(ReceiveFromPhoneScreen)
            },
            modifier = Modifier.fillMaxWidth(),
        ) { Text(stringResource(MR.strings.src_tv_phone)) }
        Text(stringResource(MR.strings.src_tv_phone_detail), color = MaterialTheme.colorScheme.onSurfaceVariant)
    }
    BigButton(stringResource(MR.strings.src_add_link), busy = false, enabled = SourceLinks.looksLikeLink(text)) {
        vm.open(text)
    }
}

@Composable
private fun SoraBody(vm: SourcesViewModel, state: AddState.Sora) {
    Text(stringResource(MR.strings.src_kind_sora), style = MaterialTheme.typography.titleMedium)
    Text(
        listOfNotNull(state.module.name, "v${state.module.version}", state.module.author).joinToString(" · "),
    )
    Text(stringResource(MR.strings.src_sora_line), color = MaterialTheme.colorScheme.onSurfaceVariant)
    Text(stringResource(MR.strings.src_works_here), color = MaterialTheme.colorScheme.onSurfaceVariant)
    state.error?.let { Text(it, color = IosColors.Red) }
    if (state.added) {
        Text(stringResource(MR.strings.src_sora_added), color = IosColors.Orange)
    } else {
        BigButton(stringResource(MR.strings.src_sora_add), state.busy) { vm.addSora() }
    }
}

@Composable
private fun KotatsuBody(vm: SourcesViewModel, state: AddState.Kotatsu, languages: List<String>, showEvery: Boolean) {
    val added = state.added
    val items = added.orEmpty().map { PickItem(id = it, name = it, installed = true) } +
        state.notLoaded.map { PickItem(id = it, name = it.substringBefore(':'), unsupported = it.substringAfter(": ")) }
    RepoResult(
        header = ResultHeader(
            name = state.link.substringBefore('?').substringAfterLast('/'),
            line = stringResource(MR.strings.src_kind_kotatsu),
            chips = listOf(stringResource(MR.strings.src_works_here)),
        ),
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = emptySet(),
        busy = state.busy,
        error = state.error,
        notes = listOf(stringResource(MR.strings.src_kotatsu_line)),
        alreadyAdded = false,
        needsPick = false,
        primary = { stringResource(if (added == null) MR.strings.src_kotatsu_add else MR.strings.action_close) },
        onPick = { if (added == null) vm.addKotatsu() else vm.dismissAdd() },
    )
}

@Composable
private fun HayaseBody(vm: SourcesViewModel, state: AddState.Hayase) {
    Text(stringResource(MR.strings.src_kind_hayase), style = MaterialTheme.typography.titleMedium)
    Text(state.name)
    Text(stringResource(MR.strings.src_hayase_line), color = MaterialTheme.colorScheme.onSurfaceVariant)
    GroupedSection {
        state.extensions.forEach { extension ->
            GroupedRow(
                title = stringResource(
                    MR.strings.src_hayase_row,
                    extension.name,
                    stringResource(hayaseKindLabel(extension.kind)),
                ),
                subtitle = extension.reason?.takeIf { !extension.supported },
                chevron = false,
            )
        }
    }
    val runnable = state.extensions.count { it.supported }
    state.error?.let { Text(it, color = IosColors.Red) }
    when {
        state.added != null -> Text(
            stringResource(MR.strings.src_hayase_added, state.added),
            color = IosColors.Orange,
        )
        runnable == 0 -> Text(stringResource(MR.strings.src_hayase_none), color = IosColors.Red)
        else -> BigButton(stringResource(MR.strings.src_hayase_add, runnable), state.busy) { vm.addHayase() }
    }
}

@Composable
private fun ShimBody(vm: SourcesViewModel, state: AddState.Shim, languages: List<String>, showEvery: Boolean) {
    val entries = state.repo.entries
    val items = remember(entries) {
        entries.map {
            PickItem(
                id = it.id,
                name = it.name,
                langs = listOf(it.lang),
                version = it.version,
                icon = it.iconUrl,
                nsfw = it.nsfw,
                unsupported = it.unsupported,
            )
        }
    }
    RepoResult(
        header = resultHeader(state.repo.name, stringResource(shimTitle(state.repo.format.id)), items),
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = remember(items, languages, showEvery) { items.runnable(languages, showEvery) },
        busy = state.busy,
        error = state.error,
        notes = listOfNotNull(
            stringResource(MR.strings.src_shim_manga_line),
            state.added?.let { stringResource(MR.strings.src_shim_added, it) },
        ),
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = vm::addShim,
    )
}

@Composable
private fun SeanimeBody(vm: SourcesViewModel, state: AddState.Seanime, languages: List<String>, showEvery: Boolean) {
    val manifest = state.manifest
    val items = remember(manifest, state.added) {
        listOf(
            PickItem(
                id = manifest.id,
                name = manifest.name,
                langs = listOf(manifest.lang),
                version = manifest.version,
                icon = manifest.icon,
                nsfw = manifest.nsfw,
                installed = state.added,
                unsupported = manifest.reason.orEmpty().takeIf { !manifest.supported },
            ),
        )
    }
    RepoResult(
        header = resultHeader(manifest.name, stringResource(MR.strings.src_shim_seanime), items),
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = setOf(manifest.id),
        busy = state.busy,
        error = state.error,
        notes = listOf(
            stringResource(
                when (manifest.kind) {
                    mihon.feature.media.seanime.SeanimeKind.STREAM -> MR.strings.src_shim_stream_line
                    mihon.feature.media.seanime.SeanimeKind.TORRENT -> MR.strings.src_shim_torrent_line
                    else -> MR.strings.src_shim_manga_line
                },
            ),
        ),
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = { vm.addSeanime() },
    )
}

@Composable
private fun SeanimeMarketplaceBody(
    vm: SourcesViewModel,
    state: AddState.SeanimeMarketplace,
    languages: List<String>,
    showEvery: Boolean,
) {
    val items = remember(state.items) {
        state.items.map {
            PickItem(
                id = it.key,
                name = it.name,
                langs = listOf(it.lang),
                version = it.version,
                icon = it.icon,
                nsfw = it.nsfw,
                unsupported = it.unsupported,
            )
        }
    }
    val name = stringResource(MR.strings.src_seanime_marketplace)
    RepoResult(
        header = resultHeader(name, stringResource(MR.strings.src_shim_seanime), items),
        items = items,
        languages = languages,
        showEvery = showEvery,
        // A small marketplace starts ticked; a big one waits for a pick
        ticked = remember(items, languages, showEvery) {
            if (items.size <= 3) items.runnable(languages, showEvery) else emptySet()
        },
        busy = state.busy,
        error = state.error,
        notes = listOfNotNull(
            stringResource(MR.strings.src_seanime_marketplace_line),
            state.added?.let { stringResource(MR.strings.src_shim_added, it) },
        ),
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = vm::addMarketplace,
    )
}

@Composable
private fun IReaderBody(vm: SourcesViewModel, state: AddState.IReader, languages: List<String>, showEvery: Boolean) {
    val items = remember(state.entries) {
        state.entries.map {
            PickItem(
                id = it.id,
                name = it.name,
                langs = listOf(it.lang),
                version = it.version,
                nsfw = it.nsfw,
                unsupported = it.reason.orEmpty().takeIf { _ -> !it.supported },
            )
        }
    }
    val name = stringResource(MR.strings.src_shim_ireader)
    RepoResult(
        header = resultHeader(name, stringResource(MR.strings.src_kind_ireader), items),
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = remember(items, languages, showEvery) { items.runnable(languages, showEvery) },
        busy = state.busy,
        error = state.error,
        notes = listOfNotNull(
            stringResource(MR.strings.src_shim_novel_line),
            state.added?.let { stringResource(MR.strings.src_shim_added, it) },
        ),
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = vm::addIReader,
    )
}

private fun List<PickItem>.runnable(languages: List<String>, showEvery: Boolean): Set<String> =
    filter { it.unsupported == null && it.visibleLanguages(languages, showEvery).isNotEmpty() }
        .mapTo(HashSet()) { it.id }

/** "Mihon extensions · 214 sources · 31 languages". */
@Composable
private fun resultHeader(name: String, kind: String, items: List<PickItem>, signed: Boolean = false): ResultHeader {
    val languages = items.flatMap { it.langs }.map(LanguageGroups::code).distinct().count { it != LanguageGroups.ALL }
    return ResultHeader(
        name = name,
        line = listOfNotNull(
            kind,
            stringResource(MR.strings.src_repo_sources, items.size).takeIf { items.isNotEmpty() },
            pluralStringResource(MR.plurals.src_lang_count, languages, languages).takeIf { languages > 0 },
        ).joinToString(" · "),
        chips = listOf(stringResource(MR.strings.src_works_here)),
        signed = signed,
    )
}

private fun shimTitle(format: String) = when (format) {
    "paperback" -> MR.strings.src_shim_paperback
    "mana" -> MR.strings.src_shim_mana
    else -> MR.strings.src_shim_suwatte
}

private fun hayaseKindLabel(kind: mihon.feature.media.hayase.HayaseKind) = when (kind) {
    mihon.feature.media.hayase.HayaseKind.TORRENT -> MR.strings.src_hayase_kind_torrent
    mihon.feature.media.hayase.HayaseKind.SUBTITLE -> MR.strings.src_hayase_kind_subtitle
    mihon.feature.media.hayase.HayaseKind.WEBSEED -> MR.strings.src_hayase_kind_webseed
    mihon.feature.media.hayase.HayaseKind.NZB -> MR.strings.src_hayase_kind_usenet
    mihon.feature.media.hayase.HayaseKind.UNKNOWN -> MR.strings.src_hayase_kind_unknown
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
private fun RepoBody(vm: SourcesViewModel, state: AddState.Repo, languages: List<String>, showEvery: Boolean) {
    val groups = remember(state.picks) {
        pickItems(state.picks.filter { it.runnable }, byPackage = state.flavor == RepoFlavor.APK)
    }
    val items = remember(groups) { groups.map { it.first } }
    val members = remember(groups) { groups.associate { it.first.id to it.second } }
    val popular = remember(state.picks, languages, showEvery) {
        SourceGrouping.group(state.picks, languages, showEvery = showEvery).ticked.toSet()
    }
    val header = resultHeader(state.name, stringResource(repoKindLabel(state.flavor)), items, state.signed)
    val leftOut = state.picks.count { !it.runnable }
    RepoResult(
        header = if (state.signed) {
            header
        } else {
            header.copy(
                chips =
                header.chips + stringResource(MR.strings.src_unverified),
            )
        },
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = remember(groups, popular) {
            groups.filter { (_, sources) -> sources.any { it.id in popular } }.mapTo(HashSet()) { it.first.id }
        },
        busy = state.busy,
        error = state.error,
        notes = state.siblings.map { stringResource(siblingLabel(it.flavor), it.picks.size) } +
            listOfNotNull(stringResource(MR.strings.src_left_out, leftOut).takeIf { leftOut > 0 }),
        alreadyAdded = state.alreadyAdded,
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = { ids -> vm.addRepo(ids.flatMap { members[it].orEmpty() }) },
        onOnlyAdd = { vm.addRepo(emptyList()) },
    )
}

@Composable
private fun AniyomiBody(
    vm: SourcesViewModel,
    state: AddState.AniyomiRepo,
    languages: List<String>,
    showEvery: Boolean,
) {
    val groups = remember(state.picks) { pickItems(state.picks, byPackage = true) }
    val items = remember(groups) { groups.map { it.first } }
    val name = runCatching { java.net.URI(state.link).host }.getOrNull() ?: state.link
    RepoResult(
        header = resultHeader(name, stringResource(MR.strings.src_kind_aniyomi), items),
        items = items,
        languages = languages,
        showEvery = showEvery,
        ticked = emptySet(),
        busy = state.busy,
        error = state.error,
        primary = { pluralStringResource(MR.plurals.src_add_and_install, it, it) },
        onPick = { ids ->
            vm.addAniyomi(groups.filter { it.first.id in ids }.flatMap { g -> g.second.map { it.id } }.toSet())
        },
        onOnlyAdd = { vm.addAniyomi(emptySet()) },
    )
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
    RepoFlavor.AIDOKU -> MR.strings.src_kind_aidoku
    RepoFlavor.MEDIA -> MR.strings.src_kind_media_repo
    RepoFlavor.NOVEL -> MR.strings.src_kind_novel_repo
    RepoFlavor.SHOSETSU -> MR.strings.src_kind_shosetsu
    RepoFlavor.IREADER -> MR.strings.src_kind_ireader
}

private fun siblingLabel(flavor: RepoFlavor) = when (flavor) {
    RepoFlavor.APK -> MR.strings.src_repo_also_apk
    RepoFlavor.JS -> MR.strings.src_repo_also_js
    RepoFlavor.AIDOKU -> MR.strings.src_repo_also_aidoku
    RepoFlavor.MEDIA -> MR.strings.src_repo_also_media
    RepoFlavor.NOVEL, RepoFlavor.SHOSETSU, RepoFlavor.IREADER -> MR.strings.src_repo_also_novel
}
