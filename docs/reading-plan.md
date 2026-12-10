# Reading plan

A daily reading plan built from the Binge queue: each queued series gets its own chapters-a-day, the daily goal is
their sum, the streak counts days the plan was met, and an optional lock stops reading once it is (a PIN lets you go
on). Everything is off by default. From a Discord suggestion (daily goals, reading queue, streaks).

## What exists

- **Daily goal:** a number of chapters a day, the "today" pill, the reader's "Chapter 7 today · 3 left" note and the
  goal streak (iOS `App/Habits`, Android `mihon/feature/habits`). It is synced.
- **Binge queue:** an ordered list of series with drag-to-reorder and "next in queue" at the end of a series (iOS
  `App/Personal`, Android `mihon/feature/queue`). It is synced as personal data.
- **Longest streak:** computed for Year in review (`Recap.longestStreak`), not shown elsewhere.
- **Desktop:** has none of these (PARITY: "Desktop: stats, habits and recaps" is a separate task), so it is out of
  scope here.

## Behaviour

1. **Plan mode for the goal.** Settings › Reading habits › Daily goal has two choices: **A number** (today's
   behaviour, which counts every chapter finished) or **From my queue**. From my queue makes the goal the sum of the
   queued series' daily counts. Only chapters of those series count, each towards its own series, and at most its
   count. Extra chapters of One Piece don't make up for an unread Punpun.
2. **Per-series count.** Each Binge queue row gets an optional "chapters a day" stepper (1–20, empty = not in today's
   plan). The queue shows "2 / 4 today" per row and the total at the top: "14 / 24 today".
3. **Today.** The existing today pill shows the plan: tapping it opens the queue as today's list, in order, each
   row opening that series at its next chapter. A series with nothing left to read is skipped and its count leaves
   today's total.
4. **Series cap (soft).** When a series reaches its count, the reader's end-of-chapter shows "That's 4 of One Piece
   today" with **Next: Goodnight Punpun** (the next unfinished row) and **Keep reading** (no PIN, just a tap).
5. **Streak.** A day counts when the goal (number or plan) is met. A missed day resets the streak. The pill and the
   habits card show **current** and **longest** streak (longest from the same day records Year in review uses).
6. **Reading lock (optional, off by default).** "Stop reading when today's goal is met".
   - It applies after the goal is met, at the **next chapter opened**, never in the middle of one.
   - Opening any manga or novel chapter shows a full-screen sheet: "Today's reading is done 🎉 · 12-day streak ·
     Back tomorrow", with **Unlock with PIN**.
   - A correct PIN unlocks reading for the rest of that day.
   - The lock lifts at local midnight.
   - Video is not locked. The novel reader is locked too, though novels aren't in the plan.
7. **PIN.**
   - It is set when the lock is turned on: 4–6 digits, entered twice.
   - It is stored on the device only: Keychain on iOS, EncryptedSharedPreferences on Android. It is never synced or
     backed up.
   - Turning the lock off or changing the PIN needs the PIN.
   - Forgot PIN: "Reset" turns the lock off after a 24-hour wait, with a countdown, so the lock still means
     something.
8. **Other devices.** The plan, counts and streak sync. The lock setting syncs, but each device asks for its own PIN
   the first time it locks.

## Layout

**Where it lives:** Settings › **Reading habits**, its own row under Reader, showing "Off" while unused (today the
daily goal is a row in General). The screen opens with an **ⓘ** that explains the three tools in a sheet. With
everything off nothing about habits shows anywhere else. The Binge queue stays in Library (shelf and series menu);
its "chapters a day" steppers show only when the goal is in queue mode.


**Binge queue:**

```
 Binge queue                          Edit
 ┌───────────────────────────────────────┐
 │ Today 14 / 24 · 🔥 12 days (best 30)   │
 │ ▓▓▓▓▓▓▓▓▓▓▓▓░░░░░░░                    │
 └───────────────────────────────────────┘
 1 [cover] One Piece          4 / 4 ✓  ≡
 2 [cover] Goodnight Punpun   2 / 4  −+ ≡
 3 [cover] Usogui             0 / 4  −+ ≡
```

**Lock sheet:** the Yorin moon, "Today's reading is done", the streak and Unlock with PIN, with a numeric keypad that
is D-pad usable on TV.

Boards for the queue, the habits settings, the end-of-chapter nudge and the lock sheet go on the Yorin UI canvas for
approval before any code (YOR-15).

## Logic

These are pure functions, with `logic-cases.json` cases (`readingPlan`) on iOS and Android:
- `planProgress(queue, finishedToday)`: per-series done/target, total, and whether the plan is met. It covers the
  cap per series, skipped series with nothing left, and chapters outside the queue.
- `streak(days, goalMetOn)`: current and longest. The existing streak extends to longest.
- `lockState(now, goalMet, unlockedUntil, lockOn)`: locked, open or unlocked-for-today.

## Data, backup, sync

The contract is `contracts/fixtures/reading-plan/README.md`, with the cases in `logic-cases.json` › `readingPlan`.

- **Chapters a day:** a separate synced key, holding a JSON object from series key to count (iOS
  `personal_binge_daily_counts`, Android `binge_daily_counts`). The queue array itself is unchanged, so older apps
  keep their queue.
- **Days met:** `habits_met_days` syncs the local dates on which the goal was met, merged as a union. The streak
  can't be worked out again once the plan changes.
- **Backup:** top-level field 7704, `BackupQueueEntry {source, url, dailyCount}` in queue order. Restore keeps the
  union of both queues.
- **Settings:** `habits_goal_mode` (`number`/`queue`) and `habits_reading_lock` sync.
- **Device-only:** the PIN, `habits_lock_unlocked_until` and `habits_lock_reset_requested_at`.
- **Edge cases:**
  - A series with fewer chapters left than its count aims for what's left.
  - An empty plan is never met.
  - The lock checks `inChapter`, and never interrupts a chapter.

## Plan

1. Fixtures `readingPlan` (`yorin:contracts-keeper`).
2. Boards for approval: **approved 2026-12-09**, in `docs/design/reading-plan/`.
3. iOS (`yorin:ios-dev`).
4. Android and TV port (`yorin:android-dev`), in parallel once iOS is done.
5. Check: `swift test`, `gradlew check`, device run.

## Out of scope

Desktop, locking video, per-series locks with a PIN, friends or social goals, weekly plans.

## Decisions (2026-12-09)

1. **Novels stay out of the queue and the plan** for now; the lock still covers the novel reader.
2. **Forgot PIN:** a 24-hour wait, no Face ID or passcode override.
3. **Chapters outside the queue don't count towards "From my queue"**; they still count for history and stats.
