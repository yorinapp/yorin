package mihon.feature.friends.ui

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.selection.toggleable
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Button
import androidx.compose.material3.Checkbox
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.ImeAction
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import eu.kanade.tachiyomi.source.Source
import eu.kanade.tachiyomi.util.system.toast
import mihon.feature.friends.data.SuggestionRules
import tachiyomi.core.common.i18n.pluralStringResource
import tachiyomi.core.common.i18n.stringResource
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.material.padding
import tachiyomi.presentation.core.i18n.stringResource
import yorin.designsystem.components.YorinTextField

/** The manga details "Suggest to a friend" sheet: pick Arena players, add a note, send. */
@Composable
fun SuggestToFriendSheet(
    viewModel: SuggestToFriendViewModel,
    manga: Manga,
    source: Source,
    onDismissRequest: () -> Unit,
) {
    val context = LocalContext.current
    val players by viewModel.players.collectAsStateWithLifecycle()
    val sending by viewModel.sending.collectAsStateWithLifecycle()
    var selected by rememberSaveable { mutableStateOf(emptySet<String>()) }
    var note by rememberSaveable { mutableStateOf("") }

    LaunchedEffect(Unit) {
        viewModel.loadPlayers { context.toast(context.stringResource(MR.strings.friends_error, it)) }
    }
    LaunchedEffect(players) {
        players?.singleOrNull()?.let { selected = setOf(it.userId) }
    }

    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(
            modifier = Modifier
                .verticalScroll(rememberScrollState())
                .padding(MaterialTheme.padding.large),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(
                text = "📬 " + stringResource(MR.strings.friends_suggest_to_friend),
                style = MaterialTheme.typography.titleLarge,
                fontWeight = FontWeight.Bold,
            )
            Text(
                text = manga.title,
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
            val list = players
            when {
                list == null -> Box(Modifier.fillMaxWidth().heightIn(min = 64.dp), Alignment.Center) {
                    CircularProgressIndicator()
                }
                list.isEmpty() -> Text(
                    text = stringResource(MR.strings.friends_suggestion_no_players),
                    style = MaterialTheme.typography.bodyMedium,
                )
                else -> list.forEach { player ->
                    val checked = player.userId in selected
                    Row(
                        modifier = Modifier
                            .fillMaxWidth()
                            .toggleable(value = checked, role = Role.Checkbox) {
                                selected = if (it) selected + player.userId else selected - player.userId
                            }
                            .padding(vertical = 4.dp),
                        verticalAlignment = Alignment.CenterVertically,
                        horizontalArrangement = Arrangement.spacedBy(12.dp),
                    ) {
                        FriendAvatar(name = player.displayName, url = player.avatarUrl, size = 40.dp)
                        Text(
                            text = player.displayName,
                            style = MaterialTheme.typography.bodyLarge,
                            modifier = Modifier.weight(1f),
                        )
                        Checkbox(checked = checked, onCheckedChange = null)
                    }
                }
            }
            YorinTextField(
                value = note,
                onValueChange = { note = it.take(SuggestionRules.MAX_NOTE) },
                singleLine = false,
                imeAction = ImeAction.Default,
                label = stringResource(MR.strings.friends_suggestion_note),
                supportingText = { Text("${note.trim().length}/${SuggestionRules.MAX_NOTE}") },
                maxLines = 4,
                modifier = Modifier.fillMaxWidth(),
            )
            Button(
                enabled = !sending && list.orEmpty().any { it.userId in selected },
                onClick = {
                    val friends = list.orEmpty().filter { it.userId in selected }
                    viewModel.send(friends, manga, source, note) { result ->
                        result.onSuccess { sent ->
                            context.toast(
                                sent.singleOrNull()?.let {
                                    context.stringResource(MR.strings.friends_suggested_to, it.displayName)
                                } ?: context.pluralStringResource(
                                    MR.plurals.friends_suggested_to_friends,
                                    sent.size,
                                    sent.size,
                                ),
                            )
                            onDismissRequest()
                        }
                        result.onFailure {
                            context.toast(
                                context.stringResource(MR.strings.friends_error, it.message ?: it.javaClass.simpleName),
                            )
                        }
                    }
                },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(stringResource(MR.strings.friends_suggestion_send))
            }
        }
    }
}
