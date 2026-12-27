package mihon.feature.habits

import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.RowScope
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import eu.kanade.presentation.manga.components.MangaCover
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Check
import mihon.icons.materialsymbols.rounded.ChevronRight
import tachiyomi.domain.manga.model.asMangaCover
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.util.tvFocusOnEnter

private val Card = Color(0xF5201E28)
private val Track = Color(0xFF2C2A35)
private val Done = Color(0xFF7FE0B4)

/** The reader's end-of-chapter note once a series reached its count for the day: the next row, or keep reading. */
@Composable
fun PlanNudgeSheet(nudge: PlanNudge, onNext: (PlanSeries) -> Unit, onKeepReading: () -> Unit) {
    val title = nudge.series.manga.title
    val next = nudge.next
    Dialog(
        onDismissRequest = onKeepReading,
        properties = DialogProperties(usePlatformDefaultWidth = false),
    ) {
        Box(
            modifier = Modifier
                .fillMaxSize()
                .clickable(onClick = onKeepReading, indication = null, interactionSource = null),
            contentAlignment = Alignment.BottomCenter,
        ) {
            Column(
                modifier = Modifier
                    .tvFocusOnEnter()
                    .navigationBarsPadding()
                    .padding(12.dp)
                    .fillMaxWidth()
                    .clip(RoundedCornerShape(24.dp))
                    .background(Card)
                    .border(1.dp, Color.White.copy(alpha = 0.08f), RoundedCornerShape(24.dp))
                    .clickable(enabled = false, onClick = {})
                    .padding(start = 16.dp, end = 16.dp, top = 18.dp, bottom = 16.dp),
            ) {
                Row(
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(8.dp),
                ) {
                    Icon(
                        MaterialSymbols.Rounded.Check,
                        contentDescription = null,
                        tint = Done,
                        modifier = Modifier.padding(0.dp).height(14.dp),
                    )
                    Text(
                        stringResource(MR.strings.habits_nudge_done),
                        color = Done,
                        fontSize = 12.sp,
                        fontWeight = FontWeight.Bold,
                        letterSpacing = 0.7.sp,
                    )
                }
                Text(
                    text = stringResource(MR.strings.habits_nudge_title, nudge.series.done, title),
                    color = HabitsColors.Text,
                    fontSize = 21.sp,
                    fontWeight = FontWeight.ExtraBold,
                    modifier = Modifier.padding(top = 6.dp),
                )
                Row(
                    modifier = Modifier.padding(top = 12.dp),
                    verticalAlignment = Alignment.CenterVertically,
                    horizontalArrangement = Arrangement.spacedBy(10.dp),
                ) {
                    Box(
                        Modifier
                            .weight(1f)
                            .height(6.dp)
                            .clip(RoundedCornerShape(3.dp))
                            .background(Track),
                    ) {
                        Box(
                            Modifier
                                .fillMaxWidth(
                                    fraction = (nudge.done.toFloat() / nudge.target.coerceAtLeast(1)).coerceIn(0f, 1f),
                                )
                                .height(6.dp)
                                .background(HabitsColors.Amber),
                        )
                    }
                    Text(
                        stringResource(MR.strings.habits_nudge_today, nudge.done, nudge.target),
                        color = HabitsColors.Muted,
                        fontSize = 13.sp,
                    )
                }
                if (next != null) {
                    NudgeButton(
                        onClick = { onNext(next) },
                        background = HabitsColors.Amber,
                        modifier = Modifier.padding(top = 16.dp),
                    ) {
                        MangaCover.Book(data = next.manga.asMangaCover(), modifier = Modifier.height(48.dp))
                        Column(Modifier.weight(1f)) {
                            Text(
                                stringResource(MR.strings.habits_nudge_next),
                                color = HabitsColors.Ink.copy(alpha = 0.7f),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.Bold,
                            )
                            Text(
                                next.manga.title,
                                color = HabitsColors.Ink,
                                fontSize = 16.sp,
                                fontWeight = FontWeight.ExtraBold,
                                maxLines = 1,
                            )
                            Text(
                                stringResource(
                                    MR.strings.habits_nudge_next_detail,
                                    next.next?.name.orEmpty(),
                                    next.target - next.done,
                                    next.target,
                                ),
                                color = HabitsColors.Ink.copy(alpha = 0.75f),
                                fontSize = 12.sp,
                                fontWeight = FontWeight.SemiBold,
                                maxLines = 1,
                            )
                        }
                        Icon(MaterialSymbols.Rounded.ChevronRight, contentDescription = null, tint = HabitsColors.Ink)
                    }
                }
                NudgeButton(
                    onClick = onKeepReading,
                    background = Track,
                    modifier = Modifier.padding(top = 8.dp),
                    center = true,
                ) {
                    Text(
                        stringResource(MR.strings.habits_nudge_keep, title),
                        color = HabitsColors.Text,
                        fontSize = 15.sp,
                        fontWeight = FontWeight.SemiBold,
                        maxLines = 1,
                    )
                }
                Text(
                    stringResource(MR.strings.habits_nudge_footer),
                    color = Color(0xFF8E8E96),
                    fontSize = 12.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier
                        .fillMaxWidth()
                        .padding(top = 10.dp),
                )
            }
        }
    }
}

@Composable
private fun NudgeButton(
    onClick: () -> Unit,
    background: Color,
    modifier: Modifier = Modifier,
    center: Boolean = false,
    content: @Composable RowScope.() -> Unit,
) {
    var focused by remember { mutableStateOf(false) }
    Row(
        modifier = modifier
            .fillMaxWidth()
            .clip(RoundedCornerShape(if (center) 22.dp else 18.dp))
            .background(background)
            .then(
                if (focused) {
                    Modifier.border(3.dp, Color.White, RoundedCornerShape(if (center) 22.dp else 18.dp))
                } else {
                    Modifier
                },
            )
            .onFocusChanged { focused = it.isFocused }
            .clickable(role = Role.Button, onClick = onClick)
            .padding(horizontal = 14.dp, vertical = if (center) 12.dp else 10.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = if (center) Arrangement.Center else Arrangement.spacedBy(12.dp),
        content = content,
    )
}
