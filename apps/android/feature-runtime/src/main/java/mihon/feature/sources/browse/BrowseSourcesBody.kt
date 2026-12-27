package mihon.feature.sources.browse

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.combinedClickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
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
import androidx.compose.ui.draw.clip
import androidx.compose.ui.hapticfeedback.HapticFeedbackType
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalHapticFeedback
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.browse.SourceOptionsDialog
import eu.kanade.presentation.browse.components.SourceIcon
import eu.kanade.tachiyomi.ui.browse.extension.ExtensionFilterScreen
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceScreen
import eu.kanade.tachiyomi.ui.browse.source.browse.BrowseSourceViewModel.Listing
import eu.kanade.tachiyomi.util.system.LocaleHelper
import eu.kanade.tachiyomi.util.system.openInBrowser
import mihon.app.di.appGraph
import mihon.feature.managesources.ManageSourcesViewModel
import mihon.feature.managesources.ManagedItem
import mihon.feature.media.cloudstream.ui.CloudStreamBadge
import mihon.feature.media.hayase.HayaseSourceScreen
import mihon.feature.media.servers.ConnectedServersSection
import mihon.feature.media.servers.ServerScope
import mihon.feature.media.stremio.ui.StremioAddonScreen
import mihon.feature.media.ui.MediaMode
import mihon.feature.media.ui.MediaModes
import mihon.feature.media.ui.browse.MediaSourceScreen
import mihon.feature.media.ui.extensions.MediaSourceGroups
import mihon.feature.media.ui.label
import mihon.feature.novels.ui.NovelSourceScreen
import mihon.feature.sourcehealth.SourceHealthDot
import mihon.feature.sources.AvailableSource
import mihon.feature.sources.AvailableSourceRow
import mihon.feature.sources.BigRepoScreen
import mihon.feature.sources.GroupedItem
import mihon.feature.sources.InstallPermissionHost
import mihon.feature.sources.LanguageGroups
import mihon.feature.sources.SourceChoices
import mihon.feature.sources.SourceKind
import mihon.feature.sources.SourceMenu
import mihon.feature.sources.SourcesAddHost
import mihon.feature.sources.SourcesPageBuilder
import mihon.feature.sources.SourcesViewModel
import mihon.feature.sources.UninstallDialog
import mihon.feature.sources.kinds
import mihon.feature.sources.uninstallableFor
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Keep
import mihon.icons.materialsymbols.rounded.Tune
import mihon.icons.materialsymbols.roundedfilled.Keep
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.screens.LoadingScreen
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.GroupedSectionHeader
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.readableAccent
import tachiyomi.presentation.core.util.collectAsState
import tachiyomi.presentation.core.util.focusRing
import tachiyomi.presentation.core.util.secondaryItemAlpha
import eu.kanade.tachiyomi.ui.browse.source.SourcesViewModel as MangaSourcesViewModel

/** The modes that are on in Settings › Modes, in the chip's order. */
@Composable
fun rememberModesOn(): List<MediaMode> {
    val prefs = LocalContext.current.appGraph.mediaPreferences
    val enabled by prefs.enabled.collectAsState()
    val hidden by prefs.hiddenModes.collectAsState()
    val novels by prefs.novelsEnabled.collectAsState()
    return remember(enabled, hidden, novels) { MediaModes.visible(hidden, enabled, novels) }
}

/**
 * Browse › Sources: the installed sources of [mode], then what the repositories offer (`docs/design/browse-sources`).
 * With "Show every type as tabs" on, chips above the list switch the type here only.
 */
@Composable
fun BrowseSourcesBody(mode: MediaMode, padding: PaddingValues) {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val preferences = remember { context.appGraph.browseStylePreferences }
    val lastUsed by preferences.showLastUsed.collectAsState()
    val pinned by preferences.showPinned.collectAsState()
    val getMore by preferences.showGetMore.collectAsState()
    val tabs by preferences.everyTypeAsTabs.collectAsState()
    val chosen by preferences.chipMode.collectAsState()
    val modes = rememberModesOn()
    val current = if (tabs) modes.firstOrNull { it.name == chosen } ?: mode else mode
    val kind = SourceKind.of(current)
    // One row per source replaces the language groups
    val options = ViewOptions(lastUsed, pinned, groupByLanguage = false, getMore, serverGroups = true)

    val entries = rememberGroupedEntries(current)
    val manga = metroViewModel<MangaSourcesViewModel>()
    val mangaState = if (current == MediaMode.MANGA) manga.state.collectAsStateWithLifecycle().value else null
    val manage = metroViewModel<ManageSourcesViewModel>()
    val managed by manage.state.collectAsStateWithLifecycle()
    val vm = metroViewModel<SourcesViewModel>()
    val data by vm.state.collectAsStateWithLifecycle()
    val adding by vm.addState.collectAsStateWithLifecycle()
    val installs by vm.installs.collectAsStateWithLifecycle()
    val languages by vm.languages.collectAsStateWithLifecycle()
    val showEvery by vm.showEvery.collectAsStateWithLifecycle()
    val account = remember { context.appGraph.yorinAccount }
    val setup by account.setup.collectAsStateWithLifecycle()
    val signedIn by account.state.collectAsStateWithLifecycle()

    var query by rememberSaveable { mutableStateOf("") }
    var viewing by rememberSaveable { mutableStateOf(false) }
    var uninstalling by remember { mutableStateOf<ManagedItem?>(null) }
    val sourcePrefs = remember { context.appGraph.sourcePreferences }
    val choose: (BrowseEntry, Choice) -> Unit = { entry, choice ->
        val ids = entry.choiceIds
        when (choice) {
            Choice.PIN -> sourcePrefs.pinnedSources.set(
                SourceChoices.pinned(sourcePrefs.pinnedSources.get(), ids, !entry.pinned),
            )
            Choice.HIDE -> sourcePrefs.disabledSources.set(
                SourceChoices.hidden(sourcePrefs.disabledSources.get(), ids, hide = true),
            )
        }
    }
    val open: (BrowseEntry, Boolean) -> Unit = { entry, latest ->
        if (entry.variants.size > 1) sourcePrefs.chooseLanguage(entry.groupId, entry.lang)
        openEntry(navigator::push, entry, latest)
    }
    fun groupOf(sourceId: Long) = entries.sources.firstOrNull { sourceId in it.choiceIds }

    val plan = remember(entries.sources, query, options) { BrowseSourcesPlanner.plan(entries.sources, query, options) }
    val addons = remember(entries.addons, query) {
        entries.addons.filter { query.isBlank() || it.name.contains(query.trim(), ignoreCase = true) }
    }
    val updates = remember(managed.items, data.updates, kind) {
        val keys = managed.items.filter { kind in it.kinds }.mapTo(HashSet()) { it.ref.key }
        data.updates.filter { it.rowKey in keys }
    }
    val cards = remember(data.available, kind, languages, query, getMore, showEvery) {
        if (getMore) {
            BrowseSourcesPlanner.getMore(data.available, kind, languages, query, showEvery)
        } else {
            emptyList()
        }
    }
    val repoNames = remember(managed.items) {
        managed.items.filter { it.ref.isRepository }
            .mapNotNull { item -> SourcesPageBuilder.repoUrl(item.ref)?.let { it to item.title } }.toMap()
    }
    val noSources = entries.sources.isEmpty() && entries.addons.isEmpty()

    Box(Modifier.fillMaxSize()) {
        if (!entries.loaded) {
            LoadingScreen(Modifier.padding(padding))
        } else {
            LazyColumn(
                Modifier.fillMaxSize(),
                contentPadding = PaddingValues(
                    top = padding.calculateTopPadding(),
                    bottom = padding.calculateBottomPadding() + 16.dp,
                ),
            ) {
                if (tabs && modes.size > 1) {
                    item(key = "chips") {
                        Row(
                            Modifier.fillMaxWidth().horizontalScroll(rememberScrollState())
                                .padding(horizontal = 16.dp, vertical = 4.dp),
                            horizontalArrangement = Arrangement.spacedBy(8.dp),
                        ) {
                            modes.forEach { option ->
                                FilterPill(
                                    selected = option == current,
                                    onClick = { preferences.chipMode.set(option.name) },
                                    label = { Text(option.label()) },
                                )
                            }
                        }
                    }
                }
                item(key = "search") {
                    Row(verticalAlignment = Alignment.CenterVertically) {
                        IosSearchField(
                            query = query,
                            onQueryChange = { query = it },
                            placeholder = stringResource(MR.strings.bs_search_hint, current.label()),
                            modifier = Modifier.weight(1f),
                        )
                        IconButton(onClick = { viewing = true }, modifier = Modifier.padding(end = 8.dp)) {
                            Icon(
                                MaterialSymbols.Rounded.Tune,
                                contentDescription = stringResource(MR.strings.bs_view_options),
                            )
                        }
                    }
                }
                if (updates.isNotEmpty() && query.isBlank()) {
                    item(key = "updates") { UpdatesStrip(updates.map { it.name }, onUpdateAll = { vm.update() }) }
                }
                if (noSources && query.isBlank()) {
                    item(key = "empty") {
                        EmptySources(
                            mode = current,
                            copyable = signedIn.signedIn && setup.total > 0,
                            sources = setup.total,
                            onPaste = { vm.open("") },
                            onCopy = account::openSetupSheet,
                            onWhat = { context.openInBrowser("https://yorin.app/sources") },
                        )
                    }
                } else {
                    sourceSections(
                        plan = plan,
                        languages = languages,
                        onHide = { section ->
                            when (section) {
                                Section.LAST_USED -> preferences.showLastUsed.set(false)
                                Section.PINNED -> preferences.showPinned.set(false)
                            }
                        },
                        onLanguages = { navigator.push(ExtensionFilterScreen()) },
                        open = open,
                        onPick = { sourcePrefs.chooseLanguage(it.groupId, it.lang) },
                        onPin = { entry ->
                            if (entry.target is BrowseTarget.Manga) {
                                sourcePrefs.pinnedSources.set(
                                    SourceChoices.pinned(
                                        sourcePrefs.pinnedSources.get(),
                                        entry.choiceIds,
                                        !entry.pinButton,
                                    ),
                                )
                            }
                        },
                        onLong = { entry ->
                            (entry.target as? BrowseTarget.Manga)?.let { manga.showSourceDialog(it.source) }
                        },
                        uninstallOf = { entry -> entry.uninstallableIn(managed.items) },
                        onUninstall = { uninstalling = it },
                        onChoice = choose,
                    )
                    if (addons.isNotEmpty()) {
                        item(key = "addons-header") { GroupedSectionHeader(stringResource(MR.strings.bs_addons)) }
                        itemsOf(addons, "a", { it.key }) { index, entry ->
                            GroupedItem(index, addons.size) {
                                EntryRow(
                                    entry,
                                    onClick = { open(entry, false) },
                                    onChoice = { choice: Choice -> choose(entry, choice) }
                                        .takeIf { entry.target !is BrowseTarget.Torrent },
                                )
                            }
                        }
                    }
                    if (query.isNotBlank() && plan.isEmpty && addons.isEmpty()) {
                        item(key = "no-match") {
                            Text(
                                stringResource(MR.strings.bs_no_match),
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                                modifier = Modifier.padding(horizontal = 32.dp, vertical = 12.dp),
                            )
                        }
                    }
                }
                if (query.isBlank()) {
                    item(key = "servers") {
                        ConnectedServersSection(
                            if (current ==
                                MediaMode.MANGA
                            ) {
                                ServerScope.MANGA
                            } else {
                                ServerScope.VIDEO
                            },
                        )
                    }
                }
                if (cards.isNotEmpty()) {
                    item(key = "more-header") {
                        Column(Modifier.padding(start = 32.dp, end = 32.dp, top = 24.dp, bottom = 8.dp)) {
                            Text(
                                stringResource(MR.strings.bs_get_more),
                                style = MaterialTheme.typography.titleLarge,
                                fontWeight = FontWeight.Bold,
                            )
                            Text(
                                stringResource(MR.strings.bs_get_more_subtitle, current.label()),
                                style = MaterialTheme.typography.bodySmall,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                    itemsOf(cards, "card", { it.repoUrl }) { _, card ->
                        val name = repoNames[card.repoUrl]
                            ?: card.repoUrl.takeIf { it.isNotBlank() }?.let(MediaSourceGroups::repoLabel)
                            ?: stringResource(MR.strings.ms_extension_repos)
                        RepoCardView(
                            card = card,
                            name = name,
                            installs = installs,
                            onInstallAll = {
                                vm.install(
                                    BrowseSourcesPlanner.installable(
                                        data.available.filter { it.repoUrl == card.repoUrl },
                                        kind,
                                        languages,
                                        showEvery,
                                    ),
                                )
                            },
                            onInstall = { vm.install(listOf(it)) },
                            onOpen = { navigator.push(BigRepoScreen(card.repoUrl.ifBlank { null }, kind)) },
                        )
                    }
                }
            }
        }
    }

    SourcesAddHost(vm, adding, languages, onServerDone = vm::dismissAdd)
    InstallPermissionHost(vm)
    if (viewing) {
        ViewOptionsSheet(
            options = options,
            onChange = { next ->
                preferences.showLastUsed.set(next.lastUsed)
                preferences.showPinned.set(next.pinned)
                preferences.showGetMore.set(next.getMore)
            },
            onDismiss = { viewing = false },
        )
    }
    mangaState?.dialog?.let { dialog ->
        SourceOptionsDialog(
            source = dialog.source,
            onClickPin = {
                groupOf(dialog.source.id)?.let { choose(it, Choice.PIN) } ?: manga.togglePin(dialog.source)
                manga.closeDialog()
            },
            onClickDisable = {
                groupOf(dialog.source.id)?.let { choose(it, Choice.HIDE) } ?: manga.toggleSource(dialog.source)
                manga.closeDialog()
            },
            onDismiss = manga::closeDialog,
            onClickUninstall = uninstallableFor(managed.items, dialog.source.id)?.let { item ->
                {
                    manga.closeDialog()
                    uninstalling = item
                }
            },
        )
    }
    uninstalling?.let { item -> UninstallDialog(item, manage) { uninstalling = null } }
}

private enum class Section { LAST_USED, PINNED }

/** What the long-press menu of a non-manga source changes. */
private enum class Choice { PIN, HIDE }

private fun openEntry(push: (cafe.adriel.voyager.core.screen.Screen) -> Unit, entry: BrowseEntry, latest: Boolean) {
    when (val target = entry.target) {
        is BrowseTarget.Manga -> push(
            BrowseSourceScreen(target.source.id, (if (latest) Listing.Latest else Listing.Popular).query),
        )
        is BrowseTarget.Media -> push(MediaSourceScreen(target.sourceId))
        is BrowseTarget.Addon -> push(StremioAddonScreen(target.key))
        is BrowseTarget.Novel -> push(NovelSourceScreen(target.sourceId))
        is BrowseTarget.Torrent -> push(HayaseSourceScreen(target.sourceId))
    }
}

private fun <T> LazyListScope.itemsOf(
    list: List<T>,
    prefix: String,
    key: (T) -> String,
    content: @Composable (Int, T) -> Unit,
) {
    items(list.size, key = { "$prefix-" + key(list[it]) }) { content(it, list[it]) }
}

private fun LazyListScope.sourceSections(
    plan: BrowsePlan<BrowseEntry>,
    languages: List<String>,
    onHide: (Section) -> Unit,
    onLanguages: () -> Unit,
    open: (BrowseEntry, Boolean) -> Unit,
    onPick: (BrowseEntry) -> Unit,
    onPin: (BrowseEntry) -> Unit,
    onLong: (BrowseEntry) -> Unit,
    uninstallOf: (BrowseEntry) -> ManagedItem?,
    onUninstall: (ManagedItem) -> Unit,
    onChoice: (BrowseEntry, Choice) -> Unit,
) {
    fun LazyListScope.rows(
        rows: List<BrowseEntry>,
        prefix: String,
    ) = itemsOf(rows, prefix, { it.key }) { index, entry ->
        GroupedItem(index, rows.size) {
            EntryRow(
                entry,
                onClick = { open(entry, false) },
                onPick = onPick,
                onLanguages = onLanguages,
                onLatest = { open(entry, true) },
                onPin = { onPin(entry) },
                onLong = { onLong(entry) }.takeIf { entry.target is BrowseTarget.Manga },
                onChoice = { choice: Choice -> onChoice(entry, choice) }.takeIf { entry.target !is BrowseTarget.Manga },
                onUninstall = uninstallOf(entry)?.let { item -> { onUninstall(item) } },
            )
        }
    }
    if (plan.lastUsed.isNotEmpty()) {
        item(key = "lu-header") {
            GroupedSectionHeader(
                stringResource(MR.strings.bs_last_used),
                trailing = { HeaderButton(stringResource(MR.strings.bs_hide)) { onHide(Section.LAST_USED) } },
            )
        }
        rows(plan.lastUsed, "lu")
    }
    if (plan.pinned.isNotEmpty()) {
        item(key = "pin-header") {
            GroupedSectionHeader(
                stringResource(MR.strings.bs_pinned),
                trailing = { HeaderButton(stringResource(MR.strings.bs_hide)) { onHide(Section.PINNED) } },
            )
        }
        rows(plan.pinned, "pin")
    }
    plan.flat?.takeIf { it.isNotEmpty() }?.let { flat ->
        item(key = "flat-header") {
            val context = LocalContext.current
            GroupedSectionHeader(
                stringResource(MR.strings.src_installed_section) + " · ${flat.size}",
                trailing = {
                    val names = languages.filter { LanguageGroups.code(it) != LanguageGroups.ALL }
                        .joinToString(", ") { LocaleHelper.getSourceDisplayName(it, context) }
                    if (names.isNotEmpty()) HeaderButton(names, onLanguages)
                },
            )
        }
        rows(flat, "flat")
        item(key = "flat-footer") { GroupedSectionFooter(stringResource(MR.strings.src_one_row_footer)) }
    }
    plan.groups.forEach { group ->
        item(key = "g-header-${group.lang}") {
            GroupedSectionHeader("Suwayomi · " + group.lang.removePrefix("suwayomi:"))
        }
        rows(group.rows, "g-${group.lang}")
    }
}

@Composable
private fun HeaderButton(text: String, onClick: () -> Unit) {
    Text(
        text,
        style = MaterialTheme.typography.labelLarge,
        color = MaterialTheme.colorScheme.onSurfaceVariant,
        modifier = Modifier.clip(CircleShape).focusRing().clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 4.dp),
    )
}

@Composable
private fun EntryIcon(entry: BrowseEntry) {
    val target = entry.target
    if (target is BrowseTarget.Manga) {
        SourceIcon(target.source, Modifier.size(40.dp))
    } else {
        mihon.feature.sources.SourceMono(entry.name, entry.icon, 40.dp)
    }
}

@Composable
private fun EntryRow(
    entry: BrowseEntry,
    onClick: () -> Unit,
    onPick: (BrowseEntry) -> Unit = {},
    onLanguages: () -> Unit = {},
    onLatest: (() -> Unit)? = null,
    onPin: (() -> Unit)? = null,
    onLong: (() -> Unit)? = null,
    /** A source that is not a manga one: its long-press menu offers Pin and Hide from Browse. */
    onChoice: ((Choice) -> Unit)? = null,
    /** Also Uninstall in that menu. */
    onUninstall: (() -> Unit)? = null,
) {
    val context = LocalContext.current
    val haptic = LocalHapticFeedback.current
    var menu by remember { mutableStateOf(false) }
    Row(
        Modifier
            .fillMaxWidth()
            .focusRing()
            .then(
                if (onLong != null) {
                    Modifier.combinedClickable(onClick = onClick, onLongClick = onLong)
                } else if (onChoice != null) {
                    Modifier.combinedClickable(
                        onClick = onClick,
                        onLongClick = {
                            haptic.performHapticFeedback(HapticFeedbackType.LongPress)
                            menu = true
                        },
                    )
                } else {
                    Modifier.clickable(onClick = onClick)
                },
            )
            .padding(horizontal = 16.dp, vertical = 8.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        EntryIcon(entry)
        if (onChoice != null) {
            SourceMenu(
                expanded = menu,
                onDismiss = { menu = false },
                pinned = entry.pinned,
                onPin = { onChoice(Choice.PIN) },
                onHide = { onChoice(Choice.HIDE) },
                onUninstall = onUninstall,
            )
        }
        Column(Modifier.weight(1f)) {
            Text(entry.name, maxLines = 1, overflow = TextOverflow.Ellipsis, style = MaterialTheme.typography.bodyLarge)
            val line = entry.subtitle.takeIf { entry.tag != null }
                ?: if (entry.variants.size > 1) {
                    pluralStringResource(MR.plurals.src_lang_count, entry.variants.size, entry.variants.size)
                } else {
                    LocaleHelper.getSourceDisplayName(entry.lang, context).takeIf { entry.lang.isNotEmpty() }
                }
            Row(verticalAlignment = Alignment.CenterVertically, horizontalArrangement = Arrangement.spacedBy(6.dp)) {
                if (entry.cloudStream) CloudStreamBadge() else entry.tag?.let { Tag(it) }
                if (line != null) {
                    Text(
                        line,
                        style = MaterialTheme.typography.bodySmall,
                        modifier = Modifier.secondaryItemAlpha(),
                        maxLines = 1,
                        overflow = TextOverflow.Ellipsis,
                    )
                }
            }
        }
        if (entry.variants.size > 1) LanguageButton(entry, onPick, onLanguages)
        (entry.target as? BrowseTarget.Manga)?.let { SourceHealthDot(it.source.id) }
        if (entry.latest && onLatest != null) {
            Text(
                stringResource(MR.strings.latest),
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                color = MaterialTheme.colorScheme.readableAccent(),
                modifier = Modifier
                    .clip(CircleShape)
                    .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
                    .clickable(role = Role.Button, onClick = onLatest)
                    .padding(horizontal = 10.dp, vertical = 4.dp),
            )
        }
        if (onPin != null && entry.target is BrowseTarget.Manga) {
            val on = entry.pinButton
            IconButton(onClick = onPin) {
                Icon(
                    if (on) MaterialSymbols.RoundedFilled.Keep else MaterialSymbols.Rounded.Keep,
                    contentDescription = stringResource(if (on) MR.strings.action_unpin else MR.strings.action_pin),
                    tint = if (on) MaterialTheme.colorScheme.primary else MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
    }
}

@Composable
private fun Tag(text: String) {
    Text(
        text,
        style = MaterialTheme.typography.labelSmall,
        fontWeight = FontWeight.Bold,
        color = MaterialTheme.colorScheme.primary,
        modifier = Modifier
            .clip(RoundedCornerShape(4.dp))
            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
            .padding(horizontal = 5.dp, vertical = 1.dp),
    )
}

@Composable
private fun UpdatesStrip(names: List<String>, onUpdateAll: () -> Unit) {
    Row(
        Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp))
            .background(MaterialTheme.colorScheme.card)
            .padding(start = 12.dp, end = 12.dp, top = 10.dp, bottom = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Row {
            names.take(2).forEachIndexed { index, name ->
                Box(Modifier.offset(x = (-10 * index).dp)) {
                    mihon.feature.sources.SourceMono(name, null, 32.dp)
                }
            }
        }
        Column(Modifier.weight(1f)) {
            Text(
                pluralStringResource(MR.plurals.bs_updates_count, names.size, names.size),
                style = MaterialTheme.typography.bodyLarge,
                fontWeight = FontWeight.SemiBold,
            )
            Text(
                names.joinToString(", "),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
        }
        TextButton(
            onClick = onUpdateAll,
            modifier = Modifier.clip(CircleShape).background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f)),
        ) { Text(stringResource(MR.strings.ext_update_all)) }
    }
}

@Composable
private fun RepoCardView(
    card: RepoCard,
    name: String,
    installs: Map<String, mihon.feature.sources.InstallStep>,
    onInstallAll: () -> Unit,
    onInstall: (AvailableSource) -> Unit,
    onOpen: () -> Unit,
) {
    val context = LocalContext.current
    val languageNames = card.languages.joinToString(", ") { LocaleHelper.getSourceDisplayName(it, context) }
    val summary = stringResource(MR.strings.bs_repo_summary, card.notInstalled, languageNames)
    Column(
        Modifier.padding(horizontal = 16.dp, vertical = 6.dp).fillMaxWidth()
            .clip(RoundedCornerShape(12.dp)).background(MaterialTheme.colorScheme.card),
    ) {
        Row(
            Modifier.fillMaxWidth().focusRing().clickable(
                onClick = onOpen,
            ).padding(start = 16.dp, end = 8.dp, top = 8.dp, bottom = 8.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            mihon.feature.sources.SourceMono(name, null, 36.dp)
            Column(Modifier.weight(1f)) {
                Text(name, fontWeight = FontWeight.SemiBold, maxLines = 1, overflow = TextOverflow.Ellipsis)
                Text(
                    summary,
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                )
            }
            if (card.expanded) {
                TextButton(onClick = onInstallAll) { Text(stringResource(MR.strings.bs_install_all)) }
            } else {
                Icon(
                    MaterialSymbols.Rounded.ChevronRight,
                    contentDescription = null,
                    tint = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        if (card.expanded) {
            card.shown.forEach { source ->
                androidx.compose.material3.HorizontalDivider(
                    Modifier.padding(start = 64.dp),
                    0.5.dp,
                    MaterialTheme.colorScheme.outlineVariant,
                )
                AvailableSourceRow(source, installs[source.id], onGet = { onInstall(source) })
            }
            androidx.compose.material3.HorizontalDivider(
                thickness = 0.5.dp,
                color = MaterialTheme.colorScheme.outlineVariant,
            )
            Text(
                stringResource(MR.strings.src_show_all, card.notInstalled),
                color = MaterialTheme.colorScheme.primary,
                textAlign = androidx.compose.ui.text.style.TextAlign.Center,
                modifier = Modifier.fillMaxWidth().focusRing().clickable(onClick = onOpen).padding(vertical = 13.dp),
            )
        }
    }
}

@Composable
private fun EmptySources(
    mode: MediaMode,
    copyable: Boolean,
    sources: Int,
    onPaste: () -> Unit,
    onCopy: () -> Unit,
    onWhat: () -> Unit,
) {
    Column(Modifier.fillMaxWidth().padding(top = 24.dp)) {
        Text(
            stringResource(MR.strings.bs_empty_title, mode.label()),
            style = MaterialTheme.typography.headlineSmall,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp),
        )
        Text(
            stringResource(MR.strings.bs_empty_body),
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            textAlign = androidx.compose.ui.text.style.TextAlign.Center,
            modifier = Modifier.fillMaxWidth().padding(horizontal = 32.dp, vertical = 8.dp),
        )
        GroupedSection(Modifier.padding(top = 12.dp)) {
            GroupedRow(
                title = stringResource(MR.strings.src_empty_paste),
                subtitle = stringResource(MR.strings.src_empty_paste_detail),
                onClick = onPaste,
            )
        }
        if (copyable) {
            GroupedSection(Modifier.padding(top = 12.dp)) {
                GroupedRow(
                    title = stringResource(MR.strings.src_empty_copy),
                    subtitle = stringResource(MR.strings.src_empty_copy_detail, sources),
                    onClick = onCopy,
                )
            }
        }
        GroupedSection(Modifier.padding(top = 12.dp)) {
            GroupedRow(title = stringResource(MR.strings.bs_what_is_repo), onClick = onWhat)
        }
    }
}

@Composable
private fun ViewOptionsSheet(options: ViewOptions, onChange: (ViewOptions) -> Unit, onDismiss: () -> Unit) {
    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(Modifier.padding(vertical = 16.dp)) {
            Text(
                stringResource(MR.strings.bs_show_in_sources),
                style = MaterialTheme.typography.titleLarge,
                modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
            )
            GroupedSection(footer = stringResource(MR.strings.bs_view_footer)) {
                GroupedSwitchRow(
                    stringResource(MR.strings.bs_last_used),
                    options.lastUsed,
                    { onChange(options.copy(lastUsed = it)) },
                )
                GroupedSwitchRow(
                    stringResource(MR.strings.bs_pinned),
                    options.pinned,
                    { onChange(options.copy(pinned = it)) },
                )
                GroupedSwitchRow(
                    stringResource(MR.strings.bs_get_more),
                    options.getMore,
                    { onChange(options.copy(getMore = it)) },
                )
            }
        }
    }
}
