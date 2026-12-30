# Localization (Weblate)

Yorin's UI strings are Flutter ARB messages, translated in Weblate. `flutter gen-l10n` (run by every build, since
`pubspec.yaml` has `generate: true`; settings in `l10n.yaml`) turns them into `L10n` in `app_localizations*.dart`
here. The generated Dart files are committed; do not edit them.

| File | Who edits it |
| --- | --- |
| `parts/<area>.arb` | Developers: the English source, one file per area (below) |
| `app_en.arb` | Nobody by hand: `dart run tool/merge_arb.dart` writes it from the parts; Weblate's template |
| `app_<lang>.arb` | Weblate (translators) |
| `app_localizations*.dart` | `flutter gen-l10n` |

## Parts and key prefixes

| Part | Key prefixes |
| --- | --- |
| `common.arb` | `common`: words every area shares (Done, Cancel, OK, Retry, ...) |
| `core.arb` | `core`: the app shell, design widgets, data, domain, sources, onboarding |
| `account.arb` | `account`, `servers`, `tracking`, `habits`, `tv` |
| `backup.arb` | `backup` |
| `browse.arb` | `browse` (Browse, sources, search, Stremio) |
| `media.arb` | `media` (anime, movies and TV, the player) |
| `novels.arb` | `novels` |
| `reading.arb` | `reader`, `details`, `library`, `recents`, `downloads` |
| `settings.arb` | `settings` (Settings and notifications) |
| `translation.arb` | `translation` (the translation engine: Translate sheet, Settings > Translation, banners) |
| `social.arb` | `social` (`lib/social`, the Friends build; harmless and unused in the plain build) |

A new key takes the prefix of the screen it is on and goes in that prefix's part.

## Adding or changing a string

1. Add the key to your area's `parts/<area>.arb` (create it if new), with its `@key` metadata.
2. `dart run tool/merge_arb.dart` (fails on a key with two different texts, a key without a description, or a key
   that is not lowerCamelCase), then `flutter gen-l10n`.
3. Use it: `context.l10n.backupTitle`, `context.l10n.backupKeepCount(n)`.
4. Commit the part, `app_en.arb` and the generated Dart together. `test/l10n/l10n_test.dart` fails when
   `app_en.arb` is not the merge of the parts, and `test/l10n/hardcoded_strings_test.dart` fails when a
   `Text('...')`, `title: '...'` or `label: '...'` in `lib/features` holds English words (names and other fixed
   strings go on its allowlist, with the reason).

Changing an English text changes the source string in Weblate (its translations are marked to check); renaming a
key loses its translations, so rename only when the meaning changes.

## Rules

- **Keys**: lowerCamelCase, starting with the area, then where and what: `settingsAppearanceTitle`,
  `readerPagesLeft`, `backupKeepCount`, `libraryEmptyMessage`. Words shared by many areas (Done, Cancel, OK,
  Delete, Off, ...) are `common*` keys in `parts/common.arb`; reuse them instead of making `backupDone`. A part may
  repeat a key of another part only with the same text.
- **One message per sentence or label**, never English glued from pieces (`'Keep $n backup' + (n == 1 ? '' : 's')`).
  Sentences that are joined (a footer made of a status and a "next" sentence) are separate keys, joined with a
  space by the code, and the description says so.
- **Description**: every key has `"@key": {"description": "..."}` saying where it shows (screen, row, button,
  header) and what it does, and which words are names. Translators see only this.
- **Placeholders**: `{name}` with a type in `placeholders`: `String` for text (already-localized dates and
  relative times, names, user data), `int` for counts. Give an `example` when the value is not obvious.
- **Plurals**: any count in a sentence uses ICU plural, the whole sentence in each case:
  `"{count, plural, =1{Keep 1 backup} other{Keep {count} backups}}"`. Never `count == 1 ? ... : ...` in Dart.
- **Select**: variants chosen by a value use ICU select with an `other` case:
  `"On this {device, select, iPhone{iPhone} iPad{iPad} other{device}}"`.
- **Apostrophes and quotes** are plain text (escaping is off): `"Paperback extensions don't run in Yorin."`.
- **English must not change**: extracting a string keeps the exact characters (… not ..., → not ->, curly
  quotes as they were), so widget tests finding English text keep passing.

## Not translated

Keep these in code, as they are, or inside messages as fixed words the description names:

- Brand and product names: Yorin, AniList, MyAnimeList, Kitsu, Shikimori, Simkl, Trakt, Mihon, TachiyomiJ2K,
  Paperback, Aidoku, Stremio, iCloud, iPhone, iPad, iOS, Android.
- Source, extension, plugin and tracker service names, and anything a source returns (titles, chapter names,
  genres as the source gives them).
- User data: library titles, category names, folder and file names, account names.
- Log, debug and developer text (`debugPrint`, perf logs, migration dumps), exception texts meant for logs.
- Protocol and storage strings: setting keys, URLs, MIME types, file extensions, JSON field names, route paths,
  chapter names written into the database (for example the Paperback importer's `Chapter 3`).

## Strings outside widgets

`lib/l10n/l10n.dart`:

- In a widget: `context.l10n`. It falls back to English under an app built without the delegates, so tests never
  fail for want of them.
- In state, providers and domain or data code, prefer returning data (an enum, an error type) and choosing the text
  in the widget. Otherwise take `L10n` as a parameter, as `AutoBackupState.folderName(L10n l10n)` does, and pass
  `context.l10n`.
- With no widget at all (notifications, background work, share texts): `currentL10n()`, the device's language as
  the app resolves it. Call it when the text is made, not once at startup.

Every `CupertinoApp` (the app, `NewerDatabaseApp`, the test harnesses `test/features/harness.dart` and
`test/parity/**/harness.dart`) passes `localizationsDelegates: l10nDelegates, supportedLocales: l10nLocales`.

## Weblate

Weblate works on the public repository, `yorinapp/yorin` (it is fed by squashed exports from yorin-private,
`docs/GOING-PUBLIC.md` section 4), so `apps/flutter` must be in the exported tree on the branch Weblate follows.
One component for the app:

| Setting | Value |
| --- | --- |
| Version control system | Git |
| Source code repository | `https://github.com/yorinapp/yorin.git` |
| Repository branch | `main` |
| Repository push URL | `git@github.com:yorinapp/yorin.git` (Weblate's SSH key added as a deploy key with write access) |
| Push branch | `weblate` (never `main`: exports replace `main`'s tree) |
| Merge style | Rebase |
| File format | ARB file |
| File mask | `apps/flutter/lib/l10n/app_*.arb` |
| Monolingual base language file | `apps/flutter/lib/l10n/app_en.arb` |
| Edit base file | off (`app_en.arb` is generated from `parts/`) |
| Template for new translations | `apps/flutter/lib/l10n/app_en.arb` |
| Adding new translation | Create new language file |
| Language code style | POSIX style using underscore as a separator (`app_pt_BR.arb`, which gen-l10n reads) |
| Source language | English |
| Translation flags | `icu-message-format` (checks plurals, selects and `{placeholders}`) |

Add-ons: **Cleanup translation files** (drops keys that left `app_en.arb`), **Squash Git commits** (one commit per
push), and **Customize JSON output** with indentation 2 and sorted keys (the same layout as `app_en.arb`).

Weblate never writes `parts/` or `app_en.arb`. Bringing translations in, before each export to the public repo (an
export would otherwise drop what Weblate pushed):

1. In Weblate, Lock the component, then Commit and Push (Repository maintenance).
2. In yorin-private: `git fetch https://github.com/yorinapp/yorin.git weblate` and
   `git checkout FETCH_HEAD -- 'apps/flutter/lib/l10n/app_*.arb' ':!apps/flutter/lib/l10n/app_en.arb'`.
3. `flutter gen-l10n`; the generated `L10n.supportedLocales` then lists every language, and the app picks it up from
   the device's settings. Untranslated keys fall back to English. Commit, export, then Unlock the component (it
   rebases `weblate` onto the new `main`).

After editing any `parts/*.arb`, run `dart run tool/merge_arb.dart` so the next export gives Weblate the change.
