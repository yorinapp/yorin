package mihon.feature.habits

import android.os.Bundle
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.ui.platform.LocalContext
import cafe.adriel.voyager.core.screen.Screen
import eu.kanade.presentation.components.AppBar
import eu.kanade.presentation.more.settings.screen.SettingsMainScreen
import eu.kanade.presentation.util.DefaultNavigatorScreenTransition
import eu.kanade.presentation.util.LocalBackPress
import eu.kanade.tachiyomi.ui.base.activity.BaseActivity
import eu.kanade.tachiyomi.ui.main.mobileRouteRegistry
import eu.kanade.tachiyomi.util.view.setComposeContent
import mihon.app.di.appGraph
import mihon.feature.queue.ReorderableSeriesList
import tachiyomi.domain.chapter.model.Chapter
import tachiyomi.domain.manga.model.Manga
import tachiyomi.i18n.MR
import tachiyomi.presentation.core.components.material.Scaffold
import tachiyomi.presentation.core.i18n.stringResource
import yorin.shell.mobile.MobileNavigationRoot
import java.time.LocalDate

/**
 * Debug only: the Reading plan's screens on sample data, since they need a day of reading to appear. Extras:
 * `state` is `settings-off`, `settings-root`, `settings-on` (the real Settings screen; sets the habit preferences and PIN 1234 and
 * seeds a 12-day streak), `queue`, `nudge` or `lock`; `reset` switches the habits off and clears the seed.
 *
 * adb shell am start -n app.yorin.friends.debug/mihon.feature.habits.HabitsPreviewActivity --es state lock
 */
class HabitsPreviewActivity : BaseActivity() {

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val preferences = appGraph.habitsPreferences
        val lock = appGraph.readingLock
        val state = intent.getStringExtra("state") ?: "settings-off"
        val root = when (state) {
            "settings-off", "reset" -> {
                preferences.dailyGoalEnabled.set(false)
                preferences.goalMode.set(ReadingPlan.MODE_NUMBER)
                preferences.readingLock.set(false)
                preferences.metDays.set(emptySet())
                lock.turnOff(PIN)
                preferences.lockResetRequestedAt.set(0L)
                preferences.lockUnlockedUntil.set(0L)
                if (state == "reset") {
                    finish()
                    return
                }
                SettingsHabitsScreen
            }
            "settings-root" -> SettingsMainScreen
            "settings-on" -> {
                seed()
                SettingsHabitsScreen
            }
            "queue", "nudge" -> SamplePreview(state)
            "lock" -> {
                seed()
                SamplePreview(state)
            }
            else -> return
        }
        setComposeContent {
            CompositionLocalProvider(LocalBackPress provides ::finish) {
                MobileNavigationRoot(root, mobileRouteRegistry) { navigator ->
                    DefaultNavigatorScreenTransition(navigator = navigator)
                }
            }
        }
    }

    private fun seed() {
        val preferences = appGraph.habitsPreferences
        preferences.dailyGoalEnabled.set(true)
        preferences.goalMode.set(ReadingPlan.MODE_QUEUE)
        preferences.metDays.set((0L..11L).map { LocalDate.now().minusDays(it).toString() }.toSet())
        val lock = appGraph.readingLock
        if (!lock.hasPin) lock.setPin(PIN)
        preferences.readingLock.set(true)
        preferences.lockUnlockedUntil.set(0L)
    }

    private companion object {
        const val PIN = "1234"
    }
}

private class SamplePreview(private val state: String) : Screen {
    @Composable
    override fun Content() {
        when (state) {
            "queue" -> QueuePreview()
            "nudge" -> {
                PlanNudgeSheet(
                    nudge = PlanNudge(
                        series = series(0, "One Piece", 4, 4, "Chapter 1092"),
                        next = series(1, "Goodnight Punpun", 4, 2, "Chapter 41"),
                        done = 8,
                        target = 11,
                    ),
                    onNext = {},
                    onKeepReading = {},
                )
            }
            "lock" -> {
                ReadingLockSheet(
                    lock = LocalContext.current.appGraph.readingLock,
                    day = DaySnapshot(
                        enabled = true,
                        planMode = true,
                        done = 11,
                        target = 11,
                        met = true,
                        streak = ReadingPlan.Streak(13, 30),
                        series = emptyList(),
                        reads = emptyList(),
                    ),
                    onUnlocked = {},
                    onClose = requireNotNull(LocalBackPress.current),
                )
            }
        }
    }

    private fun series(id: Long, title: String, count: Int?, done: Int, next: String?, skipped: Boolean = false) =
        PlanSeries(
            manga = Manga.create().copy(id = id, title = title, url = "/$id", source = 1),
            count = count,
            done = done,
            target = if (skipped) 0 else count ?: 0,
            skipped = skipped,
            next = next?.let { Chapter.create().copy(id = id, name = it) },
        )

    @Composable
    private fun QueuePreview() {
        val series = listOf(
            series(0, "One Piece", 4, 4, "Chapter 1093"),
            series(1, "Goodnight Punpun", 4, 2, "Chapter 41"),
            series(2, "Usogui", 3, 0, "Chapter 112"),
            series(3, "Vagabond", 2, 0, null, skipped = true),
            series(4, "Blue Period", null, 0, "Chapter 9"),
        )
        val day = DaySnapshot(
            enabled = true,
            planMode = true,
            done = 6,
            target = 11,
            met = false,
            streak = ReadingPlan.Streak(12, 30),
            series = series,
            reads = emptyList(),
        )
        val byId = series.associateBy { it.manga.id }
        Scaffold(
            topBar = {
                AppBar(title = stringResource(MR.strings.binge_queue_title), navigateUp = LocalBackPress.current)
            },
        ) { padding ->
            ReorderableSeriesList(
                entries = series.map { it.manga },
                padding = padding,
                onMove = { _, _ -> },
                onRemove = {},
                onOpen = {},
                header = {
                    item { PlanHeader(day, onContinue = {}) }
                    item { PlanListLabel() }
                },
                detail = { manga -> byId[manga.id]?.let { PlanRowDetail(it, onCount = {}) } },
            )
        }
    }
}
