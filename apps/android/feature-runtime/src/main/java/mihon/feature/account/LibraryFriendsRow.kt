package mihon.feature.account

import androidx.compose.animation.AnimatedVisibility
import androidx.compose.animation.fadeOut
import androidx.compose.animation.shrinkVertically
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.aspectRatio
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.items
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import coil3.compose.AsyncImage
import kotlinx.coroutines.launch
import mihon.app.di.appGraph
import mihon.feature.shelves.ShelfRow
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import yorin.account.Recommendation
import tachiyomi.presentation.core.util.collectAsState as collectPreference

/**
 * Library's "From friends": unseen recommendations, newest first, each marked In library or with a + that adds
 * it. Opening one marks it seen; Dismiss marks them all
 * seen. Nothing shows when signed out or when everything was seen.
 */
@Composable
fun LibraryFriendsRow() {
    val context = LocalContext.current
    val navigator = LocalNavigator.currentOrThrow
    val scope = rememberCoroutineScope()
    val account = context.appGraph.yorinAccount
    val enabled by account.preferences.enabled.collectPreference()
    val social by account.social.collectAsState()
    val dismissed by account.preferences.dismissedRecommendations.collectPreference()
    val unseen = if (enabled) {
        RecommendationInbox.newestFirst(RecommendationInbox.visible(social.unseen, dismissed))
    } else {
        emptyList()
    }
    val library = rememberRecommendationLibrary(unseen)

    AnimatedVisibility(visible = unseen.isNotEmpty(), exit = shrinkVertically() + fadeOut()) {
        ShelfRow(
            title = stringResource(MR.strings.account_tv_from_friends),
            action = stringResource(MR.strings.account_from_friends_dismiss) to {
                scope.launch { account.markAllSeen() }
            },
        ) {
            items(unseen, key = { it.id }) { rec ->
                val friend = social.friends.firstOrNull { it.userId == rec.sender }
                val open: () -> Unit = {
                    scope.launch {
                        runCatching { account.markSeen(rec.id) }
                        RecommendationOpener.open(context, navigator, rec.kind, rec.item)
                    }
                }
                FriendCard(
                    rec,
                    sender = friend?.displayName,
                    avatarUrl = friend?.avatarUrl,
                    inLibrary = rec.id in library.inLibrary,
                    adding = rec.id in library.adding,
                    onAdd = { library.add(rec, needsChoice = open) },
                    onClick = open,
                )
            }
        }
    }
}

@Composable
private fun FriendCard(
    rec: Recommendation,
    sender: String?,
    avatarUrl: String?,
    inLibrary: Boolean,
    adding: Boolean,
    onAdd: () -> Unit,
    onClick: () -> Unit,
) {
    Column(
        modifier = Modifier
            .width(100.dp)
            .clip(MaterialTheme.shapes.small)
            .clickable(onClick = onClick),
        verticalArrangement = Arrangement.spacedBy(6.dp),
    ) {
        Box {
            AsyncImage(
                model = rec.item.cover,
                contentDescription = null,
                contentScale = ContentScale.Crop,
                modifier = Modifier
                    .fillMaxWidth()
                    .aspectRatio(2f / 3f)
                    .clip(MaterialTheme.shapes.small)
                    .background(MaterialTheme.colorScheme.surfaceContainerHigh),
            )
            if (sender != null) {
                Box(Modifier.padding(6.dp)) {
                    Avatar(url = avatarUrl, name = sender, sizeDp = 24)
                }
            }
            Box(Modifier.align(Alignment.TopEnd).padding(6.dp)) {
                if (inLibrary) {
                    InLibraryBadge()
                } else if (RecommendationInbox.addable(rec.kind)) {
                    AddToLibraryButton(title = rec.item.title, onClick = onAdd, compact = true, busy = adding)
                }
            }
        }
        Column(modifier = Modifier.padding(horizontal = 2.dp)) {
            Text(
                text = rec.item.title,
                style = MaterialTheme.typography.labelMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 2,
                minLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                text = stringResource(MR.strings.account_from_friends_sender, sender ?: "?"),
                style = MaterialTheme.typography.labelSmall,
                color = MaterialTheme.colorScheme.primary,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            if (rec.note.isNotBlank()) {
                Text(
                    text = "“${rec.note}”",
                    style = MaterialTheme.typography.labelSmall,
                    fontStyle = FontStyle.Italic,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                    maxLines = 2,
                    overflow = TextOverflow.Ellipsis,
                )
            }
        }
    }
}
