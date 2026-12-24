package eu.kanade.presentation.more.settings.screen

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.widthIn
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.KeyboardOptions
import androidx.compose.material3.AlertDialog
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.Icon
import androidx.compose.material3.LinearProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.Slider
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateListOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.KeyboardType
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.core.screen.Screen
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.translation.TranslationLanguageNames
import mihon.feature.translation.TranslationService
import mihon.feature.translation.ui.LetteringOptions
import mihon.feature.translation.ui.LetteringPreview
import mihon.feature.translation.ui.RowDivider
import mihon.feature.translation.ui.Segmented
import mihon.feature.translation.ui.SwitchRow
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.simpleicons.Claude
import mihon.icons.simpleicons.Deepl
import mihon.icons.simpleicons.Deepseek
import mihon.icons.simpleicons.GoogleGemini
import mihon.icons.simpleicons.LmStudio
import mihon.icons.simpleicons.Ollama
import mihon.icons.simpleicons.OpenRouter
import mihon.icons.simpleicons.SimpleIcons
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState
import yorin.core.translation.DeviceModel
import yorin.core.translation.DeviceModelFailure
import yorin.core.translation.DeviceModelState
import yorin.core.translation.DeviceModels
import yorin.core.translation.TranslationProvider
import yorin.core.translation.TranslationProviders

/** Settings › Translation › Manga & comics. */
object SettingsTranslationMangaScreen : Screen {
    @Composable
    override fun Content() {
        val prefs = LocalContext.current.appGraph.translationService.prefs
        val ocr by prefs.mangaOcr.collectAsState()
        val confidence by prefs.mangaMinConfidence.collectAsState()
        val blur by prefs.mangaBlur.collectAsState()
        val showOriginal by prefs.mangaShowOriginal.collectAsState()
        val ahead by prefs.mangaAhead.collectAsState()
        TranslationPage(stringResource(MR.strings.translation_manga)) {
            item { LetteringPreview(prefs, Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) }
            item { LetteringOptions(prefs) }
            item {
                GroupedSection(Modifier.padding(top = 8.dp), header = stringResource(MR.strings.translation_reading)) {
                    GroupedRow(
                        title = stringResource(MR.strings.translation_accuracy),
                        chevron = false,
                        trailing = {
                            Segmented(
                                listOf(
                                    "accurate" to stringResource(MR.strings.translation_accuracy_best),
                                    "fast" to stringResource(MR.strings.translation_accuracy_faster),
                                ),
                                ocr,
                                Modifier.widthIn(max = 180.dp),
                            ) { prefs.mangaOcr.set(it) }
                        },
                    )
                    RowDivider()
                    SwitchRow(
                        stringResource(MR.strings.translation_skip_unsure),
                        confidence > 0f,
                        stringResource(MR.strings.translation_skip_unsure_sub),
                    ) { prefs.mangaMinConfidence.set(if (it) 0.5f else 0f) }
                    RowDivider()
                    SwitchRow(stringResource(MR.strings.translation_manga_blur), blur) { prefs.mangaBlur.set(it) }
                    RowDivider()
                    SwitchRow(stringResource(MR.strings.translation_manga_original), showOriginal) {
                        prefs.mangaShowOriginal.set(it)
                    }
                    RowDivider()
                    Column(Modifier.padding(horizontal = 16.dp, vertical = 8.dp)) {
                        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
                            Text(
                                stringResource(MR.strings.translation_manga_ahead),
                                style = MaterialTheme.typography.bodyLarge,
                            )
                            Text(
                                ahead.toString(),
                                style = MaterialTheme.typography.bodyLarge,
                                color = MaterialTheme.colorScheme.onSurfaceVariant,
                            )
                        }
                        Slider(
                            value = ahead.toFloat(),
                            onValueChange = { prefs.mangaAhead.set(it.toInt()) },
                            valueRange = 0f..5f,
                            steps = 4,
                        )
                    }
                }
            }
        }
    }
}

private val providerColors = mapOf(
    "anthropic" to IosColors.Orange,
    "gemini" to IosColors.Blue,
    "openai" to IosColors.Green,
    "deepl" to IosColors.Indigo,
    "groq" to IosColors.Red,
    "openrouter" to IosColors.Purple,
    "deepseek" to IosColors.Cyan,
    "ollama" to IosColors.DarkGray,
    "lmstudio" to IosColors.Teal,
)

@Composable
private fun providerDescription(p: TranslationProvider) = when (p.id) {
    "openai" -> stringResource(MR.strings.translation_key_desc_openai)
    "anthropic" -> stringResource(MR.strings.translation_key_desc_anthropic)
    "gemini" -> stringResource(MR.strings.translation_key_desc_gemini)
    "deepl" -> stringResource(MR.strings.translation_key_desc_deepl)
    "groq" -> stringResource(MR.strings.translation_key_desc_groq)
    "openrouter" -> stringResource(MR.strings.translation_key_desc_openrouter)
    "deepseek" -> stringResource(MR.strings.translation_key_desc_deepseek)
    "ollama" -> stringResource(MR.strings.translation_key_desc_ollama)
    "lmstudio" -> stringResource(MR.strings.translation_key_desc_lmstudio)
    else -> stringResource(MR.strings.translation_key_desc_custom)
}

/** The provider's logo (Simple Icons, CC0) and its colour; null where Simple Icons has none (a monogram is drawn). */
private fun providerLogo(id: String): Pair<ImageVector, Color?>? = when (id) {
    "anthropic" -> SimpleIcons.Claude to Color(0xFFD97757)
    "gemini" -> SimpleIcons.GoogleGemini to Color(0xFF8E75B2)
    // Black or near-black brands use the label colour so they stay visible in dark mode.
    "deepl" -> SimpleIcons.Deepl to null
    "openrouter" -> SimpleIcons.OpenRouter to Color(0xFF94A3B8)
    "deepseek" -> SimpleIcons.Deepseek to Color(0xFF5786FE)
    "ollama" -> SimpleIcons.Ollama to null
    "lmstudio" -> SimpleIcons.LmStudio to null
    else -> null
}

@Composable
private fun Monogram(p: TranslationProvider) {
    val logo = providerLogo(p.id)
    if (logo != null) {
        val tint = logo.second ?: MaterialTheme.colorScheme.onSurface
        Box(
            Modifier
                .size(30.dp)
                .clip(RoundedCornerShape(8.dp))
                .background(tint.copy(alpha = 0.14f)),
            contentAlignment = Alignment.Center,
        ) {
            Icon(logo.first, contentDescription = null, modifier = Modifier.size(18.dp), tint = tint)
        }
        return
    }
    Box(
        Modifier
            .size(30.dp)
            .clip(RoundedCornerShape(8.dp))
            .background(providerColors[p.id] ?: IosColors.Gray),
        contentAlignment = Alignment.Center,
    ) {
        Text(
            p.name.first().uppercase(),
            color = Color.White,
            fontWeight = FontWeight.Bold,
            style = MaterialTheme.typography.labelLarge,
        )
    }
}

/** Settings › Translation › My AI keys: the added ones first, then the providers to add. */
object SettingsTranslationKeysScreen : Screen {
    @Composable
    override fun Content() {
        val service = LocalContext.current.appGraph.translationService
        var version by remember { mutableIntStateOf(0) }
        var editing by remember { mutableStateOf<TranslationProvider?>(null) }
        val providers = TranslationProviders.all.filter { it.mode == "key" }
        val added = remember(version) { providers.filter { service.keys.last4(it.id) != null } }
        val rest = providers - added.toSet()
        TranslationPage(stringResource(MR.strings.translation_keys_title)) {
            item {
                Text(
                    stringResource(MR.strings.translation_keys_intro),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                )
            }
            if (added.isNotEmpty()) {
                item {
                    GroupedSection(header = stringResource(MR.strings.translation_keys_added)) {
                        added.forEachIndexed { i, p ->
                            if (i > 0) RowDivider()
                            GroupedRow(
                                title = p.name,
                                subtitle = p.defaultModel.ifEmpty { providerDescription(p) },
                                leading = { Monogram(p) },
                                chevron = false,
                                trailing = {
                                    Row(verticalAlignment = Alignment.CenterVertically) {
                                        Icon(
                                            MaterialSymbols.Rounded.Check,
                                            null,
                                            Modifier.size(16.dp),
                                            tint = IosColors.Green,
                                        )
                                        Text(
                                            stringResource(MR.strings.translation_key_added_mark),
                                            color = IosColors.Green,
                                            fontWeight = FontWeight.SemiBold,
                                            modifier = Modifier.padding(start = 4.dp),
                                        )
                                    }
                                },
                                onClick = { editing = p },
                            )
                        }
                    }
                }
            }
            item {
                GroupedSection(
                    Modifier.padding(top = 8.dp),
                    header = stringResource(MR.strings.translation_keys_add_section),
                ) {
                    rest.forEachIndexed { i, p ->
                        if (i > 0) RowDivider()
                        GroupedRow(
                            title = p.name,
                            subtitle = providerDescription(p),
                            leading = { Monogram(p) },
                            chevron = false,
                            trailing = {
                                Text(
                                    stringResource(MR.strings.translation_key_add_button),
                                    color = MaterialTheme.colorScheme.primary,
                                    fontWeight = FontWeight.SemiBold,
                                    modifier = Modifier
                                        .clip(CircleShape)
                                        .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
                                        .padding(horizontal = 14.dp, vertical = 6.dp),
                                )
                            },
                            onClick = { editing = p },
                        )
                    }
                }
                GroupedSectionFooter(stringResource(MR.strings.translation_keys_footer))
            }
        }
        editing?.let { p ->
            KeyEditor(service, p, onDone = {
                version++
                editing = null
            })
        }
    }

    @Composable
    private fun KeyEditor(service: TranslationService, p: TranslationProvider, onDone: () -> Unit) {
        val prefs = service.prefs
        var text by remember { mutableStateOf("") }
        var picking by remember { mutableStateOf(false) }
        val model by prefs.model.collectAsState()
        val last4 = service.keys.last4(p.id)
        AlertDialog(
            onDismissRequest = onDone,
            title = { Text(p.name) },
            text = {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    if (p.key != "none") {
                        OutlinedTextField(
                            value = text,
                            onValueChange = { text = it },
                            label = {
                                Text(
                                    if (last4 != null) {
                                        stringResource(MR.strings.translation_key_set, last4)
                                    } else {
                                        stringResource(MR.strings.translation_api_key)
                                    },
                                )
                            },
                            singleLine = true,
                            visualTransformation = PasswordVisualTransformation(),
                            keyboardOptions = KeyboardOptions(keyboardType = KeyboardType.Password),
                        )
                    }
                    if (p.baseUrlEditable) {
                        var url by remember { mutableStateOf(prefs.baseUrl.get()) }
                        OutlinedTextField(
                            value = url,
                            onValueChange = {
                                url = it
                                prefs.baseUrl.set(it)
                            },
                            label = { Text(stringResource(MR.strings.translation_base_url)) },
                            singleLine = true,
                        )
                    }
                    TextButton(onClick = {
                        prefs.provider.set(p.id)
                        picking = true
                    }) {
                        Text(stringResource(MR.strings.translation_model) + ": " + model.ifEmpty { p.defaultModel })
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    if (text.isNotBlank()) service.keys.put(p.id, text)
                    prefs.provider.set(p.id)
                    onDone()
                }) { Text(stringResource(MR.strings.action_save)) }
            },
            dismissButton = {
                if (last4 != null) {
                    TextButton(onClick = {
                        service.keys.remove(p.id)
                        onDone()
                    }) { Text(stringResource(MR.strings.translation_key_remove), color = IosColors.Red) }
                } else {
                    TextButton(onClick = onDone) { Text(stringResource(MR.strings.action_cancel)) }
                }
            },
        )
        if (picking) {
            ModelPicker(service, p, model, onDismiss = { picking = false })
        }
    }

    @Composable
    private fun ModelPicker(
        service: TranslationService,
        p: TranslationProvider,
        current: String,
        onDismiss: () -> Unit,
    ) {
        var typed by remember { mutableStateOf(current) }
        var models by remember { mutableStateOf<List<String>?>(null) }
        LaunchedEffect(p.id) {
            models = service.engine.models(service.config(mode = "key"))
        }
        AlertDialog(
            onDismissRequest = onDismiss,
            title = { Text(stringResource(MR.strings.translation_model_pick)) },
            text = {
                Column {
                    OutlinedTextField(
                        value = typed,
                        onValueChange = { typed = it },
                        singleLine = true,
                        placeholder = { Text(p.defaultModel) },
                    )
                    val list = models
                    Text(
                        when {
                            list == null -> stringResource(MR.strings.translation_models_loading)
                            list.isEmpty() -> stringResource(MR.strings.translation_models_none)
                            else -> ""
                        },
                    )
                    LazyColumn(Modifier.heightIn(max = 280.dp)) {
                        items(list.orEmpty().filter { typed.isEmpty() || it.contains(typed, true) }) { m ->
                            Text(m, Modifier.fillMaxWidth().clickable { typed = m }.padding(vertical = 8.dp))
                            HorizontalDivider()
                        }
                    }
                }
            },
            confirmButton = {
                TextButton(onClick = {
                    service.prefs.model.set(typed.trim())
                    onDismiss()
                }) { Text(stringResource(MR.strings.action_save)) }
            },
            dismissButton = { TextButton(onClick = onDismiss) { Text(stringResource(MR.strings.action_cancel)) } },
        )
    }
}

/** Settings › Translation › On device: the AI models (llama.cpp) and the ML Kit language packs. */
object SettingsTranslationOnDeviceScreen : Screen {
    @Composable
    override fun Content() {
        val service = LocalContext.current.appGraph.translationService
        val scope = rememberCoroutineScope()
        var downloaded by remember { mutableStateOf<Set<String>>(emptySet()) }
        val working = remember { mutableStateListOf<String>() }
        var failed by remember { mutableStateOf(false) }
        var delete by remember { mutableStateOf<String?>(null) }
        val context = LocalContext.current
        LaunchedEffect(working.size) {
            downloaded = runCatching { service.device.downloaded().toSet() }.getOrDefault(emptySet())
        }
        val all = remember { service.device.available().sortedBy { TranslationLanguageNames.name(it) } }
        val size = android.text.format.Formatter.formatFileSize(context, SettingsTranslationScreen.DEVICE_MODEL_BYTES)
        TranslationPage(stringResource(MR.strings.translation_ondevice_title)) {
            item {
                Text(
                    stringResource(MR.strings.translation_ondevice_intro),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    modifier = Modifier.padding(horizontal = 20.dp, vertical = 8.dp),
                )
            }
            item { ModelsSection(service) }
            item {
                GroupedSection(header = stringResource(MR.strings.translation_ondevice_section)) {
                    val sorted = all.sortedByDescending { it in downloaded }
                    sorted.forEachIndexed { i, tag ->
                        if (i > 0) RowDivider()
                        val on = tag in downloaded
                        GroupedRow(
                            title = TranslationLanguageNames.name(tag),
                            subtitle = if (on) {
                                stringResource(
                                    MR.strings.translation_ondevice_downloaded,
                                    size,
                                )
                            } else {
                                size
                            },
                            leading = {
                                Box(
                                    Modifier.size(
                                        30.dp,
                                    ).clip(CircleShape).background(MaterialTheme.colorScheme.surfaceVariant),
                                    contentAlignment = Alignment.Center,
                                ) {
                                    Text(
                                        tag.uppercase().take(2),
                                        style = MaterialTheme.typography.labelSmall,
                                        fontWeight = FontWeight.Bold,
                                    )
                                }
                            },
                            chevron = false,
                            trailing = {
                                when {
                                    tag in working -> CircularProgressIndicator(
                                        Modifier.size(22.dp),
                                        strokeWidth = 2.dp,
                                    )
                                    on -> Icon(MaterialSymbols.Rounded.Check, null, tint = IosColors.Green)
                                    else -> Text(
                                        stringResource(MR.strings.translation_ondevice_download),
                                        color = MaterialTheme.colorScheme.primary,
                                        fontWeight = FontWeight.SemiBold,
                                        modifier = Modifier
                                            .clip(CircleShape)
                                            .background(MaterialTheme.colorScheme.primary.copy(alpha = 0.14f))
                                            .padding(horizontal = 14.dp, vertical = 6.dp),
                                    )
                                }
                            },
                            onClick = {
                                when {
                                    tag in working -> Unit
                                    on -> delete = tag
                                    else -> {
                                        working += tag
                                        failed = false
                                        scope.launch {
                                            runCatching { service.device.download(tag) }.onFailure { failed = true }
                                            working -= tag
                                        }
                                    }
                                }
                            },
                        )
                    }
                }
                GroupedSectionFooter(
                    if (failed) {
                        stringResource(
                            MR.strings.translation_ondevice_failed,
                        )
                    } else {
                        stringResource(MR.strings.translation_ondevice_footer)
                    },
                )
            }
        }
        delete?.let { tag ->
            AlertDialog(
                onDismissRequest = { delete = null },
                title = { Text(TranslationLanguageNames.name(tag)) },
                confirmButton = {
                    TextButton(onClick = {
                        delete = null
                        scope.launch {
                            runCatching { service.device.delete(tag) }
                            downloaded = runCatching { service.device.downloaded().toSet() }.getOrDefault(emptySet())
                        }
                    }) { Text(stringResource(MR.strings.action_delete), color = IosColors.Red) }
                },
                dismissButton = {
                    TextButton(onClick = { delete = null }) { Text(stringResource(MR.strings.action_cancel)) }
                },
            )
        }
    }
}

private fun formatBytes(context: android.content.Context, bytes: Long) =
    android.text.format.Formatter.formatFileSize(context, bytes)

private fun onMobileData(context: android.content.Context): Boolean {
    val cm = context.getSystemService(android.content.Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
    return cm.isActiveNetworkMetered
}

/** "AI model: best quality offline": one row per catalogue model with its download state. */
@Composable
private fun ModelsSection(service: TranslationService) {
    val context = LocalContext.current
    val manager = service.models
    val states by manager.states.collectAsState()
    val mode by service.prefs.mode.collectAsState()
    val chosen by service.prefs.deviceModel.collectAsState()
    var confirmCellular by remember { mutableStateOf<DeviceModel?>(null) }
    var manage by remember { mutableStateOf<DeviceModel?>(null) }
    GroupedSection(header = stringResource(MR.strings.translation_models_section)) {
        DeviceModels.all.forEachIndexed { i, m ->
            if (i > 0) RowDivider()
            val state = states[m.id] ?: DeviceModelState.Absent
            val supported = manager.supported(m) && manager.runtimeAvailable
            val inUse = mode == "device" && chosen == m.id && state is DeviceModelState.Ready
            val size = formatBytes(context, m.bytes)
            val failure = (state as? DeviceModelState.Failed)?.kind
            GroupedRow(
                title = m.name,
                subtitle = when {
                    !supported -> if (manager.runtimeAvailable) {
                        stringResource(MR.strings.translation_models_unsupported, m.minMemoryGB)
                    } else {
                        stringResource(MR.strings.translation_models_unavailable)
                    }
                    failure != null -> stringResource(
                        when (failure) {
                            DeviceModelFailure.Kind.DISK -> MR.strings.translation_model_failed_disk
                            DeviceModelFailure.Kind.CHECKSUM, DeviceModelFailure.Kind.SIZE ->
                                MR.strings.translation_model_failed_checksum
                            else -> MR.strings.translation_model_failed_network
                        },
                    )
                    else -> stringResource(MR.strings.translation_model_blurb_size, m.blurb, size)
                },
                subtitleColor = if (failure != null) IosColors.Red else MaterialTheme.colorScheme.onSurfaceVariant,
                leading = {
                    Box(
                        Modifier
                            .size(30.dp)
                            .clip(RoundedCornerShape(8.dp))
                            .background(if (m.id.startsWith("gemma")) IosColors.Blue else IosColors.Purple),
                        contentAlignment = Alignment.Center,
                    ) {
                        Text(
                            m.name.first().toString(),
                            color = Color.White,
                            fontWeight = FontWeight.Bold,
                            style = MaterialTheme.typography.labelLarge,
                        )
                    }
                },
                chevron = false,
                trailing = {
                    when {
                        !supported -> Unit
                        state is DeviceModelState.Downloading -> PillButton(
                            stringResource(MR.strings.translation_model_cancel),
                            filled = false,
                        ) { manager.cancel(m) }
                        state is DeviceModelState.Ready && inUse -> Row(
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            Icon(MaterialSymbols.Rounded.Check, null, Modifier.size(16.dp), tint = IosColors.Green)
                            Text(
                                stringResource(MR.strings.translation_model_in_use),
                                color = IosColors.Green,
                                fontWeight = FontWeight.SemiBold,
                                modifier = Modifier.padding(start = 4.dp),
                            )
                        }
                        state is DeviceModelState.Ready -> PillButton(
                            stringResource(MR.strings.translation_model_use),
                        ) {
                            manager.use(m)
                        }
                        failure != null -> PillButton(stringResource(MR.strings.translation_model_retry)) {
                            manager.start(m)
                        }
                        else -> PillButton(stringResource(MR.strings.translation_ondevice_download)) {
                            if (onMobileData(context)) confirmCellular = m else manager.start(m)
                        }
                    }
                },
                onClick = if (state is DeviceModelState.Ready) ({ manage = m }) else null,
            )
            (state as? DeviceModelState.Downloading)?.let { d ->
                Column(Modifier.padding(start = 60.dp, end = 16.dp, bottom = 10.dp)) {
                    LinearProgressIndicator(
                        progress = { (d.done.toFloat() / d.total.coerceAtLeast(1)).coerceIn(0f, 1f) },
                        modifier = Modifier.fillMaxWidth().clip(CircleShape),
                    )
                    Text(
                        stringResource(
                            MR.strings.translation_model_progress,
                            formatBytes(context, d.done),
                            formatBytes(context, d.total),
                        ),
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(top = 4.dp),
                    )
                }
            }
        }
    }
    GroupedSectionFooter(stringResource(MR.strings.translation_models_footer))
    confirmCellular?.let { m ->
        AlertDialog(
            onDismissRequest = { confirmCellular = null },
            title = { Text(stringResource(MR.strings.translation_model_cellular_title)) },
            text = {
                Text(
                    stringResource(
                        MR.strings.translation_model_cellular_message,
                        m.name,
                        formatBytes(context, m.bytes),
                    ),
                )
            },
            confirmButton = {
                TextButton(onClick = {
                    confirmCellular = null
                    manager.start(m)
                }) { Text(stringResource(MR.strings.translation_model_cellular_confirm)) }
            },
            dismissButton = {
                TextButton(onClick = { confirmCellular = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
    manage?.let { m ->
        AlertDialog(
            onDismissRequest = { manage = null },
            title = { Text(stringResource(MR.strings.translation_model_delete_title, m.name)) },
            text = { Text(stringResource(MR.strings.translation_model_delete_message, formatBytes(context, m.bytes))) },
            confirmButton = {
                TextButton(onClick = {
                    manage = null
                    manager.delete(m)
                }) { Text(stringResource(MR.strings.action_delete), color = IosColors.Red) }
            },
            dismissButton = {
                TextButton(onClick = { manage = null }) { Text(stringResource(MR.strings.action_cancel)) }
            },
        )
    }
}

@Composable
private fun PillButton(text: String, filled: Boolean = true, onClick: () -> Unit) {
    Text(
        text,
        color = MaterialTheme.colorScheme.primary,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primary.copy(alpha = if (filled) 0.14f else 0f))
            .clickable(onClick = onClick)
            .padding(horizontal = 14.dp, vertical = 6.dp),
    )
}
