package mihon.feature.titlepage

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.padding
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource

/** Settings › Appearance › Title pages: pick a kind of page, see it live, and change its layout. */
class SettingsTitlePagesScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        var kindIndex by rememberSaveable { mutableStateOf(0) }
        val kind = TitlePageKind.entries[kindIndex]

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.title_pages_pref),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            Column(Modifier.fillMaxSize().padding(top = padding.calculateTopPadding())) {
                SegmentedPicker(
                    options = TitlePageKind.entries.map { stringResource(it.labelRes) },
                    selectedIndex = kindIndex,
                    onSelect = { kindIndex = it },
                    modifier = Modifier.padding(horizontal = 16.dp, vertical = 8.dp),
                )
                TitlePageEditor(kind = kind, content = null)
            }
        }
    }
}
