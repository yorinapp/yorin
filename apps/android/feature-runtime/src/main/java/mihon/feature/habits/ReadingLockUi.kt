package mihon.feature.habits

import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathOperation
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.Stroke
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.delay
import mihon.app.di.appGraph
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.i18n.pluralStringResource
import tachiyomi.presentation.core.i18n.stringResource

/**
 * Covers a reader with the lock sheet when opening a chapter while the lock is on and today's goal is met. It
 * checks again whenever the open chapter changes, never in the middle of one.
 */
@Composable
fun ReadingLockGate(chapterKey: Any?, onClose: () -> Unit, onLockedChanged: (Boolean) -> Unit = {}) {
    val graph = LocalContext.current.appGraph
    val lock = graph.readingLock
    var locked by remember { mutableStateOf(false) }
    val day by produceState<DaySnapshot?>(null, locked) { if (locked) value = graph.readingPlanCenter.snapshot() }
    LaunchedEffect(locked) { onLockedChanged(locked) }
    LaunchedEffect(chapterKey) {
        if (!locked && lock.stateNow() == ReadingPlan.Lock.Locked) locked = true
    }
    if (locked) {
        ReadingLockSheet(
            lock = lock,
            day = day,
            onUnlocked = { locked = false },
            onClose = onClose,
        )
    }
}

private enum class PinStep { Enter, Set, Confirm }

/** The full-screen "Today's reading is done" sheet with the PIN keypad. */
@Composable
fun ReadingLockSheet(lock: ReadingLock, day: DaySnapshot?, onUnlocked: () -> Unit, onClose: () -> Unit) {
    var step by remember { mutableStateOf(if (lock.hasPin) PinStep.Enter else PinStep.Set) }
    var pin by remember { mutableStateOf("") }
    var first by remember { mutableStateOf("") }
    var error by remember { mutableStateOf<Int?>(null) }
    var forgot by remember { mutableStateOf(false) }
    var reset by remember { mutableStateOf(lock.reset()) }

    BackHandler(onBack = if (forgot) ({ forgot = false }) else onClose)

    LaunchedEffect(reset) {
        while (reset != null) {
            if (reset?.ready == true) {
                lock.applyPendingReset()
                onUnlocked()
                return@LaunchedEffect
            }
            delay(1_000)
            reset = lock.reset()
        }
    }

    fun submit() {
        error = null
        when (step) {
            PinStep.Enter -> if (lock.unlock(pin)) onUnlocked() else error = 1
            PinStep.Set -> if (ReadingPlan.pinValid(pin)) {
                first = pin
                step = PinStep.Confirm
            }
            PinStep.Confirm -> if (pin == first && lock.setPin(first)) {
                lock.grantToday()
                onUnlocked()
            } else {
                error = 2
                step = PinStep.Set
            }
        }
        pin = ""
    }

    Box(
        modifier = Modifier
            .fillMaxSize()
            .background(
                Brush.radialGradient(
                    listOf(GlowTop, HabitsColors.Night),
                    center = Offset(500f, 700f),
                    radius = 1600f,
                ),
            )
            .pointerInput(Unit) { detectTapGestures { } },
    ) {
        Column(
            modifier = Modifier
                .fillMaxSize()
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp, vertical = 32.dp),
            horizontalAlignment = Alignment.CenterHorizontally,
        ) {
            Spacer(Modifier.height(32.dp))
            MoonRing(modifier = Modifier.size(84.dp))
            Text(
                text = stringResource(MR.strings.habits_lock_title),
                color = HabitsColors.Text,
                fontSize = 26.sp,
                fontWeight = FontWeight.ExtraBold,
                textAlign = TextAlign.Center,
                modifier = Modifier.padding(top = 20.dp),
            )
            if (day != null) {
                Text(
                    text = stringResource(MR.strings.habits_lock_progress, day.done, day.target),
                    color = HabitsColors.Muted,
                    fontSize = 15.sp,
                    modifier = Modifier.padding(top = 6.dp),
                )
                if (day.streak.current > 0) {
                    Text(
                        text = "🔥 " + pluralStringResource(
                            MR.plurals.habits_lock_streak,
                            day.streak.current,
                            day.streak.current,
                        ),
                        color = HabitsColors.Amber,
                        fontSize = 14.sp,
                        fontWeight = FontWeight.Bold,
                        modifier = Modifier
                            .padding(top = 14.dp)
                            .clip(RoundedCornerShape(16.dp))
                            .background(HabitsColors.Amber.copy(alpha = 0.12f))
                            .padding(horizontal = 14.dp, vertical = 7.dp),
                    )
                }
            }
            if (forgot) {
                ForgotPinContent(lock = lock, reset = reset, onChange = { reset = lock.reset() })
            } else {
                val prompt = when (step) {
                    PinStep.Enter -> MR.strings.habits_lock_prompt
                    PinStep.Set -> MR.strings.habits_lock_set_prompt
                    PinStep.Confirm -> MR.strings.habits_pin_confirm_title
                }
                Text(
                    text = error?.let {
                        stringResource(if (it == 1) MR.strings.habits_pin_wrong else MR.strings.habits_pin_mismatch)
                    } ?: stringResource(prompt),
                    color = if (error != null) HabitsColors.Amber else Hint,
                    fontSize = 13.sp,
                    textAlign = TextAlign.Center,
                    modifier = Modifier.padding(top = 34.dp),
                )
                PinPad(
                    pin = pin,
                    onPinChange = {
                        error = null
                        pin = it
                    },
                    onSubmit = ::submit,
                    modifier = Modifier.padding(top = 12.dp),
                )
            }
            Row(
                modifier = Modifier
                    .width(300.dp)
                    .padding(top = 18.dp),
                horizontalArrangement = Arrangement.SpaceBetween,
            ) {
                LockLink(stringResource(MR.strings.action_close), HabitsColors.Muted, onClose)
                if (step == PinStep.Enter) {
                    LockLink(
                        text = stringResource(MR.strings.habits_lock_forgot),
                        color = HabitsColors.Amber,
                        onClick = { forgot = !forgot },
                    )
                }
            }
        }
    }
}

private val GlowTop = Color(0xFF2A2233)
private val Hint = Color(0xFF8E8E96)
private val MoonTrack = Color(0xFF2C2A35)

@Composable
private fun LockLink(text: String, color: Color, onClick: () -> Unit) {
    Text(
        text = text,
        color = color,
        fontSize = 14.sp,
        fontWeight = FontWeight.SemiBold,
        modifier = Modifier
            .clip(RoundedCornerShape(8.dp))
            .clickable(onClick = onClick)
            .padding(horizontal = 8.dp, vertical = 10.dp),
    )
}

/** The Forgot PIN explanation, the button that starts the 24-hour wait and its countdown. */
@Composable
private fun ForgotPinContent(lock: ReadingLock, reset: ReadingPlan.PinReset?, onChange: () -> Unit) {
    Column(horizontalAlignment = Alignment.CenterHorizontally, modifier = Modifier.padding(top = 34.dp)) {
        Text(
            text = stringResource(MR.strings.habits_reset_title),
            color = HabitsColors.Text,
            fontSize = 18.sp,
            fontWeight = FontWeight.Bold,
        )
        Text(
            text = stringResource(MR.strings.habits_reset_body),
            color = HabitsColors.Muted,
            fontSize = 14.sp,
            textAlign = TextAlign.Center,
            modifier = Modifier.padding(top = 8.dp),
        )
        if (reset != null) {
            val minutes = (reset.remainingMs / 60_000).toInt()
            Text(
                text = stringResource(MR.strings.habits_reset_countdown, minutes / 60, minutes % 60),
                color = HabitsColors.Amber,
                fontSize = 15.sp,
                fontWeight = FontWeight.Bold,
                modifier = Modifier.padding(top = 14.dp),
            )
        }
        LockLink(
            text = stringResource(
                if (reset == null) MR.strings.habits_reset_start else MR.strings.habits_reset_cancel,
            ),
            color = HabitsColors.Amber,
            onClick = {
                if (reset == null) lock.requestReset() else lock.cancelReset()
                onChange()
            },
        )
    }
}

/** The Yorin moon inside a full progress ring. */
@Composable
fun MoonRing(modifier: Modifier = Modifier) {
    Canvas(modifier = modifier) {
        val unit = size.minDimension / 88f
        val stroke = 10f * unit
        val arcSize = Size(68f * unit, 68f * unit)
        val topLeft = Offset(10f * unit, 10f * unit)
        drawArc(
            MoonTrack,
            0f,
            360f,
            false,
            topLeft,
            arcSize,
            style = Stroke(stroke),
        )
        drawArc(
            HabitsColors.Amber,
            -90f,
            360f,
            false,
            topLeft,
            arcSize,
            style = Stroke(stroke, cap = StrokeCap.Round),
        )
        val full = Path().apply { addOval(Rect(Offset(43f * unit, 45f * unit), 15f * unit)) }
        val bite = Path().apply { addOval(Rect(Offset(51f * unit, 39f * unit), 13f * unit)) }
        val moon = Path.combine(PathOperation.Difference, full, bite)
        drawPath(moon, HabitsColors.Amber)
    }
}
