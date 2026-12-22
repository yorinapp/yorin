package mihon.feature.account.setup

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Snackbar
import androidx.compose.material3.SnackbarDuration
import androidx.compose.material3.SnackbarHost
import androidx.compose.material3.SnackbarHostState
import androidx.compose.material3.SnackbarResult
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.FloatingTabBarHeight
import eu.kanade.presentation.components.FloatingTabBarMargin
import mihon.app.di.appGraph
import mihon.feature.account.YorinAccount
import mihon.feature.media.jellyfin.ui.AddServerSheet
import mihon.feature.media.jellyfin.ui.SERVER_KIND_SUWAYOMI
import mihon.feature.novels.ui.AddOpdsServerSheet
import mihon.feature.novels.ui.OpdsServersViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.MoreVert
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.account.SetupEntry
import yorin.account.SetupItem
import yorin.account.SetupKeys
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.components.YorinSheet
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.designsystem.theme.LocalDeviceCapabilities
import yorin.navigation.Route

@Composable
private fun reasonText(reason: String?): String? = when (reason) {
    "secret" -> stringResource(MR.strings.setup_reason_secret)
    "sign_in" -> stringResource(MR.strings.setup_reason_sign_in)
    "system_installer" -> stringResource(MR.strings.setup_reason_system_installer)
    "platform" -> stringResource(MR.strings.setup_reason_platform)
    "unknown" -> stringResource(MR.strings.setup_reason_unknown)
    "invalid" -> stringResource(MR.strings.setup_reason_invalid)
    else -> null
}

/** The line under "Set up from your account" on the account screen. */
@Composable
fun setupLine(status: SetupStatus): String? {
    val result = status.result ?: return null
    return when {
        result.total == 0 -> stringResource(MR.strings.setup_row_empty)
        status.needsYou > 0 -> stringResource(
            MR.strings.setup_row_ready_needs,
            status.ready,
            status.total,
            status.needsYou,
        )
        else -> stringResource(MR.strings.setup_row_ready, status.ready, status.total)
    }
}

/** Snackbar after a sync that changed something (bottom of the app), and the sheet it opens. */
@Composable
fun SetupSnackbarHost(account: YorinAccount) {
    val status by account.setup.collectAsState()
    val host = remember { SnackbarHostState() }
    val notice = status.notice
    val message = notice?.let { stringResource(MR.strings.setup_snackbar, it.ready.size, it.total) }
    val view = stringResource(MR.strings.setup_snackbar_view)
    LaunchedEffect(notice) {
        if (message == null) return@LaunchedEffect
        val r = host.showSnackbar(message, actionLabel = view, duration = SnackbarDuration.Long)
        account.noticeShown()
        if (r == SnackbarResult.ActionPerformed) account.openSetupSheet()
    }
    // Above the floating tab bar, in the theme's own colours (the default snackbar is light on dark themes).
    SnackbarHost(
        host,
        modifier = Modifier.navigationBarsPadding().padding(bottom = FloatingTabBarHeight + FloatingTabBarMargin),
    ) { data ->
        Snackbar(
            data,
            containerColor = MaterialTheme.colorScheme.surfaceContainerHighest,
            contentColor = MaterialTheme.colorScheme.onSurface,
            actionColor = MaterialTheme.colorScheme.primary,
        )
    }
}

/** "Set up from your account": Needs you, Failed (Retry), Not on this device and Set up, the last two folded. */
@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun SetupSheetHost(onOpen: (SetupEntry) -> Unit) {
    val account = LocalContext.current.appGraph.yorinAccount
    val status by account.setup.collectAsState()
    var signIn by remember { mutableStateOf<SetupEntry?>(null) }
    val dpad = LocalDeviceCapabilities.current.isDpad
    val appNavigator = requireNotNull(LocalAppNavigator.current)
    if (!status.sheetOpen) return
    YorinSheet(
        onDismissRequest = account::closeSetupSheet,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
    ) {
        SetupSheetContent(
            status,
            account,
            // A server row signs in right here; every other row goes where it is set up. The TV has no Browse tab
            // for [onOpen] to switch to: its sources open on their own back stack over the TV's menu.
            onOpen = { entry ->
                when {
                    entry.key.startsWith("server:") -> signIn = entry
                    dpad -> {
                        account.closeSetupSheet()
                        appNavigator.push(Route.Sources())
                    }
                    else -> onOpen(entry)
                }
            },
            modifier = Modifier.tvFocusOnEnter(),
        )
    }
    signIn?.let { entry ->
        SetupServerSignIn(entry) {
            signIn = null
            account.refreshSetup()
        }
    }
}

/** The add-server sheet for a server row, with its kind, name, address and user filled in; only the secrets are left. */
@Composable
private fun SetupServerSignIn(entry: SetupEntry, onDone: () -> Unit) {
    val item = SetupKeys.parse(entry.key) as? SetupItem.Server
    if (item == null) {
        LaunchedEffect(Unit) { onDone() }
        return
    }
    when (item.server) {
        "opds" -> AddOpdsServerSheet(
            server = null,
            viewModel = metroViewModel<OpdsServersViewModel>(),
            onDismiss = onDone,
            onSaved = onDone,
            startAddress = item.url,
            startName = entry.name,
            startUser = item.user,
        )
        else -> AddServerSheet(
            onDismissRequest = onDone,
            startKind = if (item.server == "suwayomi") SERVER_KIND_SUWAYOMI else 0,
            startAddress = item.url,
            startName = entry.name,
            startUsername = item.user,
        )
    }
}

/** The overflow of a row that can be set aside. */
@Composable
private fun SkipMenu(onSkip: () -> Unit) {
    var open by remember { mutableStateOf(false) }
    IconButton(onClick = { open = true }) {
        Icon(MaterialSymbols.Rounded.MoreVert, contentDescription = stringResource(MR.strings.setup_more))
        YorinDropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            YorinDropdownMenuItem(
                label = stringResource(MR.strings.setup_skip),
                onClick = {
                    open = false
                    onSkip()
                },
            )
        }
    }
}

@Composable
fun SetupSheetContent(
    status: SetupStatus,
    account: YorinAccount,
    onOpen: (SetupEntry) -> Unit,
    modifier: Modifier = Modifier,
) {
    val result = status.result
    var showUnavailable by remember { mutableStateOf(false) }
    var showReady by remember { mutableStateOf(false) }
    var showSkipped by remember { mutableStateOf(false) }
    Column(modifier.fillMaxWidth().navigationBarsPadding().verticalScroll(rememberScrollState())) {
        Text(
            stringResource(MR.strings.setup_row_title),
            Modifier.padding(horizontal = 24.dp),
            style = MaterialTheme.typography.titleLarge,
        )
        setupLine(status)?.let {
            Text(
                it,
                Modifier.padding(horizontal = 24.dp, vertical = 4.dp),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        if (result == null) {
            Spacer(Modifier.height(24.dp))
            return@Column
        }
        val apks = result.needsYou.filter { it.reason == "system_installer" }
        val other = result.needsYou - apks.toSet()
        if (result.needsYou.isNotEmpty()) {
            GroupedSection(header = stringResource(MR.strings.setup_needs_you)) {
                if (apks.isNotEmpty()) {
                    GroupedRow(
                        title = stringResource(MR.strings.setup_android_extensions, apks.size),
                        subtitle = status.installing?.let { (done, total) ->
                            stringResource(MR.strings.setup_installing, done + 1, total)
                        } ?: stringResource(MR.strings.setup_android_extensions_note),
                        chevron = false,
                        trailing = {
                            if (status.installing != null) {
                                CircularProgressIndicator(Modifier.size(20.dp), strokeWidth = 2.dp)
                            } else {
                                TextButton(onClick = account::installAllSetup) {
                                    Text(stringResource(MR.strings.setup_install_all))
                                }
                            }
                        },
                        onClick = if (status.installing == null) account::installAllSetup else null,
                    )
                }
                other.forEachIndexed { i, entry ->
                    if (apks.isNotEmpty() || i > 0) GroupedDivider(startInset = 16.dp)
                    GroupedRow(
                        title = entry.name,
                        subtitle = reasonText(entry.reason),
                        chevron = false,
                        trailing = {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                TextButton(onClick = { onOpen(entry) }) {
                                    Text(
                                        stringResource(
                                            if (entry.reason == "secret") {
                                                MR.strings.setup_action_add_link
                                            } else {
                                                MR.strings.setup_action_sign_in
                                            },
                                        ),
                                    )
                                }
                                SkipMenu { account.skipSetup(entry.key) }
                            }
                        },
                        onClick = { onOpen(entry) },
                    )
                }
            }
        }
        if (result.failed.isNotEmpty()) {
            GroupedSection(header = stringResource(MR.strings.setup_failed)) {
                result.failed.forEachIndexed { i, entry ->
                    if (i > 0) GroupedDivider(startInset = 16.dp)
                    GroupedRow(
                        title = entry.name,
                        subtitle = entry.message ?: reasonText(entry.reason),
                        chevron = false,
                        trailing = {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                TextButton(onClick = { account.retrySetup(entry.key) }) {
                                    Text(stringResource(MR.strings.setup_retry))
                                }
                                SkipMenu { account.skipSetup(entry.key) }
                            }
                        },
                        onClick = { account.retrySetup(entry.key) },
                    )
                }
            }
        }
        if (result.unavailable.isNotEmpty()) {
            GroupedSection(footer = if (showUnavailable) stringResource(MR.strings.setup_unavailable_note) else null) {
                GroupedRow(
                    title = stringResource(MR.strings.setup_unavailable),
                    value = result.unavailable.size.toString(),
                    onClick = { showUnavailable = !showUnavailable },
                )
                if (showUnavailable) entries(result.unavailable) { account.skipSetup(it.key) }
            }
        }
        if (result.ready.isNotEmpty()) {
            GroupedSection {
                GroupedRow(
                    title = stringResource(MR.strings.setup_ready),
                    value = result.ready.size.toString(),
                    onClick = { showReady = !showReady },
                )
                if (showReady) entries(result.ready)
            }
        }
        if (result.skipped.isNotEmpty()) {
            GroupedSection(footer = if (showSkipped) stringResource(MR.strings.setup_skipped_note) else null) {
                GroupedRow(
                    title = stringResource(MR.strings.setup_skipped, result.skipped.size),
                    onClick = { showSkipped = !showSkipped },
                )
                if (showSkipped) {
                    result.skipped.forEach { entry ->
                        GroupedDivider(startInset = 16.dp)
                        GroupedRow(
                            title = entry.name,
                            subtitle = entry.key.substringBefore(':'),
                            chevron = false,
                            trailing = {
                                TextButton(onClick = { account.unskipSetup(entry.key) }) {
                                    Text(stringResource(MR.strings.setup_unskip))
                                }
                            },
                        )
                    }
                }
            }
        }
        Spacer(Modifier.height(24.dp))
    }
}

@Composable
private fun entries(list: List<SetupEntry>, onSkip: ((SetupEntry) -> Unit)? = null) {
    list.forEach { entry ->
        GroupedDivider(startInset = 16.dp)
        GroupedRow(
            title = entry.name,
            subtitle = reasonText(entry.reason) ?: entry.key.substringBefore(':'),
            chevron = false,
            trailing = onSkip?.let { skip -> { SkipMenu { skip(entry) } } },
        )
    }
}

/** The count of what waits for the user, as the red dot of the board. */
@Composable
fun SetupBadge(count: Int) {
    Text(
        count.toString(),
        Modifier
            .padding(end = 4.dp)
            .background(MaterialTheme.colorScheme.error, androidx.compose.foundation.shape.CircleShape)
            .padding(horizontal = 8.dp, vertical = 2.dp),
        style = MaterialTheme.typography.labelMedium,
        color = MaterialTheme.colorScheme.onError,
    )
}
