package mihon.feature.novels.ui

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.foundation.text.KeyboardActions
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.Button
import androidx.compose.material3.FilledTonalButton
import androidx.compose.material3.Icon
import androidx.compose.material3.LocalTextStyle
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.SegmentedButton
import androidx.compose.material3.SegmentedButtonDefaults
import androidx.compose.material3.SingleChoiceSegmentedButtonRow
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.assistedMetroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import mihon.feature.novels.NovelPluginSettings
import mihon.feature.novels.NovelSettingDefinition
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.AlertDialog
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.tvFocusOnEnter
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.navigation.LocalAppNavigator
import yorin.navigation.Route

/** The settings a plugin declares (`pluginSettings`): text, switches, a dropdown per `Select`, checkbox groups. */
class NovelPluginSettingsScreen(private val sourceId: Long) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val appNavigator = requireNotNull(LocalAppNavigator.current)
        val viewModel = assistedMetroViewModel<NovelPluginSettingsViewModel, NovelPluginSettingsViewModel.Factory> {
            create(sourceId)
        }
        val state by viewModel.state.collectAsStateWithLifecycle()
        var cookiesCleared by remember { mutableStateOf(false) }
        var confirmRemove by remember { mutableStateOf(false) }

        Scaffold(
            topBar = {
                AppBar(
                    title = stringResource(MR.strings.novels_plugin_settings_title, state.name)
                        .takeIf { state.name.isNotBlank() } ?: stringResource(MR.strings.action_settings),
                    navigateUp = navigator::pop,
                )
            },
        ) { padding ->
            LazyColumn(
                Modifier.fillMaxSize(),
                contentPadding = androidx.compose.foundation.layout.PaddingValues(
                    top = padding.calculateTopPadding(),
                    bottom = 24.dp,
                ),
            ) {
                item(key = "header") {
                    SourceHeader(
                        name = state.name,
                        facts = listOf(state.version, state.site.substringAfter("://").trimEnd('/')),
                        update = state.update?.version,
                        onBrowse = { navigator.push(NovelSourceScreen(sourceId)) },
                        onUpdate = viewModel::updatePlugin,
                    )
                }
                item(key = "covers") {
                    GroupedSection(
                        header = stringResource(MR.strings.novels_covers),
                        footer = stringResource(MR.strings.novels_covers_footer),
                    ) {
                        val options = listOf(
                            false to MR.strings.novels_covers_source,
                            true to MR.strings.novels_covers_catalog,
                        )
                        SingleChoiceSegmentedButtonRow(Modifier.fillMaxWidth().padding(12.dp)) {
                            options.forEachIndexed { index, (catalog, label) ->
                                SegmentedButton(
                                    selected = state.catalogFirst == catalog,
                                    onClick = { viewModel.setCatalogFirst(catalog) },
                                    shape = SegmentedButtonDefaults.itemShape(index, options.size),
                                ) { Text(stringResource(label)) }
                            }
                        }
                    }
                }
                if (state.site.isNotBlank()) {
                    item(key = "site") {
                        GroupedSection(
                            header = stringResource(MR.strings.novels_site_access),
                            modifier = Modifier.padding(top = 16.dp),
                        ) {
                            GroupedRow(
                                title = stringResource(MR.strings.action_open_in_web_view),
                                chevron = true,
                                onClick = { appNavigator.push(Route.WebView(state.site, state.name)) },
                            )
                            GroupedDivider()
                            GroupedRow(
                                title = stringResource(MR.strings.novels_clear_cookies),
                                chevron = false,
                                onClick = {
                                    viewModel.clearCookies()
                                    cookiesCleared = true
                                },
                                value = if (cookiesCleared) stringResource(MR.strings.novels_cookies_cleared) else null,
                            )
                        }
                    }
                }
                if (state.definitions.isNotEmpty()) {
                    item(key = "settings") {
                        GroupedSection(
                            header = stringResource(MR.strings.novels_plugin_settings_header),
                            modifier = Modifier.padding(top = 16.dp),
                            footer = stringResource(MR.strings.novels_plugin_settings_footer),
                        ) {
                            state.definitions.forEachIndexed { index, definition ->
                                if (index > 0) GroupedDivider()
                                SettingRow(definition, state.values[definition.key], viewModel::set)
                            }
                        }
                    }
                }
                if (state.hosts.isNotEmpty()) {
                    item(key = "browser") {
                        GroupedSection(
                            modifier = Modifier.padding(top = 16.dp),
                            footer = stringResource(MR.strings.novels_browser_mode_footer),
                        ) {
                            state.hosts.forEachIndexed { index, (host, enabled) ->
                                if (index > 0) GroupedDivider()
                                GroupedSwitchRow(
                                    title = stringResource(MR.strings.novels_browser_mode),
                                    subtitle = host,
                                    checked = enabled,
                                    onCheckedChange = { viewModel.setBrowserMode(host, it) },
                                )
                            }
                        }
                    }
                }
                item(key = "reset") {
                    GroupedSection(modifier = Modifier.padding(top = 16.dp)) {
                        if (state.definitions.isNotEmpty()) {
                            GroupedRow(
                                title = stringResource(MR.strings.novels_plugin_settings_reset),
                                titleColor = IosColors.Red,
                                chevron = false,
                                onClick = viewModel::reset,
                            )
                            GroupedDivider()
                        }
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.novels_show_in_browse),
                            checked = state.shownInBrowse,
                            onCheckedChange = viewModel::setShownInBrowse,
                        )
                    }
                }
                item(key = "uninstall") {
                    GroupedSection(modifier = Modifier.padding(top = 16.dp)) {
                        GroupedRow(
                            title = stringResource(MR.strings.action_remove),
                            titleColor = IosColors.Red,
                            chevron = false,
                            onClick = { confirmRemove = true },
                        )
                    }
                }
            }
        }
        if (confirmRemove) {
            AlertDialog(
                isDestructive = true,
                onDismissRequest = { confirmRemove = false },
                title = { Text(stringResource(MR.strings.novels_uninstall_title, state.name)) },
                text = { Text(stringResource(MR.strings.novels_uninstall_text)) },
                confirmButton = {
                    TextButton(onClick = {
                        confirmRemove = false
                        viewModel.uninstall()
                    }) { Text(stringResource(MR.strings.action_remove)) }
                },
                dismissButton = {
                    TextButton(onClick = { confirmRemove = false }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
        LaunchedEffect(state.removed) { if (state.removed) navigator.pop() }
    }
}

@Composable
private fun SettingRow(
    definition: NovelSettingDefinition,
    value: JsonElement?,
    onSet: (String, JsonElement) -> Unit,
) {
    when (definition.kind) {
        NovelSettingDefinition.Kind.SWITCH -> GroupedSwitchRow(
            title = definition.label,
            checked = NovelPluginSettings.flag(value),
            onCheckedChange = { onSet(definition.key, JsonPrimitive(it)) },
        )
        NovelSettingDefinition.Kind.SELECT -> {
            var open by remember { mutableStateOf(false) }
            val current = NovelPluginSettings.text(value)
            Box {
                GroupedRow(
                    title = definition.label,
                    value = definition.options.firstOrNull { it.value == current }?.label ?: current,
                    chevron = true,
                    onClick = { open = true },
                )
                YorinDropdownMenu(
                    expanded = open,
                    onDismissRequest = { open = false },
                    modifier = Modifier.tvFocusOnEnter(open),
                ) {
                    definition.options.forEach { option ->
                        YorinDropdownMenuItem(
                            label = option.label,
                            onClick = {
                                open = false
                                onSet(definition.key, JsonPrimitive(option.value))
                            },
                        )
                    }
                }
            }
        }
        NovelSettingDefinition.Kind.CHECKBOX_GROUP -> {
            val current = NovelPluginSettings.list(value)
            GroupedRow(title = definition.label, chevron = false)
            definition.options.forEach { option ->
                GroupedDivider()
                GroupedRow(
                    title = option.label,
                    chevron = false,
                    trailing = {
                        if (option.value in current) Icon(MaterialSymbols.Rounded.Check, null, tint = novelAccentText())
                    },
                    onClick = {
                        val next = if (option.value in current) current - option.value else current + option.value
                        onSet(definition.key, JsonArray(next.map(::JsonPrimitive)))
                    },
                )
            }
        }
        NovelSettingDefinition.Kind.TEXT -> TextSettingRow(definition, NovelPluginSettings.text(value), onSet)
    }
}

/** Saved when the keyboard's Done is pressed or the field loses focus. */
@Composable
private fun TextSettingRow(
    definition: NovelSettingDefinition,
    saved: String,
    onSet: (String, JsonElement) -> Unit,
) {
    var text by remember(saved) { mutableStateOf(saved) }
    val commit = { if (text != saved) onSet(definition.key, JsonPrimitive(text)) }
    GroupedRow(
        title = definition.label,
        chevron = false,
        trailing = {
            BasicTextField(
                value = text,
                onValueChange = { text = it },
                singleLine = true,
                textStyle = LocalTextStyle.current.copy(
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    textAlign = TextAlign.End,
                ),
                cursorBrush = SolidColor(MaterialTheme.colorScheme.primary),
                keyboardOptions = KeyboardOptions(imeAction = ImeAction.Done),
                keyboardActions = KeyboardActions(onDone = { commit() }),
                modifier = Modifier
                    .padding(start = 12.dp)
                    .widthIn(min = 96.dp, max = 220.dp)
                    .onFocusChanged { if (!it.isFocused) commit() },
                decorationBox = { inner -> Box(contentAlignment = Alignment.CenterEnd) { inner() } },
            )
        },
    )
}

/** The source's monogram tile with its name, the version and site, and Browse and, when there is one, Update. */
@Composable
private fun SourceHeader(
    name: String,
    facts: List<String>,
    update: String?,
    onBrowse: () -> Unit,
    onUpdate: () -> Unit,
) {
    Column(Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 12.dp)) {
        Row(
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(14.dp),
        ) {
            Box(
                Modifier.size(56.dp).clip(RoundedCornerShape(14.dp)).background(novelAccentText().copy(alpha = 0.16f)),
                contentAlignment = Alignment.Center,
            ) {
                Text(
                    name.take(1).uppercase(),
                    style = MaterialTheme.typography.titleLarge,
                    color = novelAccentText(),
                )
            }
            Column {
                Text(name, style = MaterialTheme.typography.titleMedium, maxLines = 1)
                Text(
                    facts.filter { it.isNotBlank() }.joinToString(" · "),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 1,
                )
            }
        }
        Row(Modifier.padding(top = 12.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            FilledTonalButton(onClick = onBrowse, modifier = Modifier.heightIn(min = 48.dp)) {
                Text(stringResource(MR.strings.browse))
            }
            if (update != null) {
                Button(onClick = onUpdate, modifier = Modifier.heightIn(min = 48.dp)) {
                    Text(stringResource(MR.strings.novels_update_to, update))
                }
            }
        }
    }
}
