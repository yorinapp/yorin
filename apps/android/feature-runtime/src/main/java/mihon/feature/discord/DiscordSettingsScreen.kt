package mihon.feature.discord

import android.app.Activity
import android.content.Context
import android.content.ContextWrapper
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Modifier
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.AnnotatedString
import androidx.compose.ui.text.LinkAnnotation
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.TextLinkStyles
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.style.TextDecoration
import androidx.compose.ui.text.withLink
import androidx.compose.ui.unit.dp
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.util.Screen
import mihon.app.di.appGraph
import mihon.feature.contributors.Contributor
import mihon.feature.contributors.ContributorsStore
import mihon.icons.simpleicons.Discord
import mihon.icons.simpleicons.SimpleIcons
import tachiyomi.core.common.preference.Preference
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedListPadding
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState

/**
 * Settings › Discord (`docs/discord-presence.md`): show what you watch or read on your Discord profile. Off by default,
 * per device, and it needs no Yorin account. With the Discord app signed in it just works; otherwise Connect signs in.
 */
object DiscordSettingsScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val context = LocalContext.current
        val graph = context.appGraph
        val presence = remember { graph.discordPresence }
        val preferences = remember { graph.discordPreferences }
        val link by presence.link.collectAsState()
        val enabled by preferences.enabled.collectAsState()
        LaunchedEffect(Unit) { presence.opened() }

        fun change(preference: Preference<Boolean>, value: Boolean) {
            preference.set(value)
            presence.settingsChanged()
        }

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.discord_pref_group),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                )
            },
        ) { padding ->
            LazyColumn(
                contentPadding = PaddingValues(
                    top = padding.calculateTopPadding() + 8.dp,
                    bottom = padding.calculateBottomPadding() + GroupedListPadding.calculateBottomPadding(),
                ),
            ) {
                item {
                    GroupedSection(footer = stringResource(MR.strings.discord_footer)) {
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.discord_show),
                            subtitle = status(enabled, link),
                            icon = SimpleIcons.Discord,
                            iconColor = IosColors.Indigo,
                            checked = enabled,
                            onCheckedChange = { change(preferences.enabled, it) },
                        )
                        if (enabled) {
                            when (link) {
                                DiscordLink.NeedsConnect -> {
                                    GroupedDivider(startInset = 16.dp)
                                    GroupedRow(
                                        title = stringResource(MR.strings.discord_connect),
                                        titleColor = MaterialTheme.colorScheme.primary,
                                        chevron = false,
                                        onClick = { context.activity()?.let(presence::connect) },
                                    )
                                }
                                is DiscordLink.Connected -> {
                                    GroupedDivider(startInset = 16.dp)
                                    GroupedRow(
                                        title = stringResource(MR.strings.discord_disconnect),
                                        titleColor = MaterialTheme.colorScheme.error,
                                        chevron = false,
                                        onClick = presence::disconnect,
                                    )
                                }
                                else -> Unit
                            }
                        }
                    }
                }
                item {
                    GroupedSection(header = stringResource(MR.strings.discord_privacy)) {
                        Toggle(
                            preferences.showTitles,
                            MR.strings.discord_show_titles,
                            MR.strings.discord_show_titles_summary,
                            ::change,
                        )
                        GroupedDivider(startInset = 16.dp)
                        Toggle(
                            preferences.showCovers,
                            MR.strings.discord_show_covers,
                            MR.strings.discord_show_covers_summary,
                            ::change,
                        )
                        GroupedDivider(startInset = 16.dp)
                        Toggle(
                            preferences.anilistButton,
                            MR.strings.discord_anilist_button,
                            MR.strings.discord_anilist_button_summary,
                            ::change,
                        )
                        GroupedDivider(startInset = 16.dp)
                        Toggle(
                            preferences.hideAdult,
                            MR.strings.discord_hide_adult,
                            MR.strings.discord_hide_adult_summary,
                            ::change,
                        )
                    }
                }
                item {
                    GroupedSection(header = stringResource(MR.strings.discord_share)) {
                        Toggle(
                            preferences.shareVideo,
                            MR.strings.discord_share_video,
                            MR.strings.discord_share_video_summary,
                            ::change,
                        )
                        GroupedDivider(startInset = 16.dp)
                        Toggle(
                            preferences.shareManga,
                            MR.strings.discord_share_manga,
                            MR.strings.discord_share_manga_summary,
                            ::change,
                        )
                        GroupedDivider(startInset = 16.dp)
                        Toggle(
                            preferences.shareBooks,
                            MR.strings.discord_share_books,
                            MR.strings.discord_share_books_summary,
                            ::change,
                        )
                    }
                }
                item { Credit() }
            }
        }
    }

    @Composable
    private fun status(enabled: Boolean, link: DiscordLink): String = when {
        !enabled -> stringResource(MR.strings.discord_status_off)
        link == DiscordLink.UsingApp -> stringResource(MR.strings.discord_status_app)
        link == DiscordLink.NeedsConnect -> stringResource(MR.strings.discord_connect_summary)
        link == DiscordLink.Connecting -> stringResource(MR.strings.discord_connecting)
        link is DiscordLink.Connected -> stringResource(MR.strings.discord_connected, link.name.ifEmpty { "Discord" })
        else -> stringResource(MR.strings.discord_status_off)
    }

    @Composable
    private fun Toggle(
        preference: Preference<Boolean>,
        title: StringResource,
        summary: StringResource,
        change: (Preference<Boolean>, Boolean) -> Unit,
    ) {
        val value by preference.collectAsState()
        GroupedSwitchRow(
            title = stringResource(title),
            subtitle = stringResource(summary),
            checked = value,
            onCheckedChange = { change(preference, it) },
        )
    }

    /** "Suggested by <name> on <Platform>. Thank you." from the Contributors list, the name linked to their page. */
    @Composable
    private fun Credit() {
        val context = LocalContext.current
        var person by remember { mutableStateOf<Contributor?>(null) }
        LaunchedEffect(Unit) {
            person = ContributorsStore(context, context.appGraph.networkHelper.client).load().credit(FEATURE)
        }
        val credit = person ?: return
        val template = credit.platform.label?.let { stringResource(MR.strings.discord_credit, MARK, it) }
            ?: stringResource(MR.strings.discord_credit_no_platform, MARK)
        val linkStyle = TextLinkStyles(
            SpanStyle(color = MaterialTheme.colorScheme.primary, textDecoration = TextDecoration.Underline),
        )
        val text: AnnotatedString = buildAnnotatedString {
            val at = template.indexOf(MARK)
            append(template.substring(0, at))
            val url = credit.url
            if (url != null) {
                withLink(LinkAnnotation.Url(url, linkStyle)) { append(credit.name) }
            } else {
                append(credit.name)
            }
            append(template.substring(at + MARK.length))
        }
        Text(
            text = text,
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(start = 32.dp, end = 32.dp, top = 18.dp),
        )
    }

    private const val FEATURE = "discord-presence"
    private const val MARK = "\u0001"

    private fun Context.activity(): Activity? {
        var context = this
        while (context is ContextWrapper) {
            if (context is Activity) return context
            context = context.baseContext
        }
        return null
    }
}
