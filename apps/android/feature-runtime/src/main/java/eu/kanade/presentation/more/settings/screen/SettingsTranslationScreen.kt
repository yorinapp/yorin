package eu.kanade.presentation.more.settings.screen

import android.text.format.Formatter
import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.more.settings.Preference
import eu.kanade.presentation.util.LocalBackPress
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.launch
import kotlinx.coroutines.withContext
import mihon.app.di.appGraph
import mihon.feature.translation.TranslationLanguageNames
import mihon.feature.translation.ui.ChoiceDialog
import mihon.feature.translation.ui.Segmented
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Book
import mihon.icons.materialsymbols.rounded.Download
import mihon.icons.materialsymbols.rounded.Image
import mihon.icons.materialsymbols.rounded.Lock
import mihon.icons.materialsymbols.rounded.Subtitles
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.util.collectAsState
import yorin.core.translation.TranslationLanguages
import yorin.core.translation.TranslationProviders

/** A settings page of grouped cards under an app bar titled [title]. */
@Composable
fun TranslationPage(title: String, content: LazyListScope.() -> Unit) {
    val back = LocalBackPress.current
    Scaffold(
        topBar = { AppBar(title = title, navigateUp = back?.let { it::invoke }, scrollBehavior = it) },
        content = { padding ->
            LazyColumn(contentPadding = padding) {
                content()
                item { Box(Modifier.padding(bottom = 24.dp)) }
            }
        },
    )
}

/**
 * Settings › Translation: the language and engine on top, then a page for each kind of content, the engines, and
 * the cache. The pages with real options of their own are [SettingsTranslationMangaScreen] and friends.
 */
object SettingsTranslationScreen : SearchableSettings {
    @Composable
    override fun getTitleRes() = MR.strings.translation_title

    /** What the settings search finds; the page itself is [Content]. */
    @Composable
    override fun getPreferences(): List<Preference> {
        val service = LocalContext.current.appGraph.translationService
        return listOf(
            SettingsTranslationSubtitlesScreen.group(service),
            SettingsTranslationBooksScreen.group(service),
        )
    }

    @Composable
    override fun Content() {
        val service = LocalContext.current.appGraph.translationService
        val prefs = service.prefs
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val scope = rememberCoroutineScope()
        val target by prefs.target.collectAsState()
        val mode by prefs.mode.collectAsState()
        val provider by prefs.provider.collectAsState()
        val booksShow by prefs.booksShow.collectAsState()
        var picking by remember { mutableStateOf(false) }
        var downloaded by remember { mutableStateOf(0) }
        var cache by remember { mutableLongStateOf(0L) }
        LaunchedEffect(cache) { if (cache >= 0) cache = withContext(Dispatchers.IO) { service.cache.sizeBytes() } }
        LaunchedEffect(Unit) {
            downloaded = runCatching { service.device.downloaded().size }.getOrDefault(0)
        }
        val modelStates by service.models.states.collectAsState()
        val models = remember(modelStates) { service.models.downloaded() }
        val keysAdded = TranslationProviders.all.count { it.mode == "key" && service.keys.last4(it.id) != null }
        val appTarget = prefs.effectiveTarget()
        TranslationPage(stringResource(MR.strings.translation_title)) {
            item {
                Column(
                    Modifier
                        .padding(horizontal = 16.dp, vertical = 8.dp)
                        .fillMaxWidth()
                        .clip(RoundedCornerShape(20.dp))
                        .background(MaterialTheme.colorScheme.surfaceContainerLow)
                        .padding(bottom = 14.dp),
                ) {
                    GroupedRow(
                        title = stringResource(MR.strings.translation_target),
                        value = TranslationLanguageNames.name(target.ifEmpty { appTarget }),
                        onClick = { picking = true },
                    )
                    Segmented(
                        listOf(
                            "online" to stringResource(MR.strings.translation_online),
                            "device" to stringResource(MR.strings.translation_device),
                            "key" to stringResource(MR.strings.translation_key),
                        ),
                        mode,
                        Modifier.padding(horizontal = 16.dp),
                    ) { prefs.mode.set(it) }
                    Text(
                        when (mode) {
                            "online" -> stringResource(MR.strings.translation_engine_online)
                            "device" -> stringResource(MR.strings.translation_device_note)
                            else -> stringResource(
                                MR.strings.translation_key_note,
                                TranslationProviders.provider(provider)?.name.orEmpty(),
                            )
                        },
                        style = MaterialTheme.typography.bodySmall,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(start = 16.dp, end = 16.dp, top = 10.dp),
                    )
                }
            }
            item {
                GroupedSection(header = stringResource(MR.strings.translation_what)) {
                    GroupedRow(
                        title = stringResource(MR.strings.translation_subtitles),
                        subtitle = stringResource(MR.strings.translation_subtitles_sub),
                        icon = MaterialSymbols.Rounded.Subtitles,
                        iconColor = IosColors.Orange,
                        onClick = { navigator.push(SettingsTranslationSubtitlesScreen) },
                    )
                    RowDivider()
                    GroupedRow(
                        title = stringResource(MR.strings.translation_books),
                        subtitle = stringResource(MR.strings.translation_books_sub),
                        icon = MaterialSymbols.Rounded.Book,
                        iconColor = IosColors.Yellow,
                        value = when (booksShow) {
                            "original" -> stringResource(MR.strings.translation_book_original)
                            "both" -> stringResource(MR.strings.translation_book_both)
                            else -> stringResource(MR.strings.translation_book_translated)
                        },
                        onClick = { navigator.push(SettingsTranslationBooksScreen) },
                    )
                    RowDivider()
                    GroupedRow(
                        title = stringResource(MR.strings.translation_manga),
                        subtitle = stringResource(MR.strings.translation_manga_sub),
                        icon = MaterialSymbols.Rounded.Image,
                        iconColor = IosColors.Blue,
                        onClick = { navigator.push(SettingsTranslationMangaScreen) },
                    )
                }
            }
            item {
                GroupedSection(Modifier.padding(top = 8.dp), header = stringResource(MR.strings.translation_engines)) {
                    GroupedRow(
                        title = stringResource(MR.strings.translation_keys_title),
                        subtitle = stringResource(MR.strings.translation_keys_sub),
                        icon = MaterialSymbols.Rounded.Lock,
                        iconColor = IosColors.Gray,
                        value = if (keysAdded >
                            0
                        ) {
                            stringResource(MR.strings.translation_keys_count, keysAdded)
                        } else {
                            null
                        },
                        onClick = { navigator.push(SettingsTranslationKeysScreen) },
                    )
                    RowDivider()
                    GroupedRow(
                        title = stringResource(MR.strings.translation_languages_title),
                        subtitle = stringResource(MR.strings.translation_languages_sub),
                        icon = MaterialSymbols.Rounded.Download,
                        iconColor = IosColors.Green,
                        value = if (downloaded + models.size > 0) {
                            Formatter.formatFileSize(
                                context,
                                downloaded * DEVICE_MODEL_BYTES + models.sumOf { it.bytes },
                            )
                        } else {
                            null
                        },
                        onClick = { navigator.push(SettingsTranslationOnDeviceScreen) },
                    )
                }
            }
            item {
                GroupedSection(Modifier.padding(top = 8.dp), header = stringResource(MR.strings.translation_storage)) {
                    GroupedRow(
                        title = stringResource(MR.strings.translation_cache_clear),
                        titleColor = IosColors.Red,
                        subtitle = stringResource(
                            MR.strings.translation_cache_size_plain,
                            Formatter.formatFileSize(context, cache.coerceAtLeast(0)),
                        ),
                        chevron = false,
                        onClick = {
                            scope.launch {
                                withContext(Dispatchers.IO) { service.cache.clear() }
                                cache = 0
                            }
                        },
                    )
                }
                GroupedSectionFooter(stringResource(MR.strings.translation_footer))
            }
        }
        if (picking) {
            val languages = TranslationLanguages.all.map { it.code to TranslationLanguageNames.name(it.code) }
            ChoiceDialog(
                stringResource(MR.strings.translation_target),
                listOf(
                    "" to stringResource(MR.strings.translation_app_language, TranslationLanguageNames.name(appTarget)),
                ) +
                    languages,
                target,
                { prefs.target.set(it) },
                { picking = false },
            )
        }
    }

    /** A model of about 30 MB per language, as ML Kit downloads it. */
    const val DEVICE_MODEL_BYTES = 30L * 1024 * 1024
}

@Composable
private fun RowDivider() = mihon.feature.translation.ui.RowDivider()
