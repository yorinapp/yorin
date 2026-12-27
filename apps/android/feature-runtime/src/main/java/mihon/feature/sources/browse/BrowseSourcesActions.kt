package mihon.feature.sources.browse

import androidx.compose.runtime.Composable
import cafe.adriel.voyager.navigator.LocalNavigator
import dev.zacsweers.metrox.viewmodel.metroViewModel
import eu.kanade.presentation.components.AppBar
import mihon.feature.sourcehealth.SourceHealthScreen
import mihon.feature.sources.MigrationScreen
import mihon.feature.sources.SourcesViewModel
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/**
 * The trailing "+" bar button (add a source) while the sources list is showing, then Migrate and Source health in
 * the "…" menu of Browse.
 */
@Composable
fun browseSourcesOverflow(showAdd: Boolean = true): List<AppBar.AppBarAction> {
    val navigator = LocalNavigator.current ?: return emptyList()
    val sources = metroViewModel<SourcesViewModel>()
    val addTitle = stringResource(MR.strings.bs_add)
    return listOfNotNull(
        AppBar.Action(
            title = addTitle,
            icon = MaterialSymbols.Rounded.Add,
            onClick = { sources.open("") },
        ).takeIf { showAdd },
        AppBar.OverflowAction(
            title = stringResource(MR.strings.label_migration),
            onClick = { navigator.push(MigrationScreen()) },
        ),
        AppBar.OverflowAction(
            title = stringResource(MR.strings.source_health),
            onClick = { navigator.push(SourceHealthScreen()) },
        ),
    )
}
