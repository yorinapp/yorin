package mihon.feature.contributors

import androidx.compose.foundation.background
import androidx.compose.foundation.focusable
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.platform.LocalUriHandler
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.SubcomposeAsyncImage
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.separator
import yorin.designsystem.theme.LocalDeviceCapabilities

/** Settings > About > Contributors: the bundled list, refreshed from the public repo when the page opens. */
object ContributorsScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val tv = LocalDeviceCapabilities.current.isDpad
        val uriHandler = LocalUriHandler.current
        var list by remember { mutableStateOf<Contributors?>(null) }
        LaunchedEffect(Unit) {
            val store = ContributorsStore(context, context.appGraph.networkHelper.client)
            list = store.load()
            store.refresh()?.let { list = it }
        }

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.contributors),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { contentPadding ->
            val shown = list ?: return@Scaffold
            LazyColumn(
                contentPadding = PaddingValues(
                    top = contentPadding.calculateTopPadding(),
                    bottom = contentPadding.calculateBottomPadding() + 24.dp,
                ),
            ) {
                item(key = "core") {
                    GroupedSection(header = stringResource(MR.strings.contributors_core)) {
                        CoreTeamRow(tv) { uriHandler.openUri(it) }
                    }
                }
                group(MR.strings.contributors_code, shown.code, tv) { uriHandler.openUri(it) }
                group(MR.strings.contributors_ideas, shown.ideas, tv) { uriHandler.openUri(it) }
                item(key = "footer") { GroupedSectionFooter(stringResource(MR.strings.contributors_footer)) }
            }
        }
    }
}

private fun androidx.compose.foundation.lazy.LazyListScope.group(
    title: dev.icerock.moko.resources.StringResource,
    people: List<Contributor>,
    tv: Boolean,
    open: (String) -> Unit,
) {
    if (people.isEmpty()) return
    item(key = title.resourceId) {
        GroupedSection(header = stringResource(title)) {
            people.forEachIndexed { index, person ->
                if (index > 0) tachiyomi.presentation.core.theme.GroupedSeparator(startInset = if (tv) 16.dp else 70.dp)
                PersonRow(person, tv, open)
            }
        }
    }
}

/** The people who make Yorin itself: the app's icon and a link to the source. */
@Composable
private fun CoreTeamRow(tv: Boolean, open: (String) -> Unit) {
    val link = "https://github.com/yorinapp/yorin".takeIf { !tv }
    GroupedRow(
        title = stringResource(MR.strings.contributors_core_name),
        subtitle = "GitHub · " + stringResource(MR.strings.contributors_core_text),
        leading = if (tv) {
            null
        } else {
            (
                {
                    mihon.feature.brand.YorinIcon(Modifier.size(40.dp).clip(RoundedCornerShape(9.dp)))
                }
                )
        },
        chevron = link != null,
        modifier = if (tv) Modifier.focusable() else Modifier,
        onClick = link?.let { { open(it) } },
    )
}

@Composable
private fun PersonRow(person: Contributor, tv: Boolean, open: (String) -> Unit) {
    val details = listOfNotNull(
        person.handle.takeIf { tv },
        person.platform.label,
        person.contributions.joinToString("; ") { it.text }.takeIf { it.isNotEmpty() },
    ).joinToString(" · ")
    val link = person.url?.takeIf { LocalDeviceCapabilities.current.hasBrowser }
    GroupedRow(
        title = person.name,
        subtitle = details,
        leading = if (tv) null else ({ Avatar(person) }),
        chevron = link != null,
        // TV has no browser, but the row still takes D-pad focus so the list scrolls.
        modifier = if (tv) Modifier.focusable() else Modifier,
        onClick = link?.let { { open(it) } },
    )
}

@Composable
private fun Avatar(person: Contributor) {
    Box(Modifier.size(40.dp).clip(CircleShape)) {
        if (person.avatar == null) {
            Initial(person)
        } else {
            SubcomposeAsyncImage(
                model = person.avatar,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier.size(40.dp),
                loading = { Initial(person) },
                error = { Initial(person) },
            )
        }
    }
}

@Composable
private fun Initial(person: Contributor) {
    Box(
        Modifier.size(40.dp).background(MaterialTheme.colorScheme.separator),
        contentAlignment = Alignment.Center,
    ) {
        Text(person.name.take(1).uppercase(), style = MaterialTheme.typography.titleMedium)
    }
}
