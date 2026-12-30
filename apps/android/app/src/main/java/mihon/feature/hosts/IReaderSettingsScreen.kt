package mihon.feature.hosts

import android.content.SharedPreferences
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonPrimitive
import mihon.app.di.appGraph
import mihon.feature.media.runtime.MediaSettingDef
import mihon.feature.media.ui.extensions.SettingDialog
import mihon.feature.media.ui.extensions.SettingRow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection

/**
 * What an installed IReader extension has saved in its preference store, as the shared setting rows. IReader sources
 * declare no settings, so the rows are the keys the extension has stored so far (a login, a mirror, a toggle).
 */
class IReaderSettingsScreen(private val pluginId: String) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val graph = LocalContext.current.appGraph
        val entry = remember { graph.hostedNovelSources.entry(pluginId.substringAfter('.').toLongOrNull() ?: 0L) }
        val stores = remember { entry?.let { graph.ireaderManager.preferences(it.key) }.orEmpty() }
        var version by remember { mutableIntStateOf(0) }
        var editing by remember { mutableStateOf<Pair<SharedPreferences, MediaSettingDef>?>(null) }
        val rows =
            remember(version) { stores.values.flatMap { prefs -> IReaderSettings.defs(prefs).map { prefs to it } } }
        Scaffold(
            topBar = { AppBar(title = entry?.plugin?.description?.name.orEmpty(), navigateUp = navigator::pop) },
        ) { padding ->
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 24.dp)) {
                item {
                    if (rows.isEmpty()) {
                        Text(stringResource(MR.strings.ireader_settings_empty), Modifier.padding(16.dp))
                    } else {
                        GroupedSection(header = stringResource(MR.strings.action_settings)) {
                            rows.forEachIndexed { index, (prefs, def) ->
                                if (index > 0) GroupedDivider()
                                SettingRow(def, IReaderSettings.value(prefs, def.key), onToggle = {
                                    IReaderSettings.write(prefs, def.key, JsonPrimitive(it))
                                    version++
                                }) { editing = prefs to def }
                            }
                        }
                    }
                }
            }
        }
        editing?.let { (prefs, def) ->
            SettingDialog(
                def = def,
                current = IReaderSettings.value(prefs, def.key),
                onDismissRequest = { editing = null },
                onConfirm = {
                    IReaderSettings.write(prefs, def.key, it)
                    version++
                    editing = null
                },
            )
        }
    }
}

/** The stored preferences of an IReader source as setting rows, and writing a row back in its stored type. */
object IReaderSettings {

    fun defs(prefs: SharedPreferences): List<MediaSettingDef> = prefs.all.entries.sortedBy { it.key }.map { (key, v) ->
        MediaSettingDef(
            key = key,
            label = key,
            type = when (v) {
                is Boolean -> "bool"
                is Int, is Long, is Float -> "number"
                else -> "text"
            },
            default = JsonPrimitive(""),
            options = emptyList(),
        )
    }

    fun value(prefs: SharedPreferences, key: String): JsonElement = when (val v = prefs.all[key]) {
        is Boolean -> JsonPrimitive(v)
        is Int -> JsonPrimitive(v)
        is Long -> JsonPrimitive(v)
        is Float -> JsonPrimitive(v)
        null -> JsonPrimitive("")
        else -> JsonPrimitive(v.toString())
    }

    /** [value] null clears the key; a number keeps the type the extension stored. */
    fun write(prefs: SharedPreferences, key: String, value: JsonElement?) {
        val editor = prefs.edit()
        val text = (value as? JsonPrimitive)?.content
        when {
            text == null -> editor.remove(key)
            prefs.all[key] is Boolean -> editor.putBoolean(key, text.toBoolean())
            prefs.all[key] is Int -> text.toDoubleOrNull()?.let { editor.putInt(key, it.toInt()) }
            prefs.all[key] is Long -> text.toDoubleOrNull()?.let { editor.putLong(key, it.toLong()) }
            prefs.all[key] is Float -> text.toFloatOrNull()?.let { editor.putFloat(key, it) }
            else -> editor.putString(key, text)
        }
        editor.apply()
    }
}
