package mihon.feature.habits

import dev.zacsweers.metro.AppScope
import dev.zacsweers.metro.Inject
import dev.zacsweers.metro.SingleIn
import tachiyomi.core.common.preference.Preference
import tachiyomi.core.common.preference.PreferenceStore

@Inject
@SingleIn(AppScope::class)
class HabitsPreferences(preferenceStore: PreferenceStore) {

    val dailyGoalEnabled: Preference<Boolean> = preferenceStore.getBoolean("habits_daily_goal_enabled", false)

    /** Chapters a day. */
    val dailyGoal: Preference<Int> = preferenceStore.getInt("habits_daily_goal", 5)

    /** [ReadingPlan.MODE_NUMBER] counts every chapter finished, [ReadingPlan.MODE_QUEUE] the plan from the Binge queue. */
    val goalMode: Preference<String> = preferenceStore.getString("habits_goal_mode", ReadingPlan.MODE_NUMBER)

    /** "Stop reading when today's goal is met". */
    val readingLock: Preference<Boolean> = preferenceStore.getBoolean("habits_reading_lock", false)

    /** Local dates (`2026-12-09`) the goal was met, which only grow: a past plan can't be worked out again. */
    val metDays: Preference<Set<String>> = preferenceStore.getStringSet("habits_met_days", emptySet())

    /** When a PIN unlock ends (epoch ms). Private, so it stays on this device. */
    val lockUnlockedUntil: Preference<Long> =
        preferenceStore.getLong(Preference.privateKey("habits_lock_unlocked_until"), 0L)

    /** When "Forgot PIN" was asked (epoch ms), 0 when not. Private, so it stays on this device. */
    val lockResetRequestedAt: Preference<Long> =
        preferenceStore.getLong(Preference.privateKey("habits_lock_reset_requested_at"), 0L)

    /** The reader's "Chapter 7 today · 3 left to goal" toast when a chapter is finished. */
    val chapterToast: Preference<Boolean> = preferenceStore.getBoolean("habits_chapter_toast", true)

    /** Active reader seconds per local day, as [ReadingSeconds] encodes them. */
    val readingSeconds: Preference<String> = preferenceStore.getString("habits_reading_seconds", "")

    /** Catch-up banners hidden with "Hide", as [CatchUp.hideKey]s. */
    val hiddenCatchUps: Preference<Set<String>> = preferenceStore.getStringSet("habits_hidden_catch_ups", emptySet())
}

/** The goal counts the queue's plan, not a number. */
fun HabitsPreferences.isPlanMode(): Boolean = dailyGoalEnabled.get() && goalMode.get() == ReadingPlan.MODE_QUEUE
