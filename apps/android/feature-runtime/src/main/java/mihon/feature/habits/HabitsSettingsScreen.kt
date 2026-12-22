package mihon.feature.habits

import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Button
import androidx.compose.material3.ButtonDefaults
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import cafe.adriel.voyager.navigator.LocalNavigator
import cafe.adriel.voyager.navigator.currentOrThrow
import dev.icerock.moko.resources.StringResource
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.components.AppBarActions
import eu.kanade.presentation.util.Screen
import kotlinx.collections.immutable.persistentListOf
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import mihon.feature.queue.BingeQueueScreen
import mihon.icons.materialsymbols.MaterialSymbols
import mihon.icons.materialsymbols.rounded.Info
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.AdaptiveSheet
import tachiyomi.presentation.core.components.GroupedDivider
import tachiyomi.presentation.core.components.GroupedRow
import tachiyomi.presentation.core.components.GroupedSwitchRow
import tachiyomi.presentation.core.components.IosSwitch
import tachiyomi.presentation.core.components.SegmentedPicker
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource
import tachiyomi.presentation.core.theme.GroupedListPadding
import tachiyomi.presentation.core.theme.GroupedSection
import tachiyomi.presentation.core.theme.GroupedSectionFooter
import tachiyomi.presentation.core.theme.IosColors
import tachiyomi.presentation.core.util.collectAsState

/** Settings › Reading habits: the daily goal (a number or the queue's plan), the streak and the reading lock. */
object SettingsHabitsScreen : Screen() {

    @Composable
    override fun Content() {
        val navigator = LocalNavigator.currentOrThrow
        val graph = LocalContext.current.appGraph
        val preferences = remember { graph.habitsPreferences }
        val lock = remember { graph.readingLock }
        val goalEnabled by preferences.dailyGoalEnabled.collectAsState()
        val mode by preferences.goalMode.collectAsState()
        val goal by preferences.dailyGoal.collectAsState()
        val toast by preferences.chapterToast.collectAsState()
        val lockOn by preferences.readingLock.collectAsState()
        val day by remember { graph.readingPlanCenter.subscribe() }.collectAsStateWithLifecycle(initialValue = null)
        var showInfo by remember { mutableStateOf(false) }
        var pinFlow by remember { mutableStateOf<PinFlow?>(null) }
        var showForgot by remember { mutableStateOf(false) }

        Scaffold(
            topBar = { scrollBehavior ->
                AppBar(
                    title = stringResource(MR.strings.habits_pref_group),
                    navigateUp = navigator::pop,
                    scrollBehavior = scrollBehavior,
                    actions = {
                        AppBarActions(
                            persistentListOf(
                                AppBar.Action(
                                    title = stringResource(MR.strings.habits_info_button),
                                    icon = MaterialSymbols.Rounded.Info,
                                    onClick = { showInfo = true },
                                ),
                            ),
                        )
                    },
                )
            },
        ) { padding ->
            LazyColumn(
                contentPadding = PaddingValues(
                    top = padding.calculateTopPadding() + 8.dp,
                    bottom = padding.calculateBottomPadding() + GroupedListPadding.calculateBottomPadding(),
                ),
            ) {
                if (!goalEnabled) {
                    item { OffContent(onGoal = { preferences.dailyGoalEnabled.set(true) }, lockOn = lockOn) }
                    return@LazyColumn
                }
                item {
                    GroupedSection(header = stringResource(MR.strings.habits_pref_goal)) {
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.habits_pref_goal),
                            checked = true,
                            onCheckedChange = { preferences.dailyGoalEnabled.set(it) },
                        )
                        GroupedDivider(startInset = 16.dp)
                        Column(Modifier.padding(horizontal = 16.dp, vertical = 10.dp)) {
                            SegmentedPicker(
                                options = listOf(
                                    stringResource(MR.strings.habits_goal_number),
                                    stringResource(MR.strings.habits_goal_queue),
                                ),
                                selectedIndex = if (mode == ReadingPlan.MODE_QUEUE) 1 else 0,
                                onSelect = {
                                    preferences.goalMode.set(
                                        if (it == 1) ReadingPlan.MODE_QUEUE else ReadingPlan.MODE_NUMBER,
                                    )
                                },
                            )
                            if (mode == ReadingPlan.MODE_QUEUE) {
                                Text(
                                    text = stringResource(MR.strings.habits_goal_queue_info),
                                    style = MaterialTheme.typography.bodySmall,
                                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                                    modifier = Modifier.padding(top = 8.dp),
                                )
                            }
                        }
                        GroupedDivider(startInset = 16.dp)
                        if (mode == ReadingPlan.MODE_QUEUE) {
                            val plan = day
                            val inPlan = plan?.series.orEmpty().filter { it.count != null && !it.skipped }
                            GroupedRow(
                                title = stringResource(MR.strings.habits_plan_title),
                                value = plan?.let {
                                    stringResource(
                                        MR.strings.habits_plan_summary,
                                        pluralStringResource(MR.plurals.friends_chapters, it.target, it.target),
                                        pluralStringResource(MR.plurals.habits_plan_series, inPlan.size, inPlan.size),
                                    )
                                },
                                onClick = { navigator.push(BingeQueueScreen()) },
                            )
                        } else {
                            GroupedRow(
                                title = stringResource(MR.strings.habits_pref_goal_count),
                                chevron = false,
                                trailing = {
                                    CountStepper(
                                        value = goal,
                                        range = 1..30,
                                        onChange = { preferences.dailyGoal.set(it) },
                                        decreaseDescription = stringResource(MR.strings.habits_queue_fewer),
                                        increaseDescription = stringResource(MR.strings.habits_queue_more),
                                    )
                                },
                            )
                        }
                        GroupedDivider(startInset = 16.dp)
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.habits_show_progress),
                            subtitle = stringResource(MR.strings.habits_show_progress_summary),
                            checked = toast,
                            onCheckedChange = { preferences.chapterToast.set(it) },
                        )
                    }
                }
                item {
                    val streak = day?.streak ?: ReadingPlan.Streak(0, 0)
                    GroupedSection(header = stringResource(MR.strings.habits_streak_header)) {
                        GroupedRow(
                            title = stringResource(MR.strings.habits_streak_current),
                            value = pluralStringResource(MR.plurals.habits_days, streak.current, streak.current),
                            chevron = false,
                        )
                        GroupedDivider(startInset = 16.dp)
                        GroupedRow(
                            title = stringResource(MR.strings.habits_streak_best),
                            value = pluralStringResource(MR.plurals.habits_days, streak.longest, streak.longest),
                            chevron = false,
                        )
                    }
                }
                item {
                    GroupedSection(
                        header = stringResource(MR.strings.habits_lock_header),
                        footer = stringResource(MR.strings.habits_lock_footer),
                    ) {
                        GroupedSwitchRow(
                            title = stringResource(MR.strings.habits_lock_toggle),
                            subtitle = stringResource(MR.strings.habits_lock_toggle_summary),
                            checked = lockOn,
                            onCheckedChange = { on ->
                                pinFlow = when {
                                    on -> PinFlow.TurnOn
                                    lock.hasPin -> PinFlow.TurnOff
                                    else -> null.also { preferences.readingLock.set(false) }
                                }
                            },
                        )
                        if (lockOn) {
                            GroupedDivider(startInset = 16.dp)
                            GroupedRow(
                                title = stringResource(MR.strings.habits_lock_change_pin),
                                onClick = { pinFlow = if (lock.hasPin) PinFlow.Change else PinFlow.TurnOn },
                            )
                            GroupedDivider(startInset = 16.dp)
                            GroupedRow(
                                title = stringResource(MR.strings.habits_lock_forgot),
                                chevron = false,
                                titleColor = IosColors.Red,
                                onClick = { showForgot = true },
                            )
                        }
                    }
                }
            }
        }

        if (showInfo) HabitsInfoSheet(onDismissRequest = { showInfo = false })
        pinFlow?.let { flow ->
            PinSheet(flow = flow, lock = lock, preferences = preferences, onDismissRequest = { pinFlow = null })
        }
        if (showForgot) ForgotPinSheet(lock = lock, onDismissRequest = { showForgot = false })
    }
}

/** Everything off: the three tools and what they do, with the goal's switch to start. */
@Composable
private fun OffContent(onGoal: () -> Unit, lockOn: Boolean) {
    Column {
        Text(
            text = stringResource(MR.strings.habits_off_intro),
            style = MaterialTheme.typography.bodyMedium,
            color = MaterialTheme.colorScheme.onSurfaceVariant,
            modifier = Modifier.padding(horizontal = 32.dp, vertical = 8.dp),
        )
        GroupedSection(modifier = Modifier.padding(top = 8.dp)) {
            OffTool(
                badge = "7",
                tint = HabitsColors.Amber,
                title = stringResource(MR.strings.habits_pref_goal),
                detail = stringResource(MR.strings.habits_off_goal_detail),
                checked = false,
                onCheckedChange = { onGoal() },
            )
            GroupedDivider(startInset = 16.dp)
            OffTool(
                badge = "12",
                tint = Orange,
                title = stringResource(MR.strings.habits_streak_header),
                detail = stringResource(MR.strings.habits_off_streak_detail),
                checked = false,
                onCheckedChange = { onGoal() },
            )
            GroupedDivider(startInset = 16.dp)
            OffTool(
                badge = "PIN",
                tint = Blue,
                title = stringResource(MR.strings.habits_lock_header),
                detail = stringResource(MR.strings.habits_off_lock_detail),
                checked = lockOn,
                enabled = false,
                onCheckedChange = {},
            )
        }
        GroupedSectionFooter(stringResource(MR.strings.habits_off_footer))
    }
}

private val Orange = Color(0xFFFF9A6A)
private val Blue = Color(0xFF8FB3FF)

@Composable
private fun OffTool(
    badge: String,
    tint: Color,
    title: String,
    detail: String,
    checked: Boolean,
    onCheckedChange: (Boolean) -> Unit,
    enabled: Boolean = true,
) {
    Row(
        modifier = Modifier.padding(horizontal = 16.dp, vertical = 12.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        ToolBadge(badge, tint)
        Column(Modifier.weight(1f)) {
            Text(title, style = MaterialTheme.typography.bodyLarge, fontWeight = FontWeight.SemiBold)
            Text(
                detail,
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
        }
        IosSwitch(
            checked = checked,
            onCheckedChange = if (enabled) onCheckedChange else null,
            enabled = enabled,
        )
    }
}

/** The ⓘ sheet: the three tools in order. */
@Composable
fun HabitsInfoSheet(onDismissRequest: () -> Unit) {
    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(
            Modifier.padding(horizontal = 20.dp, vertical = 20.dp),
            verticalArrangement = Arrangement.spacedBy(16.dp),
        ) {
            Column {
                Text(stringResource(MR.strings.habits_info_title), style = MaterialTheme.typography.headlineSmall)
                Text(
                    stringResource(MR.strings.habits_info_subtitle),
                    style = MaterialTheme.typography.bodyMedium,
                    color = MaterialTheme.colorScheme.onSurfaceVariant,
                )
            }
            InfoStep(
                "1",
                HabitsColors.Amber,
                MR.strings.habits_info_goal_title,
                MR.strings.habits_info_goal_body,
                MR.strings.habits_info_goal_example,
            )
            InfoStep(
                "2",
                Orange,
                MR.strings.habits_info_streak_title,
                MR.strings.habits_info_streak_body,
                MR.strings.habits_info_streak_example,
            )
            InfoStep(
                "3",
                Blue,
                MR.strings.habits_info_lock_title,
                MR.strings.habits_info_lock_body,
                MR.strings.habits_info_lock_example,
            )
            Text(
                stringResource(MR.strings.habits_info_footer),
                style = MaterialTheme.typography.bodySmall,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
            )
            Button(
                onClick = onDismissRequest,
                modifier = Modifier.fillMaxWidth(),
                colors = ButtonDefaults.buttonColors(),
            ) { Text(stringResource(MR.strings.habits_info_got_it)) }
        }
    }
}

@Composable
private fun InfoStep(
    number: String,
    tint: Color,
    title: StringResource,
    body: StringResource,
    example: StringResource,
) {
    Row(horizontalArrangement = Arrangement.spacedBy(12.dp)) {
        ToolBadge(number, tint)
        Column(verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Text(stringResource(title), style = MaterialTheme.typography.titleMedium)
            Text(stringResource(body), style = MaterialTheme.typography.bodyMedium)
            Text(stringResource(example), style = MaterialTheme.typography.labelLarge, color = tint)
        }
    }
}

enum class PinFlow { TurnOn, TurnOff, Change }

/** Sets, checks or changes the PIN, with the keypad: turning the lock on asks twice, turning it off asks once. */
@Composable
private fun PinSheet(
    flow: PinFlow,
    lock: ReadingLock,
    preferences: HabitsPreferences,
    onDismissRequest: () -> Unit,
) {
    val verifyFirst = flow != PinFlow.TurnOn && lock.hasPin
    var verified by remember { mutableStateOf(!verifyFirst) }
    var first by remember { mutableStateOf<String?>(null) }
    var pin by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<StringResource?>(null) }
    val title = when {
        !verified -> MR.strings.habits_pin_enter
        first != null -> MR.strings.habits_pin_confirm_title
        flow == PinFlow.Change -> MR.strings.habits_pin_new
        else -> MR.strings.habits_pin_set_title
    }

    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(
            modifier = Modifier.padding(horizontal = 20.dp, vertical = 24.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Text(stringResource(title), style = MaterialTheme.typography.headlineSmall)
            Text(
                text = stringResource(error ?: MR.strings.habits_pin_set_body).takeIf {
                    verified || error != null
                }.orEmpty(),
                style = MaterialTheme.typography.bodyMedium,
                color = if (error !=
                    null
                ) {
                    MaterialTheme.colorScheme.error
                } else {
                    MaterialTheme.colorScheme.onSurfaceVariant
                },
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(top = 4.dp, bottom = 24.dp),
            )
            PinPad(
                pin = pin,
                onPinChange = {
                    error = null
                    pin = it
                },
                onSubmit = {
                    val entered = pin
                    pin = ""
                    when {
                        !verified -> if (lock.verify(entered)) {
                            if (flow == PinFlow.TurnOff) {
                                lock.turnOff(entered)
                                onDismissRequest()
                            } else {
                                verified = true
                            }
                        } else {
                            error = MR.strings.habits_pin_wrong
                        }
                        first == null -> first = entered
                        entered == first && lock.setPin(entered) -> {
                            preferences.readingLock.set(true)
                            onDismissRequest()
                        }
                        else -> {
                            error = MR.strings.habits_pin_mismatch
                            first = null
                        }
                    }
                },
                contentColor = MaterialTheme.colorScheme.onSurface,
                accent = MaterialTheme.colorScheme.primary,
            )
            TextButton(onClick = onDismissRequest, modifier = Modifier.padding(top = 8.dp)) {
                Text(stringResource(MR.strings.action_cancel))
            }
        }
    }
}

/** Forgot PIN: turns the lock off after a 24-hour wait, with a countdown. */
@Composable
private fun ForgotPinSheet(lock: ReadingLock, onDismissRequest: () -> Unit) {
    var reset by remember { mutableStateOf(lock.reset()) }
    LaunchedEffect(reset) {
        while (reset != null) {
            if (reset?.ready == true) {
                lock.applyPendingReset()
                onDismissRequest()
                return@LaunchedEffect
            }
            delay(1_000)
            reset = lock.reset()
        }
    }
    AdaptiveSheet(onDismissRequest = onDismissRequest) {
        Column(
            modifier = Modifier.padding(20.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
            verticalArrangement = Arrangement.spacedBy(8.dp),
        ) {
            Text(stringResource(MR.strings.habits_reset_title), style = MaterialTheme.typography.headlineSmall)
            Text(
                stringResource(MR.strings.habits_reset_body),
                style = MaterialTheme.typography.bodyMedium,
                color = MaterialTheme.colorScheme.onSurfaceVariant,
                textAlign = TextAlign.Center,
            )
            reset?.let {
                val minutes = (it.remainingMs / 60_000).toInt()
                Text(
                    stringResource(MR.strings.habits_reset_countdown, minutes / 60, minutes % 60),
                    style = MaterialTheme.typography.titleMedium,
                    color = MaterialTheme.colorScheme.primary,
                )
            }
            Spacer(Modifier.height(8.dp))
            Button(
                onClick = {
                    if (reset == null) lock.requestReset() else lock.cancelReset()
                    reset = lock.reset()
                },
                modifier = Modifier.fillMaxWidth(),
            ) {
                Text(
                    stringResource(
                        if (reset ==
                            null
                        ) {
                            MR.strings.habits_reset_start
                        } else {
                            MR.strings.habits_reset_cancel
                        },
                    ),
                )
            }
        }
    }
}
