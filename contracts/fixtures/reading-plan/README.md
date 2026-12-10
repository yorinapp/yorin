# Reading plan contract

The pure logic and the data of the Reading plan (`docs/reading-plan.md`): a daily goal built from the Binge queue,
the goal streak and the optional reading lock. iOS and Android implement it; desktop has no habits yet (out of
scope). The cases are in `contracts/fixtures/logic-cases.json`, group `readingPlan` (Android reads its copy in
`apps/android/docs/media-fixtures/logic-cases.json`, kept identical).

Times are milliseconds since the epoch. Days are **local dates** (`YYYY-MM-DD`) in the device's time zone; the
cases name the zone (`timeZone`, an IANA id) so the tests don't depend on the machine's.

## Functions

### `dailyCount(raw: Int?) -> Int?`

Cases: `dailyCount`, pairs `[raw, expect]`. A stored count is read as: absent, null or below 1 → `null` (not in
today's plan); above 20 → 20; otherwise itself. The stepper offers 1–20.

### `planProgress(queue, finishedToday) -> PlanProgress`

Cases: `planProgress`, `{name, queue, finishedToday, expect}`.

- `queue`: the Binge queue in order, `[{series: String, dailyCount: Int?, left: Int}]`. `series` is the platform's
  series key, compared as an opaque string. `left` is how many of the series' chapters are unread right now.
- `finishedToday`: `[{series: String, chapter: String}]`, the chapters first finished today (local day), from the
  existing reading-day records; `chapter` is the chapter URL.
- `expect`: `{rows: [{series, done, target}], skipped: [String], done: Int, target: Int, met: Bool}`.

Rules:
1. An entry whose `dailyCount(raw)` is null is not in the plan: no row, not skipped.
2. `done` for a series is the number of **distinct** chapters of that series in `finishedToday`. Chapters of series
   not in the plan count for nothing here (they still count for history and stats).
3. `target = min(dailyCount, done + left)`: a series can't ask for more than it had at the start of the day. When
   `target` is 0 (nothing left and nothing read today) the series is **skipped**: it goes in `skipped`, in queue
   order, and its count leaves the total. A series caught up during the day keeps what was read as its target.
4. A row's `done` is capped at its `target`. Rows are in queue order.
5. `done` and `target` (top level) are the sums over rows.
6. `met = target > 0 && every row's done == target`. Extra chapters of one series never make up for another. An
   empty plan is never met (it neither counts for the streak nor locks).

### `localDay(at, timeZone) -> String`

Cases: `localDay`, `{at, timeZone, expect}`. The local date of an instant. Every "today" in this contract is
`localDay(now, timeZone)`.

### `streak(now, timeZone, metDays) -> {current, longest}`

Cases: `streak`, `{name, now, timeZone, metDays, expect}`. `metDays` are local dates on which the goal was met
(`goalMetOn`), in any order, possibly repeated.

- Dates after today are ignored (another device's clock).
- `current`: the run of consecutive met days ending today, or ending yesterday while today isn't met yet (the
  streak is still alive until today ends). 0 when neither today nor yesterday is met.
- `longest`: the longest run of consecutive met days, today's run included.
- Days are calendar dates, so a 23- or 25-hour day is still one day.

Which days count as met (`goalMetOn`): the dates in `habits_met_days` (below), and in number mode also every day whose
finished-chapter count reaches `habits_daily_goal` (as today). In queue mode past plans can't be recomputed
(the queue and counts change), so a device adds today's date to `habits_met_days` when `planProgress.met` first
becomes true that day, in either mode.

### `lockState(now, lockOn, goalMet, unlockedUntil, inChapter) -> "open" | "locked" | "unlocked"`

Cases: `lockState`, `{name, now, lockOn, goalMet, unlockedUntil, inChapter, expect}`. `goalMet` is today's goal
(number or plan). Checked in this order:
1. `lockOn` false or `goalMet` false → `open`. At local midnight today's goal resets, so the lock lifts.
2. `unlockedUntil` set and `now < unlockedUntil` → `unlocked` (the until is exclusive).
3. `inChapter` → `open`: the lock applies at the **next chapter opened**, never in the middle of one.
4. Otherwise `locked`: opening a manga or novel chapter shows the lock sheet. Video is never locked.

### `unlockUntil(now, timeZone) -> Int`

Cases: `unlockUntil`, `{name, now, timeZone, expect}`. A correct PIN sets `unlockedUntil` to the start of the next
local day: the first instant whose local date is after today's (where midnight is skipped by a clock change, the
first instant of that date). Not `now + 24h`, and not today's start + 24h.

### `pinReset(requestedAt, now) -> {readyAt, ready, remainingMs}`

Cases: `pinReset`, `{name, requestedAt, now, expect}`. Forgot PIN: `readyAt = requestedAt + 86_400_000` (24 real
hours, not the same clock time tomorrow); `ready = now >= readyAt`; `remainingMs = clamp(readyAt - now, 0,
86_400_000)` for the countdown. When ready, the lock turns off and the PIN, `unlockedUntil` and the reset are
cleared.

### `pinValid(pin) -> Bool`

Cases: `pinValid`, pairs `[pin, expect]`. 4 to 6 ASCII digits `0-9`; any other character (letters, spaces,
full-width or Arabic-Indic digits) is invalid.

## Data

Old clients ignore all of this: every value is a new key or a new field, and nothing existing changes shape.

### Daily counts (synced personal data)

The queue itself stays as it is (iOS `personal_binge_queue`, Android `binge_queue`: a JSON array of series keys),
because an older client decoding a changed array would lose the whole queue. The counts are a **separate key** next
to it, a JSON object string from series key to count:

| Platform | Key | Series key |
| --- | --- | --- |
| iOS | `personal_binge_daily_counts` (in `SyncedSettings`, kind `.string`) | `<source>\n<url>` (`SeriesKey`) |
| Android | `binge_daily_counts` | `<source>:<url>` (`seriesKey`) |

```json
{"1001\n/series/alpha": 4, "1001\n/series/beta": 2}
```

- A series without an entry has no count (not in today's plan). Values are read through `dailyCount(raw)`.
- A count whose series isn't in the queue is ignored; writers drop it (removing a series from the queue drops its
  count). Keys are written sorted.
- It syncs the way the queue does (iOS folder sync of settings, the whole value per key, last write wins).

### Backup

Top-level field **7704**, `BackupQueueEntry` (repeated), in queue order; see `docs/media-backup-format.md`. Written
when the queue isn't empty; a restore merges it into the device's queue (a union; counts fill in only where the device
has none). Stock Mihon, J2K and Aniyomi skip it.

### Settings

| Key | Type | Default | Syncs | Meaning |
| --- | --- | --- | --- | --- |
| `habits_goal_mode` | string `number` \| `queue` | `number` | yes | How the daily goal is counted. Any other value reads as `number`. |
| `habits_reading_lock` | bool | `false` | yes | "Stop reading when today's goal is met". |
| `habits_met_days` | string list of `YYYY-MM-DD` | empty | yes | Local dates on which the goal was met (`goalMetOn`). A device that receives it stores the union with its own, sorted; it only grows. |

The existing `habits_daily_goal_enabled` and `habits_daily_goal` keep their meaning: queue mode applies when the goal
is enabled and `habits_goal_mode = queue`. The three new keys sync with the existing habit keys (iOS: add them to
`SyncedSettings` as `.string`, `.bool` and `.strings`). In backups they travel as the existing habit keys do: on Android in Mihon's app-preference backup (field 104), which
also carries `binge_queue` and `binge_daily_counts`; iOS doesn't back up habit settings today. A platform that adds
them to its backup writes them as `ShioriExtras.settings` (7700.5) entries, which other readers skip.

### Device-only (never synced, never backed up, never in a QR transfer)

| What | iOS | Android |
| --- | --- | --- |
| The PIN (4–6 digits) | Keychain | EncryptedSharedPreferences |
| `unlockedUntil` (ms) | `habits_lock_unlocked_until` (not in `SyncedSettings`) | `habits_lock_unlocked_until`, private |
| The forgot-PIN reset's `requestedAt` (ms) | `habits_lock_reset_requested_at` (not in `SyncedSettings`) | `habits_lock_reset_requested_at`, private |

On Android the two timestamps are private preferences (`Preference.privateKey`), so the app-preference backup
(field 104) and the sync leave them out. A device that receives `habits_reading_lock = true` without a PIN of its own
asks to set one the first time it locks (`docs/reading-plan.md`, Behaviour 8).
