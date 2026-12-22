package eu.kanade.presentation.player

import androidx.compose.foundation.LocalIndication
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusGroup
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyListScope
import androidx.compose.foundation.lazy.LazyListState
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.Stable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusProperties
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Shape
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.TextUnit
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import eu.kanade.tachiyomi.ui.player.EpisodePanel
import eu.kanade.tachiyomi.ui.player.PlayerEpisode
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.KeyboardArrowDown
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.onDpadFocusChanged
import yorin.designsystem.components.YorinDropdownMenu
import yorin.designsystem.components.YorinDropdownMenuItem
import yorin.designsystem.theme.LocalDeviceCapabilities

/** Which season the Episodes list shows; reopens on the playing episode's season when the episode changes. */
@Stable
class EpisodePanelState(val seasons: List<EpisodePanel.Season>, season: Int?) {
    var season by mutableStateOf(season)

    /** The playing episode's row and the open season's chip, where the remote lands. */
    val playingFocus = FocusRequester()
    val seasonFocus = FocusRequester()

    /** Picking another season keeps the remote on the chips. */
    var focusedOnce = false
}

@Composable
fun rememberEpisodePanelState(episodes: List<PlayerEpisode>, playingId: String?): EpisodePanelState {
    val seasons = remember(episodes) { EpisodePanel.seasons(episodes) }
    return remember(seasons, playingId) {
        EpisodePanelState(seasons, EpisodePanel.openingSeason(episodes, playingId, seasons))
    }
}

/**
 * The season selector and that season's episodes, for a list that has [before] items above them. Scrolls the
 * playing episode into view when the list opens and when its season is picked again.
 */
@Composable
fun EpisodePanelScroll(
    panel: EpisodePanelState,
    episodes: List<PlayerEpisode>,
    playingId: String?,
    listState: LazyListState,
    before: Int,
) {
    val isTv = !LocalDeviceCapabilities.current.supportsTouchGestures
    LaunchedEffect(panel.season, playingId, episodes) {
        val index = EpisodePanel.episodes(episodes, panel.season).indexOfFirst { it.id == playingId }
        if (index < 0) return@LaunchedEffect
        val offset = before + if (panel.seasons.isEmpty()) 0 else 1
        // Keep one row above the playing one so it doesn't sit flush against the selector.
        listState.scrollToItem(maxOf(0, offset + index - 1))
        // The remote starts on the playing episode, not on the first row in view.
        if (isTv && !panel.focusedOnce) {
            withFrameNanos {}
            panel.focusedOnce = runCatching { panel.playingFocus.requestFocus() }.getOrDefault(false)
        }
    }
}

fun LazyListScope.episodePanelItems(
    panel: EpisodePanelState,
    episodes: List<PlayerEpisode>,
    playingId: String?,
    fallbackStill: String?,
    onClick: (PlayerEpisode) -> Unit,
) {
    if (panel.seasons.isNotEmpty()) {
        item(key = "seasons") { SeasonSelector(panel) }
    }
    items(EpisodePanel.episodes(episodes, panel.season).distinctBy { it.id }, key = { it.id }) { episode ->
        EpisodeRow(
            episode,
            fallbackStill,
            current = episode.id == playingId,
            onClick = { onClick(episode) },
            modifier = if (episode.id == playingId) Modifier.focusRequester(panel.playingFocus) else Modifier,
        )
    }
}

@Composable
private fun seasonLabel(number: Int): String = when (number) {
    EpisodePanel.NO_SEASON -> stringResource(MR.strings.player_season_other)
    0 -> stringResource(MR.strings.media_season_specials)
    else -> stringResource(MR.strings.player_season, number)
}

/** Use a solid fill for focus on TV, selection elsewhere. */
@Composable
internal fun ChoiceText(
    text: String,
    selected: Boolean,
    shape: Shape,
    onClick: () -> Unit,
    modifier: Modifier = Modifier,
    idle: Color = Color.Transparent,
    strong: Color = Color.White,
    onStrong: Color = Color.Black,
    ink: Color = Color.White,
    fontSize: TextUnit = 13.sp,
    fontWeight: FontWeight = if (selected) FontWeight.SemiBold else FontWeight.Normal,
    padding: PaddingValues = PaddingValues(vertical = 8.dp),
) {
    val tv = !LocalDeviceCapabilities.current.supportsTouchGestures
    var focused by remember { mutableStateOf(false) }
    val fill = when {
        focused -> strong
        tv && selected -> strong.copy(alpha = 0.24f)
        selected -> strong
        else -> idle
    }
    Text(
        text = text,
        fontSize = fontSize,
        fontWeight = fontWeight,
        color = if (fill == strong) onStrong else ink,
        maxLines = 1,
        textAlign = TextAlign.Center,
        modifier = modifier
            .onDpadFocusChanged { focused = it }
            .clip(shape)
            .background(fill)
            .clickable(
                interactionSource = null,
                indication = if (tv) null else LocalIndication.current,
                onClick = onClick,
            )
            .padding(padding),
    )
}

/** Chips for a few seasons, a menu for many (desktop's `EpisodesPanel`). */
@OptIn(ExperimentalLayoutApi::class)
@Composable
private fun SeasonSelector(panel: EpisodePanelState) {
    val tv = !LocalDeviceCapabilities.current.supportsTouchGestures
    val chipPadding = if (tv) 11.dp else 14.dp
    val chipLimit = if (tv) EpisodePanel.TV_CHIP_LIMIT else EpisodePanel.CHIP_LIMIT
    if (panel.seasons.size > chipLimit) {
        var open by remember { mutableStateOf(false) }
        Box {
            Row(
                modifier = Modifier
                    .clip(RoundedCornerShape(50))
                    .background(ControlFill)
                    .clickable { open = true }
                    .padding(start = 14.dp, end = 10.dp, top = 7.dp, bottom = 7.dp),
                verticalAlignment = Alignment.CenterVertically,
                horizontalArrangement = Arrangement.spacedBy(4.dp),
            ) {
                val current = panel.seasons.firstOrNull { it.number == panel.season }
                Text(
                    text = current?.let { "${seasonLabel(it.number)} · ${it.count}" }.orEmpty(),
                    fontSize = 13.sp,
                    fontWeight = FontWeight.SemiBold,
                    color = Color.White,
                )
                Icon(
                    MaterialSymbols.Rounded.KeyboardArrowDown,
                    contentDescription = null,
                    tint = Color.White,
                    modifier = Modifier.size(18.dp),
                )
            }
            YorinDropdownMenu(
                expanded = open,
                onDismissRequest = { open = false },
            ) {
                panel.seasons.forEach { season ->
                    YorinDropdownMenuItem(
                        label = "${seasonLabel(season.number)} · ${season.count}",
                        onClick = {
                            panel.season = season.number
                            open = false
                        },
                    )
                }
            }
        }
        return
    }
    FlowRow(
        // Up from the episodes lands on the open season, not on whichever chip is above.
        modifier = Modifier
            .focusProperties { onEnter = { panel.seasonFocus.requestFocus() } }
            .focusGroup(),
        horizontalArrangement = Arrangement.spacedBy(if (tv) 6.dp else 8.dp),
        verticalArrangement = Arrangement.spacedBy(if (tv) 6.dp else 8.dp),
    ) {
        panel.seasons.forEach { season ->
            val on = season.number == panel.season
            ChoiceText(
                text = seasonLabel(season.number),
                selected = on,
                shape = RoundedCornerShape(50),
                onClick = { panel.season = season.number },
                modifier = if (on) Modifier.focusRequester(panel.seasonFocus) else Modifier,
                idle = ControlFill,
                fontSize = 13.sp,
                fontWeight = FontWeight.SemiBold,
                padding = PaddingValues(horizontal = chipPadding, vertical = if (tv) 5.dp else 7.dp),
            )
        }
    }
}
