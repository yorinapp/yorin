package mihon.feature.novels.ui

import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.verticalScroll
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
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.launch
import mihon.feature.media.jellyfin.ui.SheetButton
import mihon.feature.media.jellyfin.ui.SheetField
import mihon.feature.novels.opds.OpdsPreset
import mihon.feature.novels.opds.OpdsServerRecord
import mihon.feature.novels.opds.normalizeOpdsUrl
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Delete
import mihon.icons.materialsymbols.rounded.Dns
import mihon.icons.materialsymbols.rounded.Edit
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.FilterPill
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors

/**
 * Browse › Book servers in Novels: Project Gutenberg, the saved OPDS servers (a tap browses one; the pencil edits it
 * and the bin removes it) and the row that adds one.
 */
@Composable
fun NovelServersSection(viewModel: OpdsServersViewModel) {
    val navigator = LocalNavigator.currentOrThrow
    val servers by viewModel.list.collectAsStateWithLifecycle()
    var adding by rememberSaveable { mutableStateOf(false) }
    var editing by remember { mutableStateOf<OpdsServerRecord?>(null) }
    var removing by remember { mutableStateOf<OpdsServerRecord?>(null) }

    GroupedSection(header = stringResource(MR.strings.novels_book_servers)) {
        GroupedRow(
            title = stringResource(MR.strings.novels_server_gutenberg),
            subtitle = stringResource(MR.strings.novels_server_gutenberg_hint),
            icon = MaterialSymbols.Rounded.Book,
            iconColor = novelAccentText(),
            onClick = { navigator.push(GutenbergScreen()) },
        )
        servers.sortedBy { it.addedAt }.forEach { server ->
            GroupedDivider()
            GroupedRow(
                title = server.name,
                subtitle = server.subtitle,
                icon = MaterialSymbols.Rounded.Dns,
                iconColor = IosColors.Teal,
                chevron = false,
                trailing = {
                    Row {
                        IconButton(onClick = { editing = server }) {
                            Icon(
                                MaterialSymbols.Rounded.Edit,
                                contentDescription = stringResource(MR.strings.novels_edit_server),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        IconButton(onClick = { removing = server }) {
                            Icon(
                                MaterialSymbols.Rounded.Delete,
                                contentDescription = stringResource(MR.strings.jellyfin_remove),
                                tint = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                    }
                },
                onClick = { navigator.push(OpdsCatalogScreen(server.sourceId, title = server.name)) },
            )
        }
        GroupedDivider()
        GroupedRow(
            title = stringResource(MR.strings.novels_add_server),
            subtitle = stringResource(MR.strings.novels_add_server_hint).takeIf { servers.isEmpty() },
            icon = MaterialSymbols.Rounded.Add,
            chevron = false,
            onClick = { adding = true },
        )
    }

    if (adding) {
        AddOpdsServerSheet(server = null, viewModel = viewModel, onDismiss = { adding = false }, onSaved = {
            adding =
                false
        })
    }
    editing?.let { server ->
        AddOpdsServerSheet(server = server, viewModel = viewModel, onDismiss = { editing = null }, onSaved = {
            editing =
                null
        })
    }
    removing?.let { server ->
        AlertDialog(
            isDestructive = true,
            onDismissRequest = { removing = null },
            title = { Text(stringResource(MR.strings.novels_server_remove_title, server.name)) },
            text = { Text(stringResource(MR.strings.novels_server_remove_message)) },
            confirmButton = {
                TextButton(
                    onClick = {
                        viewModel.remove(server.sourceId)
                        removing = null
                    },
                ) { Text(stringResource(MR.strings.jellyfin_remove), color = IosColors.Red) }
            },
            dismissButton = {
                TextButton(onClick = { removing = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

@Composable
private fun OpdsPreset.label() = stringResource(
    when (this) {
        OpdsPreset.CUSTOM -> MR.strings.novels_preset_other
        OpdsPreset.CALIBRE -> MR.strings.novels_preset_calibre
        OpdsPreset.KAVITA -> MR.strings.novels_preset_kavita
        OpdsPreset.KOMGA -> MR.strings.novels_preset_komga
        OpdsPreset.STANDARD_EBOOKS -> MR.strings.novels_preset_standard
    },
)

@Composable
private fun OpdsPreset.note() = stringResource(
    when (this) {
        OpdsPreset.CUSTOM -> MR.strings.novels_preset_note_other
        OpdsPreset.CALIBRE -> MR.strings.novels_preset_note_calibre
        OpdsPreset.KAVITA -> MR.strings.novels_preset_note_kavita
        OpdsPreset.KOMGA -> MR.strings.novels_preset_note_komga
        OpdsPreset.STANDARD_EBOOKS -> MR.strings.novels_preset_note_standard
    },
)

/**
 * Adds a book server, or edits [server]. A saved password is never shown: an empty field keeps it. The server is
 * saved first and asked once; when it does not answer the sheet says so and stays until closed.
 */
@Composable
fun AddOpdsServerSheet(
    server: OpdsServerRecord?,
    viewModel: OpdsServersViewModel,
    onDismiss: () -> Unit,
    onSaved: () -> Unit,
    startAddress: String = "",
    startName: String = "",
    startUser: String = "",
) {
    val scope = rememberCoroutineScope()
    var preset by rememberSaveable {
        mutableStateOf(if (startAddress.isEmpty()) OpdsPreset.CALIBRE else OpdsPreset.CUSTOM)
    }
    var name by rememberSaveable { mutableStateOf(server?.name ?: startName) }
    var address by rememberSaveable { mutableStateOf(server?.url ?: startAddress) }
    var key by rememberSaveable { mutableStateOf("") }
    var user by rememberSaveable { mutableStateOf(server?.user ?: startUser) }
    var password by rememberSaveable { mutableStateOf("") }
    var forget by rememberSaveable { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var error by remember { mutableStateOf<String?>(null) }
    var warning by remember { mutableStateOf<String?>(null) }
    val editing = server != null
    // An edit shows the saved catalog address as it is.
    val active = if (editing) OpdsPreset.CUSTOM else preset
    val badAddress = stringResource(MR.strings.novels_server_bad_address)
    val unreachable = warning

    fun save() {
        val url = active.url(address, key)?.takeIf { normalizeOpdsUrl(it) != null }
        if (url == null) {
            error = badAddress
            return
        }
        if (busy) return
        busy = true
        error = null
        scope.launch {
            try {
                val (_, problem) = viewModel.save(server?.sourceId, name, url, user, password, forget)
                if (problem == null) {
                    onSaved()
                } else {
                    warning = problem.message.orEmpty().ifBlank { problem.javaClass.simpleName }
                }
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                error = e.message
            }
            busy = false
        }
    }

    AdaptiveSheet(onDismissRequest = onDismiss) {
        Column(
            Modifier.verticalScroll(rememberScrollState()).padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            Text(
                stringResource(if (editing) MR.strings.novels_edit_server else MR.strings.novels_add_server),
                style = MaterialTheme.typography.titleLarge,
            )
            if (!editing) {
                Row(
                    Modifier.scrollBleed(20.dp).horizontalScroll(rememberScrollState()).padding(horizontal = 20.dp),
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    OpdsPreset.entries.forEach { option ->
                        FilterPill(
                            selected = option == preset,
                            onClick = { preset = option },
                            label = { Text(option.label()) },
                        )
                    }
                }
            }
            Text(
                active.note(),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            SheetField(name, { name = it }, stringResource(MR.strings.novels_server_name_optional), KeyboardType.Text)
            if (active.fixedUrl == null) {
                SheetField(
                    address,
                    { address = it },
                    stringResource(
                        if (active == OpdsPreset.CUSTOM) {
                            MR.strings.novels_server_catalog_address
                        } else {
                            MR.strings.novels_server_address
                        },
                    ),
                    KeyboardType.Uri,
                )
            }
            if (active.needsKey) {
                SheetField(key, { key = it }, stringResource(MR.strings.novels_server_api_key), KeyboardType.Text)
            }
            SheetField(
                user,
                { user = it },
                stringResource(
                    if (active == OpdsPreset.STANDARD_EBOOKS) {
                        MR.strings.novels_server_patron_email
                    } else {
                        MR.strings.shares_username_optional
                    },
                ),
                if (active == OpdsPreset.STANDARD_EBOOKS) KeyboardType.Email else KeyboardType.Text,
            )
            if (active != OpdsPreset.KAVITA) {
                SheetField(
                    password,
                    { password = it },
                    stringResource(
                        when {
                            active == OpdsPreset.STANDARD_EBOOKS -> MR.strings.novels_server_password_empty
                            editing -> MR.strings.novels_server_password_keep
                            else -> MR.strings.suwayomi_password_optional
                        },
                    ),
                    KeyboardType.Password,
                    ImeAction.Go,
                    onGo = ::save,
                )
            }
            if (editing && !forget && server != null && viewModel.hasPassword(server.sourceId)) {
                TextButton(onClick = {
                    forget = true
                }) { Text(stringResource(MR.strings.novels_server_forget_password)) }
            }
            error?.let { Text(it, color = IosColors.Red, style = MaterialTheme.typography.bodySmall) }
            unreachable?.let {
                Text(
                    stringResource(MR.strings.novels_server_saved_unreachable, it),
                    color = IosColors.Orange,
                    style = MaterialTheme.typography.bodySmall,
                )
            }
            Spacer(Modifier.height(4.dp))
            if (unreachable != null) {
                SheetButton(stringResource(MR.strings.action_close), enabled = true, busy = false, onClick = onSaved)
            } else {
                SheetButton(
                    text = stringResource(MR.strings.action_save),
                    enabled = !busy && (active.fixedUrl != null || address.isNotBlank()),
                    busy = busy,
                    onClick = ::save,
                )
            }
        }
    }
}
