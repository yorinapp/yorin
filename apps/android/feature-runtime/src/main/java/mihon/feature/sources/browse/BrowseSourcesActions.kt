package mihon.feature.sources.browse

import androidx.compose.runtime.Composable
import cafe.adriel.voyager.navigator.LocalNavigator
import eu.kanade.presentation.components.AppBar
import mihon.feature.sourcehealth.SourceHealthScreen
import mihon.feature.sources.MigrationScreen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource

/** Migrate and Source health, in the "…" menu of Browse. */
@Composable
fun browseSourcesOverflow(): List<AppBar.AppBarAction> {
    val navigator = LocalNavigator.current ?: return emptyList()
    return listOf(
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
