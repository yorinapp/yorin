package eu.kanade.presentation.more.settings.widget

import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.itemsIndexed
import androidx.compose.material3.HorizontalDivider
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import tachiyomi.presentation.core.components.IosPickerRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.theme.groupedRow
import tachiyomi.presentation.core.theme.separator

/**
 * iOS pushes a checkmark list for a picker with many options: this page, in place of the alert that fits a few.
 */
class PickerPage<T>(
    private val title: String?,
    private val message: String?,
    private val value: T,
    private val entries: Map<out T, String>,
    private val onValueChange: (T) -> Unit,
) : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val rows = entries.entries.toList()
        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(title = title, navigateUp = navigator::pop, scrollBehavior = scrollBehavior)
            },
        ) { contentPadding ->
            LazyColumn(
                contentPadding = PaddingValues(
                    top = contentPadding.calculateTopPadding() + 8.dp,
                    bottom = contentPadding.calculateBottomPadding() + 16.dp,
                ),
            ) {
                if (message != null) {
                    item {
                        Text(
                            text = message,
                            style = MaterialTheme.typography.bodySmall,
                            color = MaterialTheme.colorScheme.onSurfaceVariant,
                            modifier = Modifier.padding(start = 32.dp, end = 32.dp, bottom = 8.dp),
                        )
                    }
                }
                itemsIndexed(rows, key = { index, _ -> index }) { index, row ->
                    Column(Modifier.groupedRow(index, rows.size)) {
                        if (index > 0) {
                            HorizontalDivider(
                                modifier = Modifier.padding(start = 16.dp),
                                thickness = 0.5.dp,
                                color = MaterialTheme.colorScheme.separator,
                            )
                        }
                        IosPickerRow(
                            label = row.value,
                            selected = row.key == value,
                            onClick = {
                                if (row.key != value) onValueChange(row.key)
                                navigator.pop()
                            },
                            modifier = Modifier.padding(horizontal = 8.dp),
                        )
                    }
                }
            }
        }
    }

    companion object {
        /** Up to this many options stay in the alert picker; more open a [PickerPage]. */
        const val MAX_ALERT_OPTIONS = 6
    }
}
