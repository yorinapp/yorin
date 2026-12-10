package mihon.feature.sources

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.FilterChip
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import eu.kanade.tachiyomi.BuildConfig
import eu.kanade.tachiyomi.util.system.LocaleHelper
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.IosSearchField
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.card
import tachiyomi.presentation.core.theme.groupedRow

/**
 * A repo of any size, on its own page: a search, sort chips, languages (yours open, the rest folded), and Install N.
 * Rows come in lazily, with stable keys, so 400 sources or 4000 open at once.
 */
class BigRepoScreen(private val repoUrl: String?, private val kind: SourceKind) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val vm = metroViewModel<SourcesViewModel>()
        val data by vm.state.collectAsStateWithLifecycle()
        val languages by vm.languages.collectAsStateWithLifecycle()
        val installs by vm.installs.collectAsStateWithLifecycle()

        if (BuildConfig.DEBUG && repoUrl == DEBUG_REPO) LaunchedEffect(Unit) { vm.seedForDebug(debugRepo()) }

        var query by rememberSaveable { mutableStateOf("") }
        var order by rememberSaveable { mutableStateOf(SourceOrder.POPULAR) }
        var onlyNew by rememberSaveable { mutableStateOf(false) }
        var picked by remember { mutableStateOf(emptySet<String>()) }
        var openedFolded by rememberSaveable { mutableStateOf(emptySet<String>()) }
        var showAllIn by rememberSaveable { mutableStateOf(emptySet<String>()) }

        val inRepo = remember(data.available, repoUrl, kind) {
            data.available.filter {
                (repoUrl == null || it.repoUrl == repoUrl) &&
                    (kind == SourceKind.ALL || it.kind == kind)
            }
        }
        val grouped = remember(inRepo, query, order, onlyNew, languages) {
            val named = inRepo.filter { query.isBlank() || it.name.contains(query.trim(), ignoreCase = true) }
            SourceGrouping.group(named, languages, order, keepInstalled = !onlyNew)
        }
        val installed = inRepo.count { it.installed }
        val chosen = remember(picked, inRepo) { inRepo.filter { it.id in picked && !it.installed } }

        Scaffold(
            topBar = {
                AppBar(
                    title = repoUrl?.let { mihon.feature.media.ui.extensions.MediaSourceGroups.repoLabel(it) }
                        ?: stringResource(MR.strings.src_get_more),
                    subtitle = stringResource(MR.strings.src_repo_sources, inRepo.size) + " · " +
                        stringResource(MR.strings.src_repo_installed_of, installed),
                    navigateUp = navigator::pop,
                )
            },
            bottomBar = {
                if (chosen.isNotEmpty()) {
                    Column(Modifier.background(MaterialTheme.colorScheme.card)) {
                        HorizontalDivider(thickness = 0.5.dp)
                        Row(
                            Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 8.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                            verticalAlignment = Alignment.CenterVertically,
                        ) {
                            TextButton(onClick = { picked = emptySet() }) { Text(stringResource(MR.strings.src_clear)) }
                            androidx.compose.material3.Button(onClick = {
                                vm.install(chosen)
                                picked = emptySet()
                            }) { Text(pluralStringResource(MR.plurals.src_install_n, chosen.size, chosen.size)) }
                        }
                    }
                }
            },
        ) { padding ->
            LazyColumn(Modifier.fillMaxSize().padding(padding), contentPadding = PaddingValues(bottom = 24.dp)) {
                item(key = "search") {
                    IosSearchField(
                        query = query,
                        onQueryChange = { query = it },
                        placeholder = stringResource(MR.strings.src_big_search, inRepo.size),
                    )
                }
                item(key = "sorts") {
                    Row(
                        Modifier.padding(horizontal = 16.dp),
                        horizontalArrangement = Arrangement.spacedBy(8.dp),
                    ) {
                        listOf(
                            SourceOrder.POPULAR to MR.strings.src_sort_popular,
                            SourceOrder.AZ to MR.strings.src_sort_az,
                            SourceOrder.NEWEST to MR.strings.src_sort_newest,
                        ).forEach { (o, label) ->
                            FilterChip(order == o, { order = o }, { Text(stringResource(label)) })
                        }
                        FilterChip(onlyNew, {
                            onlyNew = !onlyNew
                        }, { Text(stringResource(MR.strings.src_sort_not_installed)) })
                    }
                }
                grouped.sections.forEach { section ->
                    val unfolded = section.open || section.lang in openedFolded
                    val everything = section.lang in showAllIn
                    val shown = when {
                        !unfolded -> emptyList()
                        everything -> section.sources
                        else -> section.sources.take(VISIBLE_ROWS)
                    }
                    item(key = "h-${section.lang}") {
                        Row(
                            Modifier.fillMaxWidth()
                                .clickable(enabled = !section.open) {
                                    openedFolded =
                                        if (section.lang in
                                            openedFolded
                                        ) {
                                            openedFolded - section.lang
                                        } else {
                                            openedFolded + section.lang
                                        }
                                }
                                .padding(horizontal = 32.dp, vertical = 10.dp),
                            horizontalArrangement = Arrangement.SpaceBetween,
                        ) {
                            Text(
                                LocaleHelper.getSourceDisplayName(section.lang, context),
                                style = MaterialTheme.typography.titleSmall,
                            )
                            Text(section.count.toString(), color = MaterialTheme.colorScheme.onSurfaceVariant)
                        }
                    }
                    items(shown, key = { "s-${it.id}" }) { source ->
                        val index = shown.indexOf(source)
                        Column(
                            Modifier.groupedRow(
                                index,
                                shown.size + if (section.count > shown.size && unfolded) 1 else 0,
                            ),
                        ) {
                            if (index > 0) HorizontalDivider(Modifier.padding(start = 60.dp), 0.5.dp)
                            AvailableSourceRow(
                                source = source,
                                step = installs[source.id],
                                checked = if (source.installed) null else source.id in picked,
                                onClick = if (source.installed) {
                                    null
                                } else {
                                    { picked = if (source.id in picked) picked - source.id else picked + source.id }
                                },
                            )
                        }
                    }
                    if (unfolded && section.count > shown.size) {
                        item(key = "m-${section.lang}") {
                            TextButton(
                                onClick = { showAllIn = showAllIn + section.lang },
                                modifier = Modifier.padding(horizontal = 16.dp),
                            ) { Text(stringResource(MR.strings.src_show_more, section.count - shown.size)) }
                        }
                    }
                }
                item(key = "footer") {
                    GroupedSectionFooter(
                        stringResource(MR.strings.src_big_footer) +
                            if (grouped.leftOut >
                                0
                            ) {
                                " " + stringResource(MR.strings.src_left_out, grouped.leftOut)
                            } else {
                                ""
                            },
                    )
                }
            }
        }
    }
}

private const val DEBUG_REPO = "debug://big"

private fun debugRepo(): List<AvailableSource> {
    val counts = listOf(
        "en" to 134, "ja" to 88, "es" to 60, "pt" to 40, "de" to 30, "fr" to 30, "id" to 20, "ru" to 20,
        "ar" to 14, "tr" to 14,
    )
    return counts.flatMap { (lang, n) ->
        (1..n).map { i ->
            AvailableSource(
                id = "debug:$lang-$i",
                name = "Example ${lang.uppercase()} %03d".format(i),
                lang = lang,
                runnable = i % 40 != 0,
                installed = lang == "en" && i <= 9,
                kind = SourceKind.NOVELS,
                repoUrl = DEBUG_REPO,
                version = "1.0.${i % 9}",
                icon = null,
                popular = i <= 3,
                updated = (1000 - i).toLong(),
            )
        }
    }
}
