package mihon.feature.habits

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.draw.clip
import androidx.compose.ui.semantics.Role
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.theme.card

/** The queue's top card: today's chapters against the plan, the streak and where to continue. */
@Composable
fun PlanHeader(day: DaySnapshot, onContinue: (PlanSeries) -> Unit) {
    val next = day.series.firstOrNull { it.count != null && !it.skipped && it.done < it.target }
    Column(
        modifier = Modifier
            .fillMaxWidth()
            .padding(horizontal = 16.dp)
            .clip(RoundedCornerShape(16.dp))
            .background(MaterialTheme.colorScheme.card)
            .padding(16.dp),
    ) {
        Row(verticalAlignment = Alignment.Top) {
            Column(Modifier.weight(1f)) {
                Text(
                    text = stringResource(MR.strings.habits_queue_today),
                    style = MaterialTheme.typography.labelMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
                Row(verticalAlignment = Alignment.Bottom) {
                    Text(
                        text = "${day.done}",
                        style = MaterialTheme.typography.headlineMedium,
                        fontWeight = FontWeight.ExtraBold,
                    )
                    Text(
                        text = " " + stringResource(MR.strings.habits_queue_of_chapters, day.target),
                        style = MaterialTheme.typography.bodyMedium,
                        color = MaterialTheme.colorScheme.onSurfaceVariant,
                        modifier = Modifier.padding(bottom = 4.dp),
                    )
                }
            }
            Column(horizontalAlignment = Alignment.End) {
                Text(
                    text = "🔥 " + pluralStringResource(
                        MR.plurals.habits_days,
                        day.streak.current,
                        day.streak.current,
                    ),
                    style = MaterialTheme.typography.titleSmall,
                    color = IosColors.Orange,
                )
                Text(
                    text = stringResource(MR.strings.habits_queue_best, day.streak.longest),
                    style = MaterialTheme.typography.bodySmall,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
        }
        Box(
            Modifier
                .padding(top = 12.dp)
                .fillMaxWidth()
                .height(6.dp)
                .clip(CircleShape)
                .background(MaterialTheme.colorScheme.surfaceContainerHighest),
        ) {
            Box(
                Modifier
                    .fillMaxWidth((day.done.toFloat() / day.target.coerceAtLeast(1)).coerceIn(0f, 1f))
                    .height(6.dp)
                    .background(if (day.met) IosColors.Green else MaterialTheme.colorScheme.primary),
            )
        }
        if (next != null) {
            Row(
                modifier = Modifier
                    .padding(top = 12.dp)
                    .fillMaxWidth(),
                verticalAlignment = Alignment.CenterVertically,
            ) {
                Text(
                    text = stringResource(
                        MR.strings.habits_queue_next,
                        listOfNotNull(next.manga.title, next.next?.name).joinToString(", "),
                    ),
                    style = MaterialTheme.typography.bodyMedium,
                    maxLines = 1,
                    overflow = TextOverflow.Ellipsis,
                    modifier = Modifier.weight(1f),
                )
                Text(
                    text = stringResource(MR.strings.habits_queue_continue),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable(role = Role.Button) { onContinue(next) }
                        .padding(horizontal = 10.dp, vertical = 6.dp),
                )
            }
        }
    }
}

/** "IN ORDER" and "Chapters a day" above the rows. */
@Composable
fun PlanListLabel() {
    Row(
        modifier = Modifier
            .fillMaxWidth()
            .padding(start = 32.dp, end = 32.dp, top = 18.dp, bottom = 7.dp),
        horizontalArrangement = Arrangement.SpaceBetween,
    ) {
        Text(
            text = stringResource(MR.strings.habits_queue_in_order),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
        Text(
            text = stringResource(MR.strings.habits_queue_chapters_a_day).uppercase(),
            style = MaterialTheme.typography.bodySmall,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
        )
    }
}

/** Under a row's title: where the series stands today and its chapters-a-day stepper. */
@Composable
fun PlanRowDetail(series: PlanSeries, onCount: (Int?) -> Unit) {
    val dim = if (series.skipped) 0.55f else 1f
    Column(Modifier.alpha(dim)) {
        val sub = when {
            series.count == null -> stringResource(MR.strings.habits_queue_not_in_plan)
            series.skipped -> stringResource(MR.strings.habits_queue_skipped)
            series.reached -> stringResource(MR.strings.habits_queue_done_today)
            else -> series.next?.name?.let { stringResource(MR.strings.habits_queue_next, it) }
        }
        if (sub != null) {
            Text(
                text = sub,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                maxLines = 2,
                overflow = TextOverflow.Ellipsis,
            )
        }
        Row(
            modifier = Modifier.padding(top = 4.dp),
            verticalAlignment = Alignment.CenterVertically,
            horizontalArrangement = Arrangement.spacedBy(10.dp),
        ) {
            if (series.count == null) {
                Text(
                    text = stringResource(MR.strings.habits_queue_set_a_day),
                    style = MaterialTheme.typography.labelLarge,
                    color = MaterialTheme.colorScheme.primary,
                    modifier = Modifier
                        .clip(CircleShape)
                        .clickable(role = Role.Button) { onCount(1) }
                        .padding(horizontal = 4.dp, vertical = 6.dp),
                )
            } else {
                Text(
                    text = when {
                        series.skipped -> "— / ${series.count}"
                        series.reached -> "${series.done} / ${series.target} ✓"
                        else -> "${series.done} / ${series.target}"
                    },
                    style = MaterialTheme.typography.titleSmall,
                    color = if (series.reached) IosColors.Green else MaterialTheme.colorScheme.onSurface,
                )
                CountStepper(
                    value = series.count,
                    range = 0..ReadingPlan.MAX_DAILY_COUNT,
                    onChange = { onCount(it.takeIf { count -> count > 0 }) },
                    decreaseDescription = stringResource(MR.strings.habits_queue_fewer),
                    increaseDescription = stringResource(MR.strings.habits_queue_more),
                )
            }
        }
    }
}
