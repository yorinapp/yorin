package mihon.feature.media.hayase

import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.coroutines.launch
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import mihon.app.di.appGraph
import mihon.feature.media.runtime.MediaSettingDef
import mihon.feature.media.ui.extensions.SettingDialog
import mihon.feature.media.ui.extensions.SettingRow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection

/** An installed Hayase extension: its option rows, whose values the extension reads as its settings. */
class HayaseSourceScreen(private val sourceId: String) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val scope = rememberCoroutineScope()
        val installed by LocalContext.current.appGraph.hayaseSourceManager.installed.collectAsState()
        val source = installed.orEmpty().firstOrNull { it.sourceId == sourceId }
        var values by remember(source) { mutableStateOf(source?.settingValues().orEmpty()) }
        var editing by remember { mutableStateOf<MediaSettingDef?>(null) }
        val set: (String, JsonElement?) -> Unit = { key, value ->
            scope.launch {
                source?.setSetting(key, value)
                values = source?.settingValues().orEmpty()
            }
        }
        Scaffold(topBar = { AppBar(title = source?.name ?: "", navigateUp = navigator::pop) }) { padding ->
            if (source == null) return@Scaffold
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 24.dp)) {
                item {
                    GroupedSection(header = stringResource(MR.strings.action_settings)) {
                        source.definitions.forEachIndexed { index, def ->
                            if (index > 0) GroupedDivider()
                            if (HayaseSettings.isSupported(def)) {
                                SettingRow(def, values[def.key] ?: def.default, onToggle = {
                                    set(def.key, JsonPrimitive(it))
                                }) { editing = def }
                            } else {
                                GroupedRow(
                                    title = def.label,
                                    value = stringResource(MR.strings.src_hayase_setting_unsupported),
                                    chevron = false,
                                )
                            }
                        }
                    }
                }
            }
        }
        editing?.let { def ->
            SettingDialog(
                def = def,
                current = values[def.key] ?: def.default,
                onDismissRequest = { editing = null },
                onConfirm = {
                    set(def.key, it)
                    editing = null
                },
            )
        }
    }
}
