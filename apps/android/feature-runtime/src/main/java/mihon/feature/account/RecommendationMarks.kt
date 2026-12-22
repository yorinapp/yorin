package mihon.feature.account

import android.content.Context
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.unit.dp
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.FlowPreview
import kotlinx.coroutines.flow.debounce
import kotlinx.coroutines.flow.merge
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Add
import mihon.icons.materialsymbols.rounded.Check
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.account.Recommendation

/** Which recommended titles are already in the library, and the one-tap add behind the Add / + marks. */
@Stable
class RecommendationLibrary internal constructor(
    private val context: Context,
    private val scope: CoroutineScope,
) {
    var inLibrary by mutableStateOf(emptySet<String>())
        private set

    /** Ids being added right now; a second tap on them is ignored. */
    var adding by mutableStateOf(emptySet<String>())
        private set

    internal suspend fun refresh(recs: List<Recommendation>) {
        inLibrary = recs.filter {
            runCatching { RecommendationOpener.inLibrary(context, it.kind, it.item) }.getOrDefault(false)
        }.mapTo(HashSet()) { it.id }
    }

    /** Adds [rec] in the default category; [needsChoice] runs when that needs the user (then the title opens). */
    fun add(rec: Recommendation, needsChoice: () -> Unit) {
        if (rec.id in adding || rec.id in inLibrary) return
        adding = adding + rec.id
        scope.launch {
            val added = try {
                runCatching { RecommendationOpener.add(context, rec.kind, rec.item) }.getOrDefault(false)
            } finally {
                adding = adding - rec.id
            }
            if (added) inLibrary = inLibrary + rec.id else needsChoice()
        }
    }
}

@OptIn(FlowPreview::class)
@Composable
fun rememberRecommendationLibrary(recs: List<Recommendation>): RecommendationLibrary {
    val context = LocalContext.current
    val scope = rememberCoroutineScope()
    val library = remember { RecommendationLibrary(context, scope) }
    val account = context.appGraph.yorinAccount
    // Also when a favourite changes elsewhere (the title page's add or remove).
    LaunchedEffect(recs.map { it.id }) {
        library.refresh(recs)
        merge(account.mangaSource.changes(), account.mediaSource.changes()).debounce(800).collect {
            library.refresh(recs)
        }
    }
    return library
}

/** "In library" with a tick; [compact] is the tick alone. */
@Composable
fun InLibraryBadge(modifier: Modifier = Modifier, compact: Boolean = false) {
    val label = stringResource(MR.strings.in_library)
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.secondaryContainer)
            .padding(horizontal = if (compact) 4.dp else 8.dp, vertical = 4.dp)
            .semantics { contentDescription = label },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Icon(
            MaterialSymbols.Rounded.Check,
            null,
            tint = MaterialTheme.colorScheme.onSecondaryContainer,
            modifier = Modifier.size(14.dp),
        )
        if (!compact) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.onSecondaryContainer,
                modifier = Modifier.padding(start = 4.dp),
            )
        }
    }
}

/** "Add" (or just the + when [compact]): adds the title without opening it. */
@Composable
fun AddToLibraryButton(
    title: String,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    compact: Boolean = false,
    busy: Boolean = false,
) {
    val label = stringResource(MR.strings.action_add)
    val description = stringResource(MR.strings.account_inbox_add_description, title)
    Row(
        modifier = modifier
            .clip(CircleShape)
            .background(MaterialTheme.colorScheme.primary)
            .clickable(enabled = !busy, role = Role.Button, onClick = onClick)
            .padding(horizontal = if (compact) 4.dp else 10.dp, vertical = 4.dp)
            .semantics { contentDescription = description },
        verticalAlignment = Alignment.CenterVertically,
    ) {
        if (busy) {
            CircularProgressIndicator(
                modifier = Modifier.size(if (compact) 16.dp else 14.dp),
                strokeWidth = 2.dp,
                color = MaterialTheme.colorScheme.onPrimary,
            )
        } else {
            Icon(
                MaterialSymbols.Rounded.Add,
                null,
                tint = MaterialTheme.colorScheme.onPrimary,
                modifier = Modifier.size(if (compact) 16.dp else 14.dp),
            )
        }
        if (!compact) {
            Text(
                text = label,
                style = MaterialTheme.typography.labelMedium,
                color = MaterialTheme.colorScheme.onPrimary,
                modifier = Modifier.padding(start = 4.dp),
            )
        }
    }
}
