package mihon.feature.account

import android.text.format.DateUtils
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.produceState
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import eu.kanade.tachiyomi.util.system.toast
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.ChevronRight
import mihon.icons.materialsymbols.rounded.Group
import mihon.icons.materialsymbols.rounded.Person
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState as collectPreference

/**
 * The top of the Settings tab, as the iOS app's Apple ID row: signed in, the account (picture, name, when it last
 * synced) and Friends with a count of what is waiting; otherwise one row that invites to set it up.
 */
@Composable
fun AccountSettingsRows(onClickAccount: () -> Unit, onClickFriends: () -> Unit, modifier: Modifier = Modifier) {
    val account = LocalContext.current.appGraph.yorinAccount
    // A build without an account backend shows no account rows at all.
    if (!account.available) return
    val enabled by account.preferences.enabled.collectPreference()
    val state by account.state.collectAsState()
    val social by account.social.collectAsState()

    GroupedSection(modifier = modifier) {
        if (!enabled || !state.signedIn) {
            GroupedRow(
                title = stringResource(MR.strings.account_title),
                subtitle = stringResource(MR.strings.account_row_signed_out),
                icon = MaterialSymbols.Rounded.Person,
                iconColor = IosColors.Blue,
                onClick = onClickAccount,
            )
            return@GroupedSection
        }
        AccountProfileRow(state, onClickAccount)
        GroupedDivider()
        val pending = social.pending
        GroupedRow(
            title = stringResource(MR.strings.account_friends),
            icon = MaterialSymbols.Rounded.Group,
            iconColor = IosColors.Pink,
            trailing = if (pending > 0) {
                { CountBadge(pending) }
            } else {
                null
            },
            onClick = onClickFriends,
        )
    }
}

/**
 * The first item of Settings, as the iOS Settings account row: the signed-in profile, or a signed-out invitation.
 * It stays in a build without an account backend; tapping it then only says accounts are not available.
 */
@Composable
fun AccountSettingsCard(onClick: () -> Unit, modifier: Modifier = Modifier) {
    val context = LocalContext.current
    val account = context.appGraph.yorinAccount
    val state by account.state.collectAsState()
    val unavailable = stringResource(MR.strings.account_unavailable)
    if (account.available && state.signedIn) {
        AccountProfileRow(state, onClick, modifier)
        return
    }
    AccountCardRow(
        title = stringResource(MR.strings.account_not_signed_in),
        subtitle = stringResource(MR.strings.account_card_sign_in),
        onClick = { if (account.available) onClick() else context.toast(unavailable) },
        modifier = modifier,
        leading = {
            Box(
                Modifier.size(56.dp).clip(CircleShape).background(IosColors.Blue),
                contentAlignment = Alignment.Center,
            ) {
                Icon(
                    imageVector = MaterialSymbols.Rounded.Person,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(34.dp),
                )
            }
        },
    )
}

@Composable
private fun AccountCardRow(
    title: String,
    subtitle: String,
    onClick: () -> Unit,
    modifier: Modifier,
    subtitleColor: Color = MaterialTheme.colorScheme.onSurfaceVariant,
    leading: @Composable () -> Unit,
) {
    // clickable is focusable, so a TV's D-pad reaches the card and shows its focus highlight.
    Row(
        modifier
            .fillMaxWidth()
            .clickable(onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        leading()
        Spacer(Modifier.width(14.dp))
        Column(Modifier.weight(1f), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(
                title,
                style = MaterialTheme.typography.titleMedium,
                fontWeight = FontWeight.SemiBold,
                maxLines = 1,
                overflow = TextOverflow.Ellipsis,
            )
            Text(
                subtitle,
                style = MaterialTheme.typography.bodySmall,
                color = subtitleColor,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Icon(
            imageVector = MaterialSymbols.Rounded.ChevronRight,
            contentDescription = null,
            tint = MaterialTheme.colorScheme.onSurfaceVariant.copy(alpha = 0.6f),
            modifier = Modifier.padding(start = 4.dp).size(22.dp),
        )
    }
}

@Composable
private fun AccountProfileRow(state: YorinAccount.State, onClick: () -> Unit, modifier: Modifier = Modifier) {
    // Re-read "2 min ago" every minute.
    val now by produceState(System.currentTimeMillis(), state.lastSync) {
        while (true) {
            delay(60_000)
            value = System.currentTimeMillis()
        }
    }
    val line = when {
        state.syncing -> stringResource(MR.strings.account_syncing)
        state.syncError != null -> stringResource(MR.strings.account_sync_failed, state.syncError)
        state.lastSync > 0 -> stringResource(
            MR.strings.account_row_synced,
            DateUtils.getRelativeTimeSpanString(state.lastSync, maxOf(now, state.lastSync), DateUtils.MINUTE_IN_MILLIS)
                .toString(),
        )
        else -> stringResource(MR.strings.account_never_synced)
    }
    AccountCardRow(
        title = state.displayName,
        subtitle = stringResource(MR.strings.account_title) + " · " + line,
        onClick = onClick,
        modifier = modifier,
        subtitleColor = if (state.syncError != null) {
            MaterialTheme.colorScheme.error
        } else {
            MaterialTheme.colorScheme.onSurfaceVariant
        },
        leading = { Avatar(state.avatarUrl, state.displayName, 56) },
    )
}

/** The red iOS count bubble. */
@Composable
internal fun CountBadge(count: Int) {
    val description = stringResource(MR.strings.account_friends_badge, count)
    Text(
        text = if (count > 99) "99+" else count.toString(),
        style = MaterialTheme.typography.labelMedium,
        fontWeight = FontWeight.SemiBold,
        color = Color.White,
        modifier = Modifier
            .padding(start = 8.dp)
            .clip(CircleShape)
            .background(IosColors.Red)
            .padding(horizontal = 7.dp, vertical = 1.dp)
            .semantics { contentDescription = description },
    )
}
